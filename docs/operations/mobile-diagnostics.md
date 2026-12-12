# Mobile diagnostics runbook

**Related:** [ADR 0014](../adrs/0014-use-sentry-for-v0-mobile-diagnostics.md), [mobile diagnostics privacy policy](../architecture/mobile/diagnostics-privacy.md), [backend logging and request correlation](backend-logging.md), [telemetry evidence preservation](telemetry-evidence-preservation.md)

Use this runbook when a player reports a problem in the app. It goes from the player's report code to the app reports, then to the Render log line and the API Sentry event.

A report code is a random value that the app makes at each launch, shown as `XXXX-XXXX`. The player sees it in the account menu and on each error banner.

## Before you start

- Sentry keeps app reports for 30 days. Render keeps logs for 14 days. Start on the day of the report.
- You need the observability owner's Sentry and Render access.
- Never paste a Sentry or Render URL, a raw log line, or a stack trace into an issue or the repository. Follow the [evidence preservation runbook](telemetry-evidence-preservation.md).

## Steps

1. Get the report code and the approximate time from the player. If the player does not have the code, ask for the time and the error text.
2. In Sentry, open the `tailtag-mobile` project. Search for `report_code:XXXX-XXXX`. Every report from that launch shows.
3. For each report, read the `event_type` tag:

   | `event_type` | What it means |
   | --- | --- |
   | `api_failure` | An API call failed. Read `operation_id`, `failure_category`, `http_response_status_code`, `duration_ms`, and `rndr_id`. |
   | `token_fetch_failure` | The app failed to get a Clerk token, either before a request or in the session check after a `401`. Read `token_error_category`, then go to step 4. |
   | `crash` | An unhandled Dart error. Read the error type and the stack frames. |

4. Read the history (Sentry breadcrumbs) of each report. It holds the lifecycle changes, network changes, and failed API calls from the 5 minutes before the report. An `api_failure` entry with `not_sent` set is a call that a token fetch failure stopped.
5. If a report, or an `api_failure` entry in its history, has an `rndr_id`, that request reached Render:
   - In Render, search the service logs for that value. It equals `edge_request_id` in the API log line and `requestID` in the Render HTTP request log. See [backend logging](backend-logging.md).
   - In Sentry, search the API project for `edge_request_id:<value>` to find any API error event for the same request.
6. If an `api_failure` report has no `rndr_id`, read `http_response_status_code` first. A `token_fetch_failure` report never has either value, so use its history instead. A `401` entry there means that a response reached the app.
   - If it has a status, a response arrived, but you cannot join it to a Render log line. The local API sends no `Rndr-Id`, and the filter drops a header value with the wrong shape.
   - If it has no status, no response reached the app. The request either never left the phone or got no answer. Check the history for a network change to `none` or a move to the background just before it.
7. To find the API path of an `operation_id`, change each capital letter to an underscore and the lowercase letter. For example, `catchPreview` becomes `catch_preview`. Then search `services/api/openapi/schema.yaml` for `operationId: <changed value>`.

## Native crashes

Sentry does not receive native Android or iOS crashes. These reports carry no report code, so match them by time and build number.

- Android: Play Console, the app, then Android vitals, then Crashes and ANRs.
- iOS: App Store Connect, the app, then TestFlight, then Crashes. Testers choose whether to share them.

## If nothing shows

- No reports for the code: the launch had no reported failure. Business results such as `conflict` or `validation` go into the history only. Check whether a later report from the same launch holds them.
- Reports stop after 25: the app sends at most 25 reports in one launch.
- One report for many failures: the app merges reports of the same kind within 60 seconds. The history of the next report holds the merged calls.
