# Lower Sentry trace rate on Staging: proof

Issue: [#499](https://github.com/TailTag-Game/tailtag/issues/499). The issue holds the acceptance criteria and the decisions.

Checkpoint: 12-31-2026. The local measurement and the Staging runs are complete. All criteria pass, and AC4 does not apply.

Result: no larger API plan is necessary. After the change, one Staging instance needs about 43% to 51% of its CPU for 25 requests per second. The limit is 70%.

The trace rate is the share of requests that send their timed steps to Sentry. Staging changed from 1.0 to 0.1. Development stays at 1.0.

## API CPU for each request (AC1)

Each value is the median CPU time of the API container for one request. The range is a 95% bootstrap range, which shows how exact the median ratio is.

| Request | Rate 1.0 | Rate 0.25 | Rate 0.1 | No tracing | Sentry off |
| --- | --- | --- | --- | --- | --- |
| Preview | 6.29 ms | 5.69 ms | 5.09 ms | 5.44 ms | 4.36 ms |
| Submit, new catch | 10.94 ms | 9.82 ms | 9.58 ms | 10.10 ms | 8.09 ms |
| Submit, repeat | 8.88 ms | 8.00 ms | 7.56 ms | 7.46 ms | 6.10 ms |
| Catch history | 3.40 ms | 3.32 ms | 2.79 ms | 2.78 ms | 2.18 ms |

| Request | Rate 0.1 compared with 1.0 | Sentry off compared with 1.0 |
| --- | --- | --- |
| Preview | 0.87 (0.78 to 0.89) | 0.68 (0.63 to 0.78) |
| Submit, new catch | 0.85 (0.80 to 0.90) | 0.71 (0.66 to 0.76) |
| Submit, repeat | 0.86 (0.80 to 0.88) | 0.67 (0.64 to 0.69) |
| Catch history | 0.85 (0.79 to 0.91) | 0.57 (0.55 to 0.65) |

- At rate 1.0, all of Sentry uses 29% to 43% of the API CPU of these requests. A rate of 0.1 saves 13% to 15%.
- Rate 0.1 costs about the same as no tracing. A lower rate saves almost nothing more.
- The rest of the Sentry cost does not depend on the trace rate. This test does not show its cause.

Four other Sentry features were turned off one at a time at rate 0.1: signal spans, breadcrumbs, sessions, and metrics. None of them saved CPU that the test could measure.

## Throughput at the speed of Staging

The CPU limits of the containers were set so that the times were near the Staging times. Each ratio compares a setting with rate 1.0 in the same round.

| Test | Rounds | Measurement | Rate 0.1 | Sentry off |
| --- | --- | --- | --- | --- |
| Nonstop rush, 47 players, two instances | 10 | Submissions per second | 1.34 (1.16 to 1.49) | 1.43 (1.31 to 1.87) |
| Burst, 48 players, one instance | 17 | Submit p95 | 0.87 (0.69 to 1.04) | 0.58 (0.53 to 0.83) |

The p95 is the time that 95% of the requests do not exceed. For the burst at rate 0.1, the range includes 1, so the test does not prove an effect. All 19,984 submissions of these tests succeeded.

An earlier local test in [#499](https://github.com/TailTag-Game/tailtag/issues/499) has a column with the name "Tracing off". Sentry was fully off there, so that column shows more than a lower trace rate can save.

## Why the rate is 0.1

- Enough traces: the nightly simulations of 12-30-2026 sent about 1,400 submissions and 1,370 previews. They also read the catch history and the request list more than 700 times each. One tenth of that is about 140 traces for each of the first two, and 70 to 80 for each list.
- Sentry quota: Staging sends about 17 spans for each request. A span is one timed step. The [workload assumptions](2026-10-22-gcp-hosting-comparison.md) expect 1.2 to 2.8 million requests for a convention. That is 20 to 47 million spans at rate 1.0, and 2 to 4.7 million at 0.1. The [Sentry plan](https://sentry.io/pricing/) includes 5 million each month.

Approve and decline get only a few traces in one run, so one run cannot measure them.

## Method

- The production image of `services/api` at `d238c8c` ran in Docker with production settings, three workers, and PostgreSQL 18.6. A local server received the Sentry data.
- The CPU value comes from the CPU counter of the container. It does not include the database or the test client.
- The CPU test used three separate copies of the setup and 19 rounds. In each round, the settings ran in random order, and each copy used one database.
- For the speed of Staging, each API container had 0.22 CPU and the database had 0.14 CPU. Other tests ran on the same computer during these rounds, so the ranges are wide.
- The computer is faster than Staging, so use the ratios and not the times.

## Staging runs

| Criterion | Target | Result |
| --- | --- | --- |
| AC2, traces of each endpoint in one normal run | At least 50 | Pass, 82 to 169 |
| AC3, CPU and server time after the change | Recorded | Pass |
| AC4, comparison of larger plans | Only if AC8 misses | Not necessary |
| AC7, CPU before the change | Recorded | Pass |
| AC8, API CPU at 25 requests per second | At most 70% | Pass, 43% |
| AC9, three bursts with no failed submission | All 3 runs | Pass |

### Release

The maintainer promoted commit `3e6a2d7` at 23:48 UTC on 12-30-2026 ([receipt](../development/staging-deployments/dep-dcqpghjl550s73cifh9g.json)). Commit `c9a03a4` ran before it. The backend code of the two commits is the same, so the trace rate is the only planned difference. All runs used one API instance with 1 CPU, 2 GB of memory, and 3 workers.

After the deploy, 21 stored traces stood for 210 requests. This confirms the rate of 0.1.

### API CPU in the normal run (AC3, AC7, AC8)

Both runs are the `normal-profile` run of the nightly schedule. The maintainer supplied the Render CPU graphs, and the values are read by eye.

| Measurement | Rate 1.0, run `27395eab`, 12-30-2026 | Rate 0.1, run `9d82d3ba`, 12-31-2026 |
| --- | --- | --- |
| Requests per second | 31.2 | 37.1 |
| Failed requests | 0 of 4,418 | 0 of 5,269 |
| Average API CPU | 83% | 63% |
| Peak API CPU | 100% | 78% |
| CPU at 25 requests per second, AC8 formula | 66% | 43% |
| CPU time for each request | About 29 ms | About 20 ms |
| CPU at 25 requests per second, from the CPU time | 72% | 51% |

- The average uses the five 30-second points from 08:21:00 to 08:23:00 UTC. The AC8 formula divides it by the request rate of the report.
- The CPU time uses the six points from 08:21:00 to 08:23:30 UTC and all requests of the run. It is the more careful value, because the graph does not start and stop exactly with the traffic.
- The CPU time for each request fell by about 29%. The local test gives 13% to 15% for the trace rate. The rest is probably the faster instance that Render used after the deploy.
- If Render uses a slower instance again, the estimate is about 62% at 25 requests per second. It applies the local saving of 14% to the CPU time before the change.

### Response times in the normal run

The simulator measured these times. The p50 is the time that half of the requests do not exceed.

| Request | p50 before | p50 after | p95 before | p95 after |
| --- | --- | --- | --- | --- |
| Submit | 171 ms | 83 ms | 373 ms | 204 ms |
| Preview | 118 ms | 70 ms | 299 ms | 179 ms |
| All requests | 116 ms | 72 ms | 303 ms | 178 ms |

### Traces and server time after the change (AC2, AC3)

These values come from the Sentry traces of run `9d82d3ba`.

| Endpoint | Traces | Average | p95 | Database | Authentication | Rest |
| --- | --- | --- | --- | --- | --- | --- |
| Submit | 169 | 49.2 ms | 110 ms | 19.3 ms | 3.1 ms | 26.8 ms |
| Preview | 153 | 30.5 ms | 81 ms | 9.8 ms | 4.6 ms | 16.1 ms |
| Catch history | 90 | 15.4 ms | 39 ms | 5.0 ms | 4.1 ms | 6.4 ms |
| Catch request list | 82 | 17.7 ms | 50 ms | 4.8 ms | 3.8 ms | 9.1 ms |

The user query counts in both the database time and the authentication time, so the true rest is a little higher. Approve had 5 traces.

### Bursts (AC9)

In each burst, 48 players sent one new catch each for one suit at the same moment. The runs before the change are the runs of commit `c9a03a4` in [the proof of #662](2026-12-29-shared-catch-locks-proof.md#bursts-ac16).

| Seed | Run | Submit p50 | Submit p95 | Submit p95 at rate 1.0 |
| --- | --- | --- | --- | --- |
| 66211 | `6fd55eb3` | 1,021 ms | 1,368 ms | 2,715 ms |
| 66212 | `a58d945d` | 1,091 ms | 1,362 ms | 2,038 ms |
| 66213 | `dcb368c3` | 1,408 ms | 1,507 ms | 2,692 ms |

The median p95 fell from 2,692 ms to 1,368 ms, or 49%. All 144 submissions succeeded.

### Limits of the comparison

- Render used a different instance after the deploy. A profile request took 4.2 ms on it and 5.4 ms on the earlier instance (p50), so the new instance is about 20% faster. The Staging runs do not show the effect of the trace rate alone. The local test does.
- Each side has one normal run and three bursts.
- The peak of 25 requests per second is an assumption. No real convention has measured it.

### Errors

From the deploy to the end of the last run, Sentry recorded no error on Staging. From 00:00 UTC on 12-31-2026, it also dropped no trace data because of a limit.
