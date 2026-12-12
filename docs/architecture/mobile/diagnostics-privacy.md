# V0 mobile diagnostics privacy policy

**Status:** proposed with [ADR 0014](../../adrs/0014-use-sentry-for-v0-mobile-diagnostics.md)

**Related:** [#581](https://github.com/TailTag-Game/tailtag/issues/581), [backend telemetry privacy policy](../backend/telemetry-privacy.md), [telemetry retention and access policy](../backend/telemetry-retention-access.md), [privacy policy and store answers](../../operations/privacy.md)

This is the canonical rule set for what the mobile app sends in an error report. [ADR 0014](../../adrs/0014-use-sentry-for-v0-mobile-diagnostics.md) records the provider decision. The backend telemetry privacy policy still governs the API.

A report is one Sentry error event that the app sends after a failure. The rules are the same in every environment.

## 1. Prohibited data

The app never sends these, in any report or history entry:

- tokens, headers, request bodies, response bodies, QR payloads, presigned URLs, or query strings
- the raw request path
- Clerk IDs, email addresses, names, handles, or photos
- internal TailTag entity IDs
- device identifiers, such as the advertising ID, the vendor ID, the Android ID, or an installation ID
- the network name, the carrier, or the IP address
- the exact device model, the device name, free storage, battery, locale, or time zone
- taps, screen text, screenshots, or the view hierarchy
- exception messages, local variables, or source lines
- server `detail` text and validation field messages.

## 2. Allowed fields

The filter keeps only the fields in this section. It drops every other field.

### Event fields

| Field | Values | When |
| --- | --- | --- |
| `event_id`, `timestamp`, `level` | Set by the SDK | Every report |
| `release` | `tailtag_mobile@<version>+<build number>` | Every report |
| `environment` | `development`, `local`, or `unknown`, from the API base URL host ([ADR 0014](../../adrs/0014-use-sentry-for-v0-mobile-diagnostics.md#environments-and-build-modes)) | Every report |
| `sdk.name`, `sdk.version` | Set by the SDK | Every report |
| `exception.type` | The Dart error type, such as `StateError` | `crash` only |
| `exception.stacktrace.frames` | Each frame keeps only `function`, `module`, `filename`, `abs_path`, `lineno`, `colno`, `in_app`, `platform`, and `instruction_addr` | `crash` only |
| `message` | A title that the filter builds from tag values that passed, such as `api_failure meRetrieve timeout` | `api_failure` and `token_fetch_failure` |
| `fingerprint` | The same tag values as a list, so that Sentry groups reports by kind | `api_failure` and `token_fetch_failure` |

### Tags

Tags are searchable in Sentry. Their values are constants, enumeration names, or bounded numbers.

| Tag | Values | When |
| --- | --- | --- |
| `event_type` | `crash`, `api_failure`, or `token_fetch_failure` | Every report |
| `report_code` | The report code for the launch, as `XXXX-XXXX` | Every report |
| `os_name` | `android` or `ios` | Every report |
| `os_major` | The OS major version, such as `17` | Every report |
| `http_request_method` | `GET`, `POST`, `PUT`, `PATCH`, `DELETE`, or `UNKNOWN` | `api_failure` |
| `operation_id` | An OpenAPI `operationId` from `services/api/openapi/schema.yaml`, such as `meRetrieve` | `api_failure` |
| `failure_category` | A value of `ApiFailureCategory` | `api_failure` |
| `http_response_status_code` | The HTTP status, or absent when no response arrived | `api_failure` |
| `duration_ms` | Whole milliseconds | `api_failure` |
| `rndr_id` | The `Rndr-Id` response header, only when a response arrived and the value is 1 to 64 characters of `[A-Za-z0-9_-]` | `api_failure` |
| `token_error_category` | A value of `ClerkBridgeErrorCategory`, or `unexpected` for any other error, or `missingToken` for a null or empty token | `token_fetch_failure` |

The `rndr_id` pattern is the same pattern that the API uses for `edge_request_id`.

### History entries

The history is a list of recent events that the app keeps in memory. Each entry is one Sentry breadcrumb with a timestamp, a category, and these data keys only:

| Category | Data keys | Values |
| --- | --- | --- |
| `lifecycle` | `state` | `opened` at the first frame, `resumed` for resumed, `backgrounded` for paused or hidden |
| `network` | `type` | `wifi`, `mobile`, or `none`, from `connectivity_plus` |
| `api_failure` | `http_request_method`, `operation_id`, `failure_category`, `http_response_status_code`, `duration_ms`, `rndr_id`, `not_sent` | As in the tags table. `not_sent` is `true` when a token fetch failure stopped the request. |

The app does not record the inactive or detached lifecycle states.

## 3. The filter

The filter is the Sentry `beforeSend` hook. It runs on every Dart event before the SDK stores or sends it.

- It builds a new event from the allowed fields in section 2. It does not delete known bad fields from the original event. A field that a later SDK version adds is therefore dropped.
- It checks each tag and breadcrumb value against its allowed values. It drops a value that does not match. For `operation_id`, the check is the lower camel case shape of an operationId, which no path, query, or entity ID can match.
- It builds `message` and `fingerprint` itself from tag values that passed. It never copies them from the original event.
- If the filter throws, the SDK drops the event.
- A test builds an event that holds each item in section 1, an exception message, and each field outside section 2. The filter must remove all of them and keep every allowed field.

Sentry server-side scrubbing is a second layer, not the control.

## 4. Reports and limits

- Given a failed API call with category `connectivity`, `timeout`, `unauthenticated`, `rateLimited`, `server`, or `unexpected`, the app sends an `api_failure` report.
- Given a failed API call with category `permission`, `notFound`, `conflict`, `validation`, or `cancelled`, the app adds a history entry and sends no report.
- Given a Clerk token fetch fails, the app sends one `token_fetch_failure` report. The API call that the app did not send goes into the history with `not_sent` set. It sends no second report.
- Given more reports with the same `operation_id` and `failure_category` arrive within 60 seconds, the app sends the first one and adds the rest to the history.
- Given more token fetch reports with the same `token_error_category` arrive within 60 seconds, the app sends the first one.
- Given the session check after a `401` fails with an error, the app sends a `token_fetch_failure` report the same way.
- Given the session check after a `401` finds no active session, the app signs the player out and sends no token report.
- Given a launch has sent 25 reports, the app sends no more reports in that launch.
- Given a session has no errors, the app sends nothing.

## 5. History

- The app keeps the history in memory only.
- It keeps entries from the last 5 minutes, with at most 100 entries.
- A report carries every entry in that window.
- The app sends the history only inside a report.

## 6. Report code

- The app makes a new code at each launch: 8 characters of Crockford base32 from `Random.secure`, shown as `XXXX-XXXX`. Crockford base32 leaves out letters that look like digits.
- A resume from the background keeps the same code.
- The account menu shows the code as selectable text. Every error status banner shows a second line: "Report code: XXXX-XXXX". That includes the generic error banners and each banner for "TailTag could not confirm your account".
- When diagnostics are off, the app shows no code.
- The app never writes the code to its own storage.
- Unsent reports in the SDK disk queue hold their code until the SDK sends or drops them.

## 7. SDK settings

These `sentry_flutter` settings are fixed in code:

| Setting | Value |
| --- | --- |
| `sendDefaultPii` | `false` |
| `enableNativeCrashHandling` | `false` |
| `anrEnabled` and `enableAppHangTracking` | `false` |
| `enableAutoSessionTracking` | `false` |
| `enableScopeSync` | `false` |
| `sendClientReports` | `false` |
| `attachScreenshot` and `attachViewHierarchy` | `false` |
| Automatic native and Flutter breadcrumbs | Off. Only the history in section 5 adds breadcrumbs. |
| Tracing and profiling | Off |
| Android NDK crash handler | Off, through `io.sentry.ndk.enable` set to `false` in `AndroidManifest.xml`. `sentry_flutter` has no Dart setting for it. A test checks the manifest. |

The native SDK runs only to store and send Dart reports when the phone is offline. If a setting name changes in a later SDK version, the replacement keeps the same effect.

## 8. Known limitations

- Native crashes are not in Sentry. Play Console Android vitals and TestFlight crash reports hold them, without a report code.
- A maintainer can join a `rndr_id` to a Render log line, and that log line can hold an internal user ID. The app itself sends no identifier.
- The SDK adds an envelope header to each report, outside the filter. It holds the event ID, the SDK name and version, the send time, the release, the environment, the DSN public key, and a random trace ID for the launch. None of these identifies a player or a device. The app sends no trace ID on API requests, so the #260 rule still holds.
- Render and Sentry see the IP address of each connection. Sentry does not store it, because "Prevent Storing of IP Addresses" is on. Sentry also finds a city from that address. A scrubbing rule on the project, `[Remove] [Anything] from [$user.geo.**]`, removes the city before storage. A new Sentry project needs the same rule.

## 9. Extending the policy

Every addition needs a filter test and a review against section 1. Update this document and the store answers in [privacy policy and store answers](../../operations/privacy.md) in the same pull request.

- New tag or history key: add it to section 2 with a bounded value set.
- New event type: add it to section 2 and section 4, and to the table in [ADR 0014](../../adrs/0014-use-sentry-for-v0-mobile-diagnostics.md#what-sends-a-report).
- A coarse device model family: this needs a separate decision first, and only if a defect depends on the device model.
