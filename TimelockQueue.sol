// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

/// @title TimelockQueue
/// @notice Queues arbitrary calls and executes them after a minimum delay.
/// @dev Self-contained, no imports. Call ids bind target, data, eta, caller, and nonce.
contract TimelockQueue {
    /// @notice A queued call and its execution state.
    struct Call {
        address target;
        uint256 eta;
        bool executed;
        bool canceled;
        bytes data;
    }

    /// @notice Minimum delay between queueing and the earliest execution.
    uint256 public constant MIN_DELAY = 1 days;
    /// @notice Maximum delay between queueing and the earliest execution.
    uint256 public constant MAX_DELAY = 365 days;
    /// @notice Window after eta in which a call may still execute.
    uint256 public constant GRACE_PERIOD = 14 days;
    /// @notice Upper bound for batch helpers.
    uint256 public constant MAX_BATCH_SIZE = 32;

    /// @notice Current admin allowed to queue and cancel calls.
    address public admin;
    /// @notice Pending admin for two-step transfer.
    address public pendingAdmin;
    /// @notice Monotonic salt used in call ids.
    uint256 private _nonce;

    mapping(bytes32 => Call) private _calls;
    mapping(bytes32 => bool) private _known;

    /// @notice Emitted when a call is queued.
    event Queued(bytes32 indexed id, address indexed target, uint256 eta, bytes data, address indexed caller);
    /// @notice Emitted when a call executes successfully.
    event Executed(bytes32 indexed id, address indexed target, bytes returnData);
    /// @notice Emitted when a pending call is canceled.
    event Canceled(bytes32 indexed id);
    /// @notice Emitted when an admin transfer starts.
    event AdminTransferStarted(address indexed current, address indexed pending);
    /// @notice Emitted when admin control changes.
    event AdminTransferred(address indexed previous, address indexed next);

    /// @notice Caller is not the current admin.
    error NotAdmin(address caller);
    /// @notice A required address is zero.
    error ZeroAddress();
    /// @notice The requested eta is too soon.
    error DelayTooShort(uint256 eta, uint256 minimum);
    /// @notice The requested eta is too far in the future.
    error DelayTooLong(uint256 eta, uint256 maximum);
    /// @notice The id has not been queued.
    error UnknownCall(bytes32 id);
    /// @notice The call already executed.
    error AlreadyExecuted(bytes32 id);
    /// @notice The call was already canceled.
    error AlreadyCanceled(bytes32 id);
    /// @notice The call is not yet ready.
    error NotReady(bytes32 id, uint256 eta);
    /// @notice The call passed its grace period.
    error Expired(bytes32 id, uint256 eta);
    /// @notice The external call reverted.
    error CallFailed(bytes returnData);
    /// @notice Batch input lengths do not match.
    error LengthMismatch();
    /// @notice Batch size is zero or above the configured maximum.
    error BatchTooLarge(uint256 length, uint256 maximum);

    modifier onlyAdmin() {
        if (msg.sender != admin) revert NotAdmin(msg.sender);
        _;
    }

    /// @notice Deploy the queue with an initial admin.
    /// @param admin_ Address allowed to queue, cancel, and transfer admin.
    constructor(address admin_) {
        if (admin_ == address(0)) revert ZeroAddress();
        admin = admin_;
        emit AdminTransferred(address(0), admin_);
    }

    /// @notice Queue one call.
    /// @param target Contract to call.
    /// @param data Calldata forwarded to target.
    /// @param eta Earliest execution timestamp.
    /// @return id Identifier used by execute and cancel.
    function queue(address target, bytes calldata data, uint256 eta) external onlyAdmin returns (bytes32 id) {
        id = _queue(target, data, eta);
    }

    /// @notice Queue several calls in one transaction.
    /// @param targets Contracts to call.
    /// @param payloads Calldata for each target.
    /// @param etas Earliest execution timestamp for each call.
    /// @return ids Identifiers for the queued calls.
    function queueBatch(
        address[] calldata targets,
        bytes[] calldata payloads,
        uint256[] calldata etas
    ) external onlyAdmin returns (bytes32[] memory ids) {
        uint256 length = targets.length;
        if (length != payloads.length || length != etas.length) revert LengthMismatch();
        if (length == 0 || length > MAX_BATCH_SIZE) revert BatchTooLarge(length, MAX_BATCH_SIZE);
        ids = new bytes32[](length);
        for (uint256 i = 0; i < length; i++) {
            ids[i] = _queue(targets[i], payloads[i], etas[i]);
        }
    }

    /// @notice Execute a ready call.
    /// @param id Identifier returned by queue.
    /// @return returnData Raw return data from the target.
    function execute(bytes32 id) external returns (bytes memory returnData) {
        return _execute(id);
    }

    /// @notice Execute several ready calls in one transaction.
    /// @param ids Identifiers returned by queue.
    /// @return results Raw return data for each call.
    function executeBatch(bytes32[] calldata ids) external returns (bytes[] memory results) {
        uint256 length = ids.length;
        if (length == 0 || length > MAX_BATCH_SIZE) revert BatchTooLarge(length, MAX_BATCH_SIZE);
        results = new bytes[](length);
        for (uint256 i = 0; i < length; i++) {
            results[i] = _execute(ids[i]);
        }
    }

    /// @notice Cancel a pending call.
    /// @param id Identifier returned by queue.
    function cancel(bytes32 id) external onlyAdmin {
        if (!_known[id]) revert UnknownCall(id);
        Call storage entry = _calls[id];
        if (entry.executed) revert AlreadyExecuted(id);
        if (entry.canceled) revert AlreadyCanceled(id);
        entry.canceled = true;
        emit Canceled(id);
    }

    /// @notice Read a queued call.
    /// @param id Identifier returned by queue.
    /// @return entry Stored call data and flags.
    function getCall(bytes32 id) external view returns (Call memory entry) {
        if (!_known[id]) revert UnknownCall(id);
        return _calls[id];
    }

    /// @notice Check whether a call can execute now.
    /// @param id Identifier returned by queue.
    /// @return ready True when eta has passed and the grace period is open.
    function isReady(bytes32 id) public view returns (bool ready) {
        if (!_known[id]) return false;
        Call storage entry = _calls[id];
        return !entry.executed && !entry.canceled && block.timestamp >= entry.eta
            && block.timestamp <= entry.eta + GRACE_PERIOD;
    }

    /// @notice Check whether a call missed its grace period.
    /// @param id Identifier returned by queue.
    /// @return expired True when the call is still pending but past eta plus grace.
    function isExpired(bytes32 id) public view returns (bool expired) {
        if (!_known[id]) return false;
        Call storage entry = _calls[id];
        return !entry.executed && !entry.canceled && block.timestamp > entry.eta + GRACE_PERIOD;
    }

    /// @notice Number of calls queued so far.
    /// @return count Monotonic queue counter.
    function callCount() external view returns (uint256 count) {
        return _nonce;
    }

    /// @notice Start a two-step admin transfer.
    /// @param next Address that may accept admin.
    function beginAdminTransfer(address next) external onlyAdmin {
        if (next == address(0)) revert ZeroAddress();
        pendingAdmin = next;
        emit AdminTransferStarted(admin, next);
    }

    /// @notice Accept admin after being nominated.
    function acceptAdmin() external {
        if (msg.sender != pendingAdmin) revert NotAdmin(msg.sender);
        address previous = admin;
        admin = pendingAdmin;
        pendingAdmin = address(0);
        emit AdminTransferred(previous, admin);
    }

    function _queue(address target, bytes calldata data, uint256 eta) internal returns (bytes32 id) {
        if (target == address(0)) revert ZeroAddress();
        uint256 minimum = block.timestamp + MIN_DELAY;
        uint256 maximum = block.timestamp + MAX_DELAY;
        if (eta < minimum) revert DelayTooShort(eta, minimum);
        if (eta > maximum) revert DelayTooLong(eta, maximum);

        id = keccak256(abi.encode(target, data, eta, msg.sender, _nonce));
        _nonce += 1;
        _known[id] = true;
        _calls[id] = Call({target: target, eta: eta, executed: false, canceled: false, data: data});
        emit Queued(id, target, eta, data, msg.sender);
    }

    function _execute(bytes32 id) internal returns (bytes memory returnData) {
        if (!_known[id]) revert UnknownCall(id);
        Call storage entry = _calls[id];
        if (entry.executed) revert AlreadyExecuted(id);
        if (entry.canceled) revert AlreadyCanceled(id);
        if (block.timestamp < entry.eta) revert NotReady(id, entry.eta);
        if (block.timestamp > entry.eta + GRACE_PERIOD) revert Expired(id, entry.eta);

        entry.executed = true;
        (bool ok, bytes memory result) = entry.target.call(entry.data);
        if (!ok) revert CallFailed(result);
        emit Executed(id, entry.target, result);
        return result;
    }
}
