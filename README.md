# timelock-queue

Queue a call, wait for the delay, then execute it by id. The contract is a single self-contained Solidity file.

## Quick start

```sh
solc --bin --abi TimelockQueue.sol
python3 scripts/compile.py --out build
```

Sample compile output:

```text
compiled TimelockQueue.sol
bin: build/TimelockQueue.bin
abi: build/TimelockQueue.abi
```

## How it works

- `queue(target, data, eta)` stores a call and returns a bytes32 id.
- The id binds target, calldata, eta, caller, and a monotonically increasing nonce.
- `execute(id)` is permissionless after `eta` and before `eta + 14 days`.
- `cancel(id)` is admin-only and works until execution.
- `queueBatch` and `executeBatch` handle up to 32 entries.

The delay must be at least one day and at most 365 days from the current block timestamp. Calls are marked executed before the external call, so a target cannot execute the same id twice.

## API

| Function | Access | Purpose |
| --- | --- | --- |
| `queue` | admin | Store one call and return its id |
| `queueBatch` | admin | Store up to 32 calls |
| `execute` | anyone | Run a ready call |
| `executeBatch` | anyone | Run up to 32 ready calls |
| `cancel` | admin | Mark a pending call canceled |
| `getCall` | view | Return target, eta, flags, and data |
| `isReady` | view | Check the execution window |
| `isExpired` | view | Check whether the grace period passed |

## Example

```solidity
bytes32 id = timelock.queue(
    0x1234567890123456789012345678901234567890,
    abi.encodeWithSignature('transfer(address,uint256)', recipient, amount),
    block.timestamp + 2 days
);
```

After the delay:

```solidity
timelock.execute(id);
```

## Project layout

- `TimelockQueue.sol` - contract and all queue logic.
- `scripts/compile.py` - stdlib-only solc wrapper.
- `docs/gas.md` - storage and gas notes.
- `docs/deploy.md` - deployment checklist.
- `README.md` - usage and API reference.

## Development

```sh
git clone https://github.com/heshizz/timelock-queue.git
cd timelock-queue
python3 scripts/compile.py --check
```

`--check` compiles to a temporary directory and removes it. Use `--out build` to keep the `.bin` and `.abi` files.

## Limits

The contract has no value transfer, no signature replay protection beyond ids, and no automatic execution. A keeper must call `execute` during the grace period. Use a multisig or governance contract as the admin for production deployments.

## License

MIT. See `LICENSE`.
