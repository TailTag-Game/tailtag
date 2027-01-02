# Catch request cleanup

This runbook covers the daily job that deletes catch request history after each convention's review deadline. The [catch request contract](../specs/2026-11-09-reusable-tailtag-catch-request-contract.md#privacy-and-retention) sets the rule. [ADR 0013](../adrs/0013-run-catch-request-cleanup-as-render-cron-jobs.md) records the scheduler decision. [#507](https://github.com/TailTag-Game/tailtag/issues/507) built it.

## Terms

- A request is one catch attempt that waits for, or got, an owner decision.
- A block is an owner's refusal of one player for one suit at one convention.
- The review deadline is the instant when the owner review window closes for a convention.
- A player event is a stored record of something that happened to one player, such as an approved catch ([#687](https://github.com/TailTag-Game/tailtag/issues/687)).
- Cleanup is the `cleanup_catch_requests` management command.
- The daily job is the `run_daily_jobs` management command. It runs cleanup first, and then the [account deletion sweep](account-deletion.md#the-daily-sweep) (#559).
- A check-in is a run report that the job sends to the Sentry Crons monitor.

## What cleanup does

For each convention whose stored `review_deadline_at` is at or before the database time, cleanup deletes:

- every `CatchRequest` row, in any state,
- every `CatchBlock` row, and
- every `PlayerEvent` row.

Cleanup also deletes each `session_ending` event that is 29 days old or older, in any convention. The next run is then less than 30 days after the event.

Cleanup also deletes each registered phone that sent no refresh for 60 days ([#688](https://github.com/TailTag-Game/tailtag/issues/688)). A registered phone is one copy of the app that can get notifications. The app refreshes it at each start.

Cleanup never changes or deletes a catch. A catch keeps `caught_at` and `approved_at`. Cleanup skips a convention with an open window or with no time zone.

Each convention runs in one transaction. Cleanup locks the convention row first, so it waits for any request action in flight. After the deadline, no action can write, so the delete is final.

Cleanup runs whatever the `CATCH_REQUESTS_ENABLED` gate value is. With no history, it deletes nothing.

## Run record

Each run also stores one `CleanupRun` row for the [operator console](operator-console.md#overview) (#549). The row holds the start time, the finish time, the outcome, and four counts: deleted requests, deleted blocks, failed conventions, and deleted reports. It holds no convention, request, block, or player ID. It has no count of deleted player events or phones. Only the command output shows these numbers.

The outcome is `running` until the run ends, then `succeeded` or `failed`. If the row write fails, the run goes on. The Sentry check-ins and the outcome signal do not change. No job prunes these rows.

## Retention boundaries

| Data | Rule |
| --- | --- |
| Request rows and blocks | Hidden from players and owners at the deadline. Deleted by the first successful run after the deadline. |
| Player events | Hidden from players at the deadline, and deleted with the request rows. A session event stays 30 days at most, unless a run fails. No operator page shows events. |
| Registered phones | Deleted by the first successful run more than 60 days after the last refresh (#688). No operator page shows phones. |
| Operators | Can inspect request rows and blocks in the admin until cleanup deletes them. |
| Player reports | Open reports stay. The first successful run more than 30 days after an operator closed a report deletes it (#567). |
| Catches | Kept. Cleanup never touches them. |
| Operator audit rows | Kept with no expiry. An `invalidate_catch_request` row keeps the request ID after the request is gone. The ID holds no personal content. |
| Render PITR (point-in-time recovery) history | Deleted rows stay recoverable for up to 7 days. The owner accepted this exposure (#502 G8). |
| Metrics | Counts only, with no player, suit, convention, request, or token ID. |
| Run records | Counts only, kept with no expiry (#549). |

## Schedule

The cron jobs run the daily job. Both tasks always run, even if the first one fails. If either task fails, the run exits with status 1.

| Environment | Render service | Schedule | Deploys |
| --- | --- | --- | --- |
| Development | `tailtag-cleanup-dev` | 10:00 UTC daily | On each `main` commit that changes `services/api`, by [Render auto-deploy](#deploy-the-development-cron-job) |
| Staging | `tailtag-cleanup-stg` | 10:00 UTC daily | At the promoted commit, by the [promotion step](#deploy-the-staging-cron-job) |

Render runs one run at a time. If a run is still active at the next scheduled time, Render delays the next run until the active one finishes. Render stops a run after 12 hours.

## Signals

### Sentry Crons monitor

Cleanup reports to the monitor `catch-request-cleanup`. The monitor covers cleanup only. A failed account deletion sweep does not change its check-ins. It sends `in_progress` at the start, then `ok` or `error`. Cleanup sets the monitor schedule from code: daily at 10:00 UTC, a 60-minute check-in margin, and a 30-minute maximum run time. One failed or missed check-in opens a Sentry issue.

Sentry gives each environment its own monitor environment. A cron job without a [pin](#pin-the-cron-services) reports as environment `unknown`. Then an `ok` check-in from one environment can hide a missed run in the other, so pin a new cron job soon after it is created.

The monitor's Sentry alert is set to all environments. A failed or missed run in Development emails the observability owner, the same as one in Staging.

### Outcome signal

Each run records `tailtag.catches.request_cleanup` on the usual domain outcome channels, a Sentry count and one INFO log line. See [backend domain outcomes](backend-domain-outcomes.md#catch-request-cleanup).

| Outcome | Reason | Count | Meaning |
| --- | --- | --- | --- |
| `deleted` | `expired`, `approved`, `declined`, `withdrawn`, or `invalidated` | Rows deleted in that state | A pending row counts as `expired`. |
| `succeeded` | | 1 | Every closed convention was cleaned. |
| `failed` | | 1 | At least one convention failed, or the run stopped. |

A failure for one convention writes one ERROR log line with `error_type` only, and the run continues with the next convention. Cleanup then exits with status 1.

After the conventions, the run deletes old closed reports, then old session events, and then old phones. If one of these steps fails, it writes one ERROR log line with `error_type` only, "Report cleanup failed.", "Session event cleanup failed.", or "Phone cleanup failed." The run record says `failed`, and cleanup exits with status 1. The next run retries.

Render also emails a failed run when failure notifications are on for the service.

## Provisioning

These steps are separate authorized owner actions. The #507 pull request does none of them.

1. In the Render dashboard, sync the Blueprint. Make sure that the sync creates `tailtag-cleanup-dev` and `tailtag-cleanup-stg`.
2. At the sync prompt, enter the `sync: false` values for each cron job. Copy `SENTRY_DSN` and the four media storage values from the web service of the same environment. Copy `CLERK_SECRET_KEY` from the same web service too, never from another environment. If the cron job already exists, the sync does not ask for a new value. After the sync deploys the new image, [add the key by hand](account-deletion.md#clerk-secret-key).
3. A Blueprint sync deploys the latest `main` commit to every service, even with auto-deploy off. Promote the intended Staging commit again with `scripts/api_staging_render_promote.py`. See [deploys outside the promotion](../development/staging.md#deploys-outside-the-promotion).
4. [Deploy the Staging cron job](#deploy-the-staging-cron-job) at the same commit.
5. In Sentry, after the first check-in creates the monitor, create one alert for the `catch-request-cleanup` monitor. Send it to the owner.
6. Send the two cron job IDs (`crn-…`) for the [pin pull request](#pin-the-cron-services).
7. Make sure that the first scheduled run in each environment shows an `ok` check-in and a `succeeded` outcome.

The cron job gets only the variables that production settings need. Clerk request authentication stays off, and only the account deletion sweep uses `CLERK_SECRET_KEY`. The hosts values are placeholders, because the job serves no HTTP traffic. Production settings require the media storage values at startup, and the account deletion sweep uses them to delete images. Cleanup never uses them.

## Deploy the Development cron job

`tailtag-cleanup-dev` uses Render auto-deploy **On Commit**, with the build filter `services/api/**`. Render deploys it on each `main` commit that changes the API. Failing checks, such as a mobile build or a Dependabot job, do not hold it back.

The API uses the `Render Development deploy` workflow, which waits for CI. The cron job cannot use that workflow: a Render cron job has no deploy hook, and Render refuses a commit reference for a cron job. So after a merge, the cron job can run a newer commit than the API for a while. If that commit adds a migration, a run in that time can fail until the API deploys it. The failure is visible in Sentry, and the next run retries.

Make sure that the cron job's **Settings** in the Render dashboard show auto-deploy **On Commit** and the build filter path `services/api/**`.

## Deploy the Staging cron job

The Staging cron job has auto-deploy off. This deploy is a required step of each Staging promotion:

1. Open `tailtag-cleanup-stg` in the Render dashboard.
2. Choose **Manual Deploy**, then **Deploy a specific commit**.
3. Choose the commit that the promotion deployed to `tailtag-api-stg`.

If you skip this step, the cron job keeps its older image. An image from before [#687](https://github.com/TailTag-Game/tailtag/issues/687) deletes the requests and blocks, but it leaves every player event in place and still reports success. No alert fires, and the events stay longer than the privacy policy says. The first run of a newer image deletes them. An image from before [#688](https://github.com/TailTag-Game/tailtag/issues/688) leaves old phones in place in the same way.

An image from before #559 is different:

- With the command `cleanup_catch_requests` and no `CLERK_SECRET_KEY`, the image runs cleanup. It skips the account deletion sweep with no error, so unfinished deletions stay and no alert fires.
- With the command `run_daily_jobs` or with the key, the run fails, and cleanup stops too. To run such an image, first do the [ADR 0013 rollback](../adrs/0013-run-catch-request-cleanup-as-render-cron-jobs.md#rollback).

## Pin the cron services

A cron job is its own Render service, with a `crn-` ID. Web services have `srv-` IDs. Build identity names the environment only for a pinned service, and the web pins do not match the cron jobs.

The pins were added on 2026-11-11 for `tailtag-cleanup-dev` (`crn-dbqbhkbl550s73emiqn0`) and `tailtag-cleanup-stg` (`crn-dbqbhkbl550s73emiqug`). If a cron job is created again, it gets a new ID. Pin it again:

1. Compute the digest from the repository root:

   ```bash
   uv --directory services/api run --locked --no-sync python -c "from config.replacement_target_binding import fingerprint_render_cron_job as f; print(f('staging', input('Cron job ID: ')))"
   ```

   Use `development` instead of `staging` for the Development cron job.
2. Put the value in `_EXPECTED_RENDER_CLEANUP_DIGESTS` in `services/api/config/replacement_target_binding.py`, and change the cron job IDs in `services/api/tests/test_build_identity.py`, in a pull request.
3. After the merge, make sure that the Development cron job redeployed. Promote Staging, and deploy the Staging cron job at that commit.
4. Trigger one run of each cron job. Make sure that its outcome log line shows its environment and release.

The cron pins widen build identity only. `validate_runtime_target`, the Staging reset, migrations, and the operator commands accept only the web pins.

## Retry a failed run

The next scheduled run retries every convention that still has history. To retry sooner:

1. Read the Sentry issue and the Render log of the failed run. The ERROR line names only `error_type`.
2. Fix the cause, if it is not temporary.
3. Open the cron job in the Render dashboard and choose **Trigger Run**. A manual trigger cancels a run that is still active. It also runs the account deletion sweep.
4. Make sure that the new run shows an `ok` check-in.

## After a database restore

A PITR restore can bring back request rows that cleanup already deleted. Run cleanup against the restored database before it serves traffic.

1. Restore the database, as in [Restore the database with PITR](../development/staging.md#restore-the-database-with-pitr).
2. Copy the internal URL of the restored database from **Connect > Internal**. Note its host.
3. Open a shell on the web service of the same environment with `render ssh`, and run `cd /app`. That service still uses the live database, so point this one shell at the restored database. Paste the URL at the hidden prompt:

   ```bash
   read -rs DATABASE_URL && export DATABASE_URL
   ```

4. Print the database host that Django will use:

   ```bash
   python manage.py shell -c "from django.db import connection; print(connection.settings_dict['HOST'])"
   ```

   If the host is not the restored database host from step 2, stop. Do not run cleanup.
5. Run cleanup, then run it again:

   ```bash
   python manage.py cleanup_catch_requests
   python manage.py cleanup_catch_requests
   ```

   Make sure that both runs exit with status 0, and that the second run prints `Deleted 0 catch requests, 0 blocks, 0 reports, 0 events, and 0 phones.`
6. Run `unset DATABASE_URL` and close the shell.
7. Only then move traffic to the restored database. Moving Staging to a restored database needs its own reviewed plan.

A manual run also sends check-ins to the `catch-request-cleanup` monitor.

A manual database export holds request history too. Run cleanup on any database restored from it before that database serves traffic.
