# Shared locks for catch submissions: proof

Issue: [#662](https://github.com/TailTag-Game/tailtag/issues/662). The lock modes are in the "Transaction rule" section of [the catch request contract](2026-11-09-reusable-tailtag-catch-request-contract.md#transaction-rule).

Checkpoint: 12-30-2026. The local proof and the Staging runs are complete. AC15 and AC16 missed their targets. The maintainer accepted the AC16 miss and kept the change.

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

The runs took place from 12-29-2026 to 12-30-2026 (UTC). Commit `1d6ac1c` is the backend before the change. Commit `c9a03a4` is the next commit and contains the change. The runs before the change finished before that commit reached Staging.

Each API instance had 1 CPU, 2 GB of memory, and 3 workers. The database had 0.5 CPU and 1 GB of memory. The Sentry trace rate was 1.0, so the API sent a trace of each player request to Sentry.

| Criterion | Target | Result | Action |
| --- | --- | --- | --- |
| AC14, three nonstop rushes and three bursts for each version | All 12 runs | Pass | None |
| AC15, median submissions per second of the nonstop rushes | At least 1.5 times the value before | Miss, 0.98 times | The maintainer kept the change with the AC16 decision. [#499](https://github.com/TailTag-Game/tailtag/issues/499) covers the next limit. |
| AC16, median submit p95 of the bursts | At most 10% higher | Miss, 21% higher | The maintainer accepted the result. |
| AC17, lock wait of operator saves during a rush | 95% below 1 second, none above 5 seconds | Pass, 95% within 0.25 seconds, longest 0.59 seconds | None |
| AC18, server errors and deadlocks | None | Pass | None |

The p50 is the time that half of the requests do not exceed. The p95 is the time that 95% of the requests do not exceed.

### Nonstop rushes (AC15)

In each rush, 47 players sent submissions for one suit for 40 seconds without a pause, on two instances.

| Version | Seed | Run | Submissions per second | Submit p50 | Submit p95 |
| --- | --- | --- | --- | --- | --- |
| Before | 66201 | `e9cc8760` | 42.7 | 800 ms | 1,795 ms |
| Before | 66202 | `035bba2c` | 41.1 | 876 ms | 1,475 ms |
| Before | 66203 | `fc2348d1` | 42.4 | 895 ms | 1,429 ms |
| After | 66201 | `72ea49c5` | 41.6 | 623 ms | 2,199 ms |
| After | 66202 | `066709cf` | 39.9 | 535 ms | 2,158 ms |
| After | 66203 | `0fb7279e` | 49.8 | 475 ms | 1,849 ms |

The median throughput was 42.4 submissions per second before the change and 41.6 after it. The change removed the lock queue, but the API then reached its CPU limit. Sentry shows the average times of the first rush of each version:

| Part of the request | Before | After |
| --- | --- | --- |
| Wait for the lock on the player profiles | 79 ms | 3 ms |
| All other work | 31 ms | 78 ms |

After the change, 640 database steps took longer than 20 ms, with a median of 54 ms. The pauses followed a separate 100 ms rhythm on each API instance. That pattern fits the CPU limit of an instance.

The Render graphs of the later lock wait run support this cause. Both API instances used about 80% to 100% of their CPU for most of the run. The database used about 43% to 56% of its CPU. Memory was not a limit.

The target of 1.5 times assumed that the API had spare CPU. The simulation behind that target did not test this assumption.

### Bursts (AC16)

In each burst, 48 players sent one new catch each for one suit at the same moment, on one instance.

| Version | Seed | Run | Submit p50 | Submit p95 |
| --- | --- | --- | --- | --- |
| Before | 66211 | `8b840b84` | 1,144 ms | 1,499 ms |
| Before | 66212 | `b49f8826` | 1,669 ms | 2,494 ms |
| Before | 66213 | `9575b655` | 2,080 ms | 2,219 ms |
| After | 66211 | `c7386c00` | 1,983 ms | 2,715 ms |
| After | 66212 | `a3183c45` | 1,589 ms | 2,038 ms |
| After | 66213 | `c02fe9af` | 2,391 ms | 2,692 ms |

The median p95 was 2,219 ms before the change and 2,692 ms after it. These runs do not give a fair comparison:

- Render ran each version on a different instance. A profile request that does not use these locks was about 20% slower on the instance of the runs after the change.
- The three runs before the change differ by 66%, so three runs cannot show a difference of 10%.

One more burst before the change (run `11d1f1be`) stopped during setup, because the operator interrupted it. It sent no submissions, and a new run replaced it.

### Local comparison of the two versions

A local test removed the difference between instances. The production images of both versions ran in turn, in random order, on the same computer against the same PostgreSQL 18.6 database.

For the Staging speed, the CPU limits were set so that the times were near the Staging times. Each ratio is the value after the change divided by the value before it. The range is a 95% bootstrap range, which shows how exact the median is.

| Setup | Pairs of runs | Measurement | Ratio | Range |
| --- | --- | --- | --- | --- |
| Burst, Staging speed | 79 | p95 | 1.07 | 1.04 to 1.12 |
| Burst, Staging speed, network delay | 35 | p95 | 1.07 | 1.03 to 1.12 |
| Burst, exact Staging limits on the faster local CPU | 36 | p95 | 0.97 | 0.93 to 1.00 |
| Nonstop, Staging speed | 4 | Throughput | 0.92 | 0.87 to 0.98 |
| Nonstop, Staging speed, network delay | 6 | Throughput | 0.96 | 0.87 to 1.17 |
| Burst, more CPU and no tracing | 14 | p95 | 0.71 | 0.69 to 0.78 |
| Nonstop, more CPU and no tracing | 3 | Throughput | 2.19 | 2.05 to 2.25 |

The network delay was 0.4 ms between the API and the database. The last two rows also use it. They give the API 3 times the CPU and the database 4 times the CPU, and they turn Sentry tracing off. They do not show which of these three differences matters most. For the p95, a ratio above 1 is slower. For the throughput, a ratio above 1 is faster.

- At the speed of Staging, the change makes a burst about 7% slower. That is within the limit of 10%, but the range goes to 12%.
- When more CPU is available, the change makes a burst faster and more than doubles the nonstop throughput.
- No request failed.

### Decision on AC16

The table of missed targets in #662 says to revert the change after an AC16 miss, unless the maintainer accepts the result. On 12-30-2026, the maintainer accepted it and kept the change, based on the local comparison.

### Lock wait of operator saves (AC17)

In run `e9d8d05a` (seed 66221), 47 players sent submissions for one suit for about 4 minutes on two instances. All 9,284 submissions succeeded.

During the run, an operator saved the details of the same convention 75 times without a change. Each save takes the same exclusive lock on the convention as a pause. The result uses only the 50 saves that arrived while submissions ran.

| Lock wait of the 50 saves | Result | Limit |
| --- | --- | --- |
| p50 | 51 ms | None |
| p95 | 247 ms | 1,000 ms |
| Longest | 586 ms | 5,000 ms |

Each save sends the lock query two times. The table uses the longer one, because it contains the wait. Sentry holds all 9,284 submissions of the run and dropped no data because of a limit.

An earlier run (`1d593792`) had no saves, because the normal Staging operator cannot edit a convention. It does not count for AC17.

### Errors and deadlocks (AC18)

No submission failed in the 12 runs. Sentry recorded no error and no deadlock on Staging during the runs. Its spike protection dropped trace data in some nonstop rushes, so the maintainer turned it off for the lock wait run. The rush reports do not depend on Sentry.

The nightly simulations of 12-30-2026 were the first on the new version. All three passed.

### Next limit

The API CPU is the next limit for catch submissions. [#499](https://github.com/TailTag-Game/tailtag/issues/499) holds the measurements and the proposed order of work. The fair queue is still required before the API runs more than two instances.
