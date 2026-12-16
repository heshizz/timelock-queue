# Deployment checklist

1. Pick an admin address. Use a multisig or governance executor for production.
2. Compile with `python3 scripts/compile.py --check`.
3. Deploy `TimelockQueue` with the admin address as the constructor argument.
4. Verify the deployed bytecode matches `build/TimelockQueue.bin`.
5. Queue a no-op call and confirm `isReady` flips after the minimum delay.
6. Execute the no-op call and confirm the `Executed` event.
7. Record the admin, deployment block, and compiler version.

## Operational notes

- Keepers call `execute` after `eta` and before `eta + 14 days`.
- The admin can cancel a pending call, but cannot cancel an executed call.
- Batch helpers reject empty batches and batches larger than 32.
- Admin transfer is two-step: `beginAdminTransfer` then `acceptAdmin`.
- The contract holds no funds and forwards no value.
