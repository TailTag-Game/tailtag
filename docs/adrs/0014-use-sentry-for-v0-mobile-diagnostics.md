# Use Sentry for V0 mobile diagnostics

**Status:** proposed

**Related issues:** [#581](https://github.com/TailTag-Game/tailtag/issues/581) (this decision and its implementation), [#546](https://github.com/TailTag-Game/tailtag/issues/546) (the dry run that found the need), [#540](https://github.com/TailTag-Game/tailtag/issues/540), [#260](https://github.com/TailTag-Game/tailtag/issues/260)

**Field rules:** [V0 mobile diagnostics privacy policy](../architecture/mobile/diagnostics-privacy.md)

This ADR adds a mobile data flow to the observability decision in [ADR 0007](0007-v0-observability-backend.md). ADR 0007 stays in force for the API. The owner approves this ADR by merging it. The #581 implementation starts only after that merge.

## Context and constraints

On 12-04-2026, a dry-run tester reported two errors. The server logs explained only part of each one.

- "TailTag could not confirm your account": the logs show 11 requests that got a 401 in under 1 ms. The app records nothing, so nobody can confirm that a failed Clerk token fetch caused them.
- "The server is taking too long to answer": no request reached Render in the 18 minutes before the retry. The cause was on the phone or its network, but the logs cannot show which.

The app has no telemetry today. [Observability section 8](../architecture/backend/observability.md#8-out-of-scope) lists mobile telemetry as out of scope. The [privacy policy](../operations/privacy.md) says that Sentry stores only server reports.

The app already has two parts that this decision reuses:

- `ApiDiagnostic` in `apps/mobile/lib/core/api/api_diagnostic.dart`, an allow-listed record of each finished API call. Nothing reads it yet.
- `ApiFailureCategory` and `ClerkBridgeErrorCategory`, bounded enumerations of failure causes.

Render returns its edge request ID to clients in the `Rndr-Id` response header. The API logs the same value as `edge_request_id` and tags its Sentry events with it. That one ID can join an app report, the Render log line, and the API Sentry event.

Constraints:

- The app sends nothing when no error happens.
- The app sends only a fixed list of fields. A filter on the phone drops every other field.
- The app sends no player identifier and no persistent device identifier.
- The API ignores client trace and request IDs ([#260](https://github.com/TailTag-Game/tailtag/issues/260)). This decision keeps that rule.
- No new public API exists only for observability (ADR 0007).
- Store test builds use Render Development and the Clerk Development instance. No Production build exists.

## Decision

Use hosted Sentry for mobile error reports, in a new `tailtag-mobile` project in the existing TailTag Sentry organization. The app uses the `sentry_flutter` SDK. A report is one Sentry error event.

### What sends a report

| Event type | Trigger |
| --- | --- |
| `crash` | An unhandled Dart error |
| `api_failure` | A failed API call with category `connectivity`, `timeout`, `unauthenticated`, `rateLimited`, `server`, or `unexpected` |
| `token_fetch_failure` | A failed Clerk token fetch in `ClerkAuthSession.token()` |

A failed call with category `permission`, `notFound`, `conflict`, `validation`, or `cancelled` sends no report. These are normal results of play. The app adds them to the history only.

A token fetch failure sends one report. The API call that the app did not send goes into the history, not into a second report. Since #540, the app stops that request before it is sent, so no 401 follows.

### Fields

The [mobile diagnostics privacy policy](../architecture/mobile/diagnostics-privacy.md) is the canonical field list and the list of prohibited data. In summary, a report holds only:

- the event type, and the error type and stack frames for a `crash`
- the HTTP method, the OpenAPI `operationId`, the failure category, the HTTP status, the duration, and the `Rndr-Id` for an `api_failure`
- the token fetch error category for a `token_fetch_failure`
- the app version, build number, platform, OS major version, and environment
- the report code for the launch
- the history: app lifecycle changes, network type changes, and failed API calls from the last 5 minutes.

A report code is a random value that the app makes at each launch. The app shows it to the player, so that a player can quote it in a report. It identifies one launch and nothing else.

The app sends the `operationId`, such as `meRetrieve`, instead of a route template. The transport already knows it, and it maps to exactly one route in `services/api/openapi/schema.yaml`.

Exception messages are not sent. They can hold input text, and the error type with stack frames is enough to group errors.

### Native layer

`sentry_flutter` starts the native Sentry SDKs for Android and iOS. Native events do not pass through the Dart filter. The Android SDK also adds an installation ID to its own events. The app therefore starts the native SDK only to store and send Dart reports when the phone is offline. These native features are off:

- native crash handling
- ANR and app hang tracking
- automatic session tracking
- native breadcrumbs
- scope sync from Dart to the native layer
- client reports, screenshots, and view hierarchy capture.

Native crashes come from Play Console Android vitals and TestFlight crash reports instead. Those reports carry no report code.

### Environments and build modes

| Build | Sends reports |
| --- | --- |
| Release build with a DSN | Yes |
| Release build with no DSN | No |
| Debug build, profile build, or test run | No |

A DSN is the Sentry ingest address for a project. The app reads it from an optional `TAILTAG_DIAGNOSTICS_DSN` compile-time define. The owner keeps it in the gitignored `config/development.json`. It is never committed. Contributor builds have no DSN, so they send nothing.

Each report carries an `environment` that the app takes from the API base URL host:

| API host | Environment |
| --- | --- |
| `dev.tailtag.app` | `development` |
| `127.0.0.1` or `localhost` | `local` |
| Any other host | `unknown` |

During the `#580` transition, `diagnostics_setup.dart` also maps the legacy
Render Development host (`tailtag-api-development.onrender.com`) to
`development` until existing tester builds move to `dev.tailtag.app`. This
follows [observability section 4](../architecture/backend/observability.md#4-environments): the environment comes from what the build targets, not from a separate value that can drift. Staging and Production rows join this table when builds target them.

### Provider settings

| Setting | Value |
| --- | --- |
| Project | `tailtag-mobile`, separate from the API project |
| IP addresses | "Prevent Storing of IP Addresses" on. The SDK sets `sendDefaultPii` to false. |
| Server-side scrubbing | Default data scrubbers on, as a second layer behind the filter on the phone |
| Location | An advanced scrubbing rule, `[Remove] [Anything] from [$user.geo.**]`. Sentry finds a city from the connection IP address, even when it does not store that address. |
| Retention | 30 days, fixed by the Sentry Developer plan ([telemetry retention section 3](../architecture/backend/telemetry-retention-access.md#3-retention-by-class)) |
| Access | The observability owner only, as for the API project |

### Consent

V0 test builds send reports with no toggle. The privacy policy states this. The testers are a controlled group of adults. The opt-in or opt-out choice for Production waits for Production readiness.

## Alternatives considered

| Option | Why not |
| --- | --- |
| Sentry, in the existing API project | Observability section 4 uses one project for each service. Mixed platforms make filters and alerts harder, and a later access split needs separate projects. |
| Firebase Crashlytics | It sends an installation identifier by design. That breaks the no-device-identifier constraint. It also adds a vendor. |
| Bugsnag or Embrace | Each adds a second error vendor, account, and SDK for the same job. |
| A TailTag ingest route on the API | ADR 0007 rules out a new public API only for observability. It also needs storage, access, and retention work that Sentry already has. |
| Native crash capture with a filter in Kotlin and Swift | It needs three copies of the filter that must stay in step. Play Console and TestFlight already report native crashes for store test builds. |
| A pure-Dart Sentry SDK with no native layer | Reports made while the phone is offline are lost. Timeout and connectivity reports are the ones this decision exists for. |

## Consequences and risks

- New dependencies: `sentry_flutter` and `connectivity_plus`. `sentry_flutter` 10 and later needs Swift Package Manager on iOS. The app already uses it.
- Shared quota: the Developer plan has one monthly error quota for every project in the organization. A mobile flood can use up the API quota. The app limits reports for each launch, as the privacy policy describes. The owner reads the current quota on Sentry's pricing page before approval.
- Disk queue: unsent reports wait in the SDK disk queue until the SDK sends or drops them. A queued report holds its report code. The app itself never stores the code.
- Store answers: the App Store and Play answers gain crash data rows. The app sends no identifier. The App Store Diagnostics rows still say "linked to the player", because a player can quote a report code and a maintainer can join a `Rndr-Id` to a server log line. The owner chose this answer on 12-11-2026 for the app rows and the server rows.
- Native crashes: Sentry does not see them. Play Console and TestFlight do, without a report code.
- Readable stack traces: store builds do not use Dart obfuscation, so Dart frames keep their function names. If the first owner check of a store build shows no names, a follow-up adds `--split-debug-info` and symbol upload. That follow-up needs a Sentry auth token on the owner's machine.
- Policy order: the privacy policy and store answers change before a store build with diagnostics ships.

## Validation and rollback

This ADR is accepted when these are true for a store test build in Development:

- An API failure report shows the fields above and a `Rndr-Id`, and the runbook finds the matching Render log line by `edge_request_id`.
- A token fetch failure report and a later API failure report from the same launch carry the same report code.
- A session with no errors sends nothing.
- The filter test passes.

The owner records each provider setting and the date it was set below, with no screenshots or provider URLs.

| Setting | Set on |
| --- | --- |
| `tailtag-mobile` project created | 12-11-2026 |
| Prevent Storing of IP Addresses | On for the whole organization, seen on 12-11-2026 |
| Default data scrubbers | On by default for the project, seen on 12-11-2026 |
| Location removal rule | 12-11-2026. Reports sent after that show no location. |

Rollback is two-way. An empty DSN turns diagnostics off with no app change. Removing the SDK returns the app to no telemetry, with no data migration. Sentry deletes stored reports after 30 days. A different provider needs a new ADR.
