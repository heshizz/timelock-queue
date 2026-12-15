# Gas and storage notes

The queue keeps one `Call` struct per id and one boolean existence flag.

## Storage layout

| Slot area | Value |
| --- | --- |
| `_calls[id]` | target, eta, executed, canceled, data |
| `_known[id]` | existence flag |
| `_nonce` | next id salt |

## Costs

- `queue` writes a new struct plus the existence flag.
- `queueBatch` amortizes transaction overhead across up to 32 calls.
- `execute` clears no storage; the executed flag stays set.
- `cancel` flips one boolean and emits an event.

## Ids

`id = keccak256(abi.encode(target, data, eta, msg.sender, nonce))`.

The caller and nonce prevent two identical calls from sharing an id. Store the returned id; it is the only handle for `execute` and `cancel`.

## Bounds

The minimum delay is one day. The maximum delay is 365 days. The grace period is 14 days after `eta`.
