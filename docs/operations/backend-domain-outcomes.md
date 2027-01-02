# Backend domain outcomes

This guide explains the API's domain outcome signals: why catches, credential
lookups, catch sessions, and authentication succeed or are rejected. It covers
what each outcome and reason means, where to read it, what it cannot tell you,
and how to add a new one.

The contract is defined in the
[#213 spec](../specs/2026-09-30-domain-outcome-telemetry.md). Generic request,
latency, and server-error signals are in
[backend service signals](backend-service-signals.md). Log fields and request
lookup are in [backend logging](backend-logging.md).

## Signals and where they live

Each outcome is recorded twice, with the same values:

- a Sentry count of 1, named by the signal, with attributes `tailtag.outcome`
  and, when there is one, `tailtag.reason`. The cleanup signal and a hook
  invalidation are the exceptions: their count can be larger (see
  [catch request cleanup](#catch-request-cleanup) and
  [catch request decisions](#catch-request-decisions)). A skipped
  [notification alert](#notification-alerts) can also have a larger count;
- one INFO log line with `event` set to the signal, `tailtag_outcome`, and
  `tailtag_reason`, plus the usual `request_id`, `environment`, and `release`.

Use the Sentry metric for counts and rates. Use Render logs to follow
one request: search the text `credential_revoked`, or the regular expression
`/tailtag.catches.confirmation.*credential_revoked/`, then take a line's `request_id` to the steps in
[backend logging](backend-logging.md#following-one-request).

Outcome lines and metrics carry no user, Clerk, fursuit, convention, catch, or
session ID, and never a credential or token.

| Signal | What it answers |
| --- | --- |
| `tailtag.catches.confirmation` | Did a catch attempt create a catch, find an existing one, or get rejected, and why? |
| `tailtag.conventions.credential_resolution` | Did a scanned credential resolve to a catchable fursuit, and if not, why? |
| `tailtag.conventions.catch_session` | Are fursuiters starting catch sessions, and how are sessions ending? |
| `tailtag.authentication.verification` | Why are presented tokens being rejected? |
| `tailtag.catches.request_cleanup` | Did the daily cleanup delete closed request history, and how many rows in each state? |
| `tailtag.catches.request_decision` | How are catch requests resolved: approved, declined, undone, restored, withdrawn, or invalidated, and why? |
| `tailtag.accounts.deletion` | Did a player account deletion finish, stay unfinished, get refused, or fail, and why? |
| `tailtag.accounts.apple_revocation` | Did Apple confirm that a player's Sign in with Apple grant is gone, and if not, why? |
| `tailtag.accounts.deletion_sweep` | Did the daily sweep finish each unfinished account deletion, and if not, why? |
| `tailtag.reports.created` | Did a player report store a new report, repeat an open one, or get refused, and why? |
| `tailtag.notifications.alert` | Did the notification worker send an alert, fail to send it, or skip its events, and why? |

## Outcomes and reasons

### Catch confirmation

| Outcome | Reason | Meaning |
| --- | --- | --- |
| `created` | | A new catch was recorded (HTTP 201). |
| `already_caught` | | The player had already caught this fursuit at this convention (HTTP 200). This is a normal result, not a failure. |
| `rejected` | `payload_invalid` | The body or credential payload was malformed. Usually a client bug. |
| `rejected` | `catcher_ineligible` | The catching player cannot play: profile ineligible or not enrolled. |
| `rejected` | `convention_mismatch` | The catching player's active convention is not the credential's convention. |
| `rejected` | `self_catch` | The player scanned their own fursuit. |
| `rejected` | a target reason | The fursuit cannot be caught right now. See [target reasons](#target-reasons). |

With the catch request gate on, `POST /api/catches/requests/` records this signal instead of the retired v1 confirmation (#505).

| Outcome | Reason | Meaning |
| --- | --- | --- |
| `pending` | | A new request waits for the owner (HTTP 201). |
| `already_pending` | | The player already has a pending request for this suit at this convention (HTTP 200). This is a normal retry result. |
| `created` | | Automatic approval recorded a new catch (HTTP 201). |
| `already_caught` | | The player already caught this suit at this convention (HTTP 200). |
| `rejected` | `requests_unavailable` | The convention has no time zone, or its review window is closed. |
| `rejected` | `blocked` | The owner blocked the player for this suit at this convention. The player gets the neutral 404 (#506). |
| `rejected` | `cooldown_active` | A trio cooldown refused the attempt with HTTP 429 (#506). |
| `rejected` | `rate_limited` | The per-player limit refused the attempt with HTTP 429 (#506). |

Request rejections also use `payload_invalid`, `catcher_ineligible`, `self_catch`, and the target reasons. Owner decisions, withdrawals, and invalidations use the [request decision](#catch-request-decisions) signal.

### Catch request decisions

Each request state change records one outcome after its transaction commits (#508). A repeat of an action that already happened records nothing. A refused action records nothing, for example `review_window_closed` or `undo_expired`. The HTTP request metric still counts those responses.

| Outcome | Reason | Meaning |
| --- | --- | --- |
| `approved` | | The owner approved a pending request, and a catch was recorded. |
| `declined` | | The owner declined a pending request. |
| `declined` | `blocked` | The owner declined a pending request and blocked the player for this suit. |
| `decline_undone` | | The owner undid a decline inside the 10-second undo window. The request is pending again. |
| `restored` | | The owner restored a declined request after the undo window. The request is pending again. |
| `withdrawn` | | The player withdrew a pending request. |
| `invalidated` | `operator` | An operator invalidated one request. |
| `invalidated` | `activation_removed` | An operator deactivated the suit at the convention. |
| `invalidated` | `enrollment_removed` | An operator removed the player's or the owner's enrollment. |
| `invalidated` | `convention_cancelled` | The convention moved into `cancelled`. |

A hook can invalidate many requests in one transaction. It records one `invalidated` outcome whose count is the number of rows, like the [cleanup signal](#catch-request-cleanup). The log line carries `tailtag_count` only when more than one row changed. The hook records nothing when no row changed.

Other request results keep their own signals:

- Automatic approval is `created` on `tailtag.catches.confirmation`.
- Expiry is `deleted` with reason `expired` on `tailtag.catches.request_cleanup`.
- Cooldown and limit refusals are `rejected` with `cooldown_active` and `rate_limited` on `tailtag.catches.confirmation`.

### Catch request cleanup

The daily cleanup job records this signal once per state that it deleted, and once for the run (#507). When a count is larger than 1, the log line carries `tailtag_count` with that value, and the Sentry count uses the same value. A line without `tailtag_count` counts 1. That covers every `succeeded` and `failed` line, and a `deleted` line for a single row. See the [cleanup runbook](catch-request-cleanup.md#outcome-signal).

| Outcome | Reason | Meaning |
| --- | --- | --- |
| `deleted` | `expired` | Pending requests that expired at the deadline. |
| `deleted` | `approved`, `declined`, `withdrawn`, or `invalidated` | Requests deleted in that state. |
| `succeeded` | | Every closed convention was cleaned. |
| `failed` | | At least one convention failed, or the run stopped. The next run retries. |

### Account deletion

`DELETE /api/account/` and the `delete_player_account` command record this
signal once per attempt (#555, #559). The command records nothing for an unknown
account or for an account that is already fully deleted. See the
[account deletion runbook](account-deletion.md).

| Outcome | Reason | Meaning |
| --- | --- | --- |
| `succeeded` | | The rows, the Clerk user, and the images are gone. |
| `pending` | `clerk_unavailable` | The rows are gone (HTTP 204). Clerk did not confirm the user deletion. The sweep retries it. |
| `pending` | `storage_unavailable` | The rows are gone (HTTP 204). An R2 delete failed. The sweep retries it. |
| `pending` | `deadline_exceeded` | The rows are gone (HTTP 204). The request had no time left for an outside step. The sweep runs it. |
| `pending` | `database_unavailable` | Everything is gone (HTTP 204), but the unfinished record is still there. The sweep removes it. |
| `pending` | `other` | The rows are gone (HTTP 204). The Clerk call failed in an unexpected way. The sweep retries it. |
| `rejected` | `blocked` | A staff user, an operator audit actor, or a rehearsal user asked. Nothing changed (HTTP 409). |
| `failed` | `deletion_not_configured` | The web service has no `CLERK_SECRET_KEY`. Nothing changed (HTTP 503). |
| `failed` | `database_unavailable` | A database error, a deadlock, a late constraint failure, or a failed commit (HTTP 503). Nothing changed, unless the connection broke during the commit. A retry is safe. |
| `failed` | `other` | An unexpected error. Nothing changed (HTTP 503). |

When more than one step is left, the reason names the first one. Each `other`
also writes the log line `Unexpected account deletion failure.` with the error
type.

### Apple revocation

`POST /api/account/apple-revocation/` records this signal once per request that
reaches the revocation service (#561). A request with a malformed body records
nothing. The signal never says that an account was deleted. No monitor uses it.
See [Sign in with Apple revocation](account-deletion.md#sign-in-with-apple-revocation).

| Outcome | Reason | Meaning |
| --- | --- | --- |
| `succeeded` | | Apple confirmed the revocation (HTTP 204). |
| `rejected` | `blocked` | The account cannot delete itself. The server made no call to Apple (HTTP 409). |
| `rejected` | `apple_code_rejected` | Apple refused the code: used, expired, or for another app (HTTP 400). |
| `failed` | `revocation_not_configured` | The web service has no Apple key (HTTP 503). |
| `failed` | `database_unavailable` | A database error before the call to Apple (HTTP 503). |
| `failed` | `apple_client_rejected` | Apple refused the key, the key ID, or the team ID. Check the [Apple key](account-deletion.md#apple-key) (HTTP 503). |
| `failed` | `apple_unavailable` | Apple did not answer in time, or answered in an unexpected way (HTTP 503). |
| `failed` | `other` | An unexpected error (HTTP 503). The log line `Unexpected Apple revocation failure.` names the error type. |

### Account deletion sweep

The sweep records this signal once for each unfinished record that it tries
(#559). A sweep with no unfinished record records nothing. A sweep that cannot
read the records records one `failed` outcome with `database_unavailable`. A record that failed
before records a new outcome in each later sweep.

| Outcome | Reason | Meaning |
| --- | --- | --- |
| `succeeded` | | The Clerk user and the images are gone, and so is the record. |
| `failed` | `clerk_unavailable`, `storage_unavailable`, `database_unavailable`, or `other` | A step failed. The next sweep retries it. |
| `failed` | `deletion_not_configured` | The service that ran the sweep has no `CLERK_SECRET_KEY`. |

Monitor M9 fires on one `failed` outcome. See
[field beta operations](field-beta-operations.md#monitors).

### Player reports

`POST /api/reports/` records this signal once for each attempt (#567). A
created or repeated report carries the report reason. A refusal carries why.
The signal never carries the note, a name, a handle, or an ID.

| Outcome | Reason | Meaning |
| --- | --- | --- |
| `succeeded` | `inappropriate_photo`, `inappropriate_name`, `harassment`, `impersonation`, `under_18`, or `other` | The server stored a new report with this reason. |
| `already_pending` | The same reasons | The player already has an open report on this target. The server stored nothing. |
| `rejected` | `report_invalid` | The body had a wrong target, source, reason, field, or note. |
| `rejected` | `source_unknown` | The catch request or catch is not the caller's, or its review window closed. |
| `rejected` | `caller_ineligible`, or a target reason from tag preview | The caller cannot take part, or the scanned tag does not resolve to a catchable suit. See [target reasons](#target-reasons). |
| `rejected` | `target_ineligible` | The reported suit is disabled or its owner is disabled, or the reported player is disabled or has no profile. Other players no longer see that content. |
| `rejected` | `requests_unavailable` | The catch request gate is off. A report from a scanned tag or a catch request is refused. A report from catch history still works. |
| `rejected` | `self_report` | The target is the caller's own suit or profile. |
| `rejected` | `rate_limited` | The player sent 20 new reports in the last 24 hours. |

Monitor M10 fires on one `succeeded` outcome. See
[field beta operations](field-beta-operations.md#monitors).

### Notification alerts

The [notification worker](notification-worker.md) records these outcomes (#689).
`sent` and `failed` count alerts. One alert goes to every phone of one player and
can cover many events. `skipped` counts events that caused no alert.

| Outcome | Reason | Meaning |
| --- | --- | --- |
| `sent` | | At least one phone of the player has the alert, as far as the provider says. |
| `failed` | `unknown_result` | The send ended in a timeout or an unexpected error. The worker never repeats it. |
| `failed` | `refused` | The provider will never accept the message. |
| `failed` | `phone_gone` | The provider no longer knows any phone of the player. The worker deleted them. |
| `skipped` | `nothing_new` | The player already read the events, a request is no longer pending, or a session ended. |
| `skipped` | `no_phone` | The player has no registered phone. This is the normal result for most players. |
| `skipped` | `setting_off` | The player turned this kind of alert off. |
| `skipped` | `recipient_ineligible` | The player has no enabled, completed profile, or did not accept the current terms. |
| `skipped` | `too_old` | The event waited for more than 1 hour. |
| `skipped` | `switch_off` | The event is older than the last change of the operator switch. |

A temporary fault of the provider records nothing, because the worker tries again.
If such a fault lasts, then the events end as `too_old`.

### Credential resolution

| Outcome | Reason | Meaning |
| --- | --- | --- |
| `resolved` | | The credential identifies a catchable fursuit. |
| `rejected` | `payload_invalid` | The body or credential payload was malformed. |
| `rejected` | `caller_ineligible` | The scanning player cannot play at this convention. |
| `rejected` | `convention_unknown` | The convention in the URL does not exist. Usually a client bug. |
| `rejected` | a target reason | See [target reasons](#target-reasons). |

With the catch request gate on, `POST /api/catches/preview/` records this signal. A blocked player gets reason `blocked` and the neutral 404 (#506).

### Target reasons

Both catch confirmation and credential resolution return one identical 404 for
every target reason, so players cannot learn why a target is unavailable.
Only the telemetry distinguishes them. For catch confirmation, when several
apply, the first in this table is recorded.

Credential resolution checks in its own order: `activation_inactive` comes
before `target_ineligible`, and a convention that is not playable is reported
as `target_ineligible`, not `convention_not_playable`.

| Reason | Meaning | What a rise usually means |
| --- | --- | --- |
| `credential_unknown` | No credential has this token, or it belongs to another convention. | Guessing, a wrong-convention scan, or a client bug. |
| `credential_revoked` | The credential was revoked or rotated. | Stale credentials: players are scanning an old code. |
| `convention_not_playable` | The convention is missing or not playable. | The convention was paused or ended. |
| `target_ineligible` | The fursuit or its owner cannot currently be caught. | Owner or fursuit disabled, or the owner left the convention. |
| `activation_inactive` | The fursuit is not activated at this convention. | The owner deactivated it. |
| `session_inactive` | The fursuit has no running catch session. | The owner stopped the session, or never started one. |
| `session_expired` | The fursuit's catch session ran past its expiry. | Owners are not restarting sessions. |

### Catch sessions

| Outcome | Reason | Meaning |
| --- | --- | --- |
| `started` | | A new catch session was created. Restarting a session that is still running records nothing. |
| `start_rejected` | `owner_ineligible` | The owner cannot play at this convention. |
| `start_rejected` | `not_enrolled` | The owner is not enrolled. |
| `start_rejected` | `activation_ineligible` | The fursuit's activation cannot host a session. |
| `ended` | `owner` | The owner stopped it. |
| `ended` | `operator` | An operator ended it. |
| `ended` | `eligibility_lost` | The fursuit, owner, enrollment, activation, or convention stopped being eligible. |
| `ended` | `expired` | It had reached its expiry when it was ended. |

Session outcomes are recorded only after the database transaction commits.

### Authentication

Every outcome is `rejected`. A request with no `Authorization` header records
nothing here; on a protected route it appears only as a 401 in the request
metric.

| Reason | Meaning | What a rise usually means |
| --- | --- | --- |
| `malformed_header` | The header is not `Bearer <token>`. | A client bug. |
| `token_expired` | The Clerk session token has expired. | The mobile app is not refreshing tokens. |
| `token_not_yet_valid` | The token's issue or start time is in the future. | Clock skew on a client or server. |
| `token_invalid` | Signature, key ID, audience, authorized party, or token type is wrong. | A key or configuration mismatch between Clerk and the API, or probing. |
| `claims_missing` | The token verified but has no usable session or subject claim. | A Clerk token template or configuration change. |
| `verifier_misconfigured` | The API could not verify any token: key missing or unusable. | An API configuration problem. Clients still receive 401. |
| `user_resolution_unavailable` | The token verified, but the TailTag user could not be resolved (HTTP 503). | A database problem. |
| `account_deleted` | The token verified, but its account was deleted (HTTP 401 with body code `account_deleted`). A tombstone matched the subject (#555). | Old tokens after deletions. The M7 alert does not count it. |
| `other` | Clerk gave no reason, or the SDK failed unexpectedly. | Investigate from the request's log lines. |

## Common questions

- **Is the API up but catches are failing?** Compare
  `tailtag.catches.confirmation` `rejected` counts by `tailtag.reason` with
  `created` and `already_caught`. A rise in one target reason names the cause.
- **Stale credentials or server errors?** Stale credentials show as
  `credential_revoked`. Server errors record no domain outcome; they appear as
  `5xx` in `tailtag.http.server.requests` and as Sentry issues.
- **Are duplicate scans a problem?** No. `already_caught` is a successful
  outcome and returns 200.

## Limits

- A session that expires while nobody touches it records no `ended` outcome.
  Expiry is visible when a catch or scan is rejected with `session_expired`, or
  when the session is later ended.
- After an expired session has been ended, rejections report
  `session_inactive`.
- Outcome counts do not add up to the request metric. Unauthenticated requests
  and unexpected server errors have no domain outcome.
- `verifier_misconfigured` still returns 401 to clients, so clients cannot tell
  it from a bad token.
- Sentry counts can occasionally include a duplicate sample. During Development
  evidence, one outcome was stored twice with the same trace and timestamp while
  the host logs had one line for it. Treat log lines as exact and Sentry counts as
  close; a single extra count is not a double emission.

## Adding an outcome or reason

Values are add-only, because dashboards and alerts depend on them. Renaming or
removing one needs a maintainer decision and a plan for the dashboards that use
it.

1. Check the new value against the
   [telemetry privacy policy](../architecture/backend/telemetry-privacy.md). A
   value names a class of result. It never contains an ID, token, or free text.
2. Add the value to `Signal`, `Outcome`, or `Reason` in
   `services/api/observability/outcomes.py`. The privacy allow-list is derived
   from these enumerations, so no second list needs editing.
3. Record it with `record_outcome(signal, outcome, reason)` at the point where
   existing code already decides the result: the view's exception mapping, or
   the service that makes the transition. Wrap transitions made inside a
   database transaction in `transaction.on_commit`. Do not add a query or check
   only to choose an outcome.
4. Do not call `sentry_sdk.metrics` from feature code. The
   `direct-sentry-metrics` Semgrep rule rejects it.
5. Add a row to the acceptance tests in
   `services/api/tests/test_domain_outcome_telemetry.py` and to the tables in
   this guide.

## Development evidence

This evidence was recorded on Railway, before the Render move. Its log search
syntax is Railway syntax and does not work on Render.

Recorded on 2026-09-30 against Development deployment `7d3edb34` of `main` at
`f8eb380` (the #213 merge). Railway service logs were read through the CLI,
linked to project `TailTag`, environment `development`, service `api`. Sentry
metrics and errors were queried through the Sentry API.

Traffic:

- Six unauthenticated `/api/me/` requests: three with a non-bearer
  `Authorization` header and three with a bearer value that is not a token.
- One run of a temporary probe that followed the Wave 3 one-off probe security
  contract ([Wave 3 catching validation](../development/wave-3-catching-validation.md)).
  It used two synthetic Clerk Development users and fresh, revoked sessions for
  every request, and printed only stage names and status codes. It reconciled
  synthetic fixtures through the player APIs (profiles, enrollment in an active
  synthetic Convention created in Django admin, and one fursuit and activation),
  then ran the steps below. The probe was reviewed before running and deleted
  afterwards.

Results:

- **E-1 passed.** User B resolved User A's credential (`resolved`), confirmed
  the catch (201, `created`), and confirmed again (200, `already_caught`).
- **E-2 passed.** After User A rotated the credential, resolving the old one
  returned the unchanged 404 with `credential_resolution` `rejected` /
  `credential_revoked`. Confirming it as User A, who had not caught the
  fursuit, returned the unchanged 404 with `catches.confirmation` `rejected` /
  `credential_revoked`.
- **E-3 passed.** Starting the session recorded `started`; the owner's stop
  recorded `ended` / `owner`. Resolving the current credential afterwards
  recorded `rejected` / `session_inactive`.
- **E-4 passed.** A User B token used 75 seconds after issue returned 401 and
  recorded `authentication.verification` `rejected` / `token_expired`. The
  unauthenticated requests recorded `malformed_header` (3) and `token_invalid`
  (3).
- **E-5 passed.**
  - Railway had exactly one outcome line per step, in order, carrying only the
    allow-listed keys.
  - No line in the retrieved deployment logs (241 lines) contained a credential
    payload, Clerk user or session ID, bearer token, the Clerk secret, a handle,
    an email, or the synthetic fixture names.
  - No `Metric attribute rejected` warning appeared.
  - Sentry grouped every signal by `tailtag.outcome` and `tailtag.reason`, and
    no Development error events occurred in the window.

Railway filters work on outcome fields, alone or combined:
`@event:tailtag.catches.confirmation @tailtag_reason:credential_revoked`
returned exactly the matching line.

The probe's run matched Sentry exactly: nine outcome groups, each counted
once. Among the earlier unauthenticated requests, Sentry stored one
`malformed_header` sample twice (same trace and nanosecond timestamp) while
Railway had one line; see [limits](#limits).

The synthetic fixtures remain in Development for reuse. The validation catch
was deleted in Django admin afterwards, the catch session was left stopped, and
every Clerk session the probe created was revoked.
