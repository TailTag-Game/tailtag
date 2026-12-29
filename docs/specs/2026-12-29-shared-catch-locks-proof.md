# Shared locks for catch submissions: proof

Issue: [#662](https://github.com/TailTag-Game/tailtag/issues/662). The lock modes are in the "Transaction rule" section of [the catch request contract](2026-11-09-reusable-tailtag-catch-request-contract.md#transaction-rule).

Checkpoint: 12-29-2026. The local proof is complete. No Staging run took place yet, so AC14 to AC19 are open.

## Race tests

`services/api/tests/test_shared_catch_locks.py` holds one transaction open on PostgreSQL and runs the other action in a second connection. `pg_blocking_pids` proves each wait.

| Group | Before the change | After the change |
| --- | --- | --- |
| 13 routine actions during an open submission at the same convention | Each action stopped at a lock | Each action commits |
| A report of the suit during a submission or an approval (AC22) | Both cases ended in a deadlock | Both cases succeed |
| Changes that must wait for a submission, and the reverse | Pass | Pass |

The tests also found a stronger lock that the code did not show. Convention selection read its enrollment with `select_related("convention")` and `select_for_update()`, and Django then locked the convention row too. The query now locks only the enrollment row.

## PostgreSQL versions

CI runs the tests on PostgreSQL 17. On 12-29-2026, all concurrency test files and `test_shared_catch_locks.py` also ran on PostgreSQL 18.6, the major version that Render uses. All 183 tests passed.

## Staging comparison

Not run yet. The runs before the change must finish before this change reaches Staging.
