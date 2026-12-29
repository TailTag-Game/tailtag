# TailTag API

`services/api` is TailTag's V0 Django API foundation. It provides Django
administration, PostgreSQL-backed liveness/readiness checks, the authenticated
identity-proof endpoint at `GET /api/me/`, and OpenAPI schema/documentation
infrastructure. It also defines TailTag's application-user identity, verifies
Clerk requests, resolves verified identities for DRF requests, and provides the
authenticated V0 player-profile surface. Gameplay APIs remain outside this
service's current product scope.

The service uses Python 3.13, Django, Django REST Framework, PostgreSQL 17,
`uv`, Ruff, strict Pyright, pytest, drf-spectacular, Gunicorn, and Docker. This is
the detailed operating reference for API contributors; the concise fresh-clone
journey is in [Getting Started](../../docs/development/getting-started.md).

Maintainers operating or recovering the shared Render development backend
should use the [backend development delivery operations guide](../../docs/development/backend-delivery-operations.md).

## Current foundation boundary

`accounts.User` is Django's configured user model and TailTag's canonical
application identity. The dedicated `profiles` module owns V0 player product
state, and the `fursuits` module owns durable, owner-scoped participating
character records.

The POC application migrations were intentionally reset. On a clean database,
`task api-migrate` applies the approved TailTag and Django framework migrations;
future TailTag domain migrations require approved feature work. Historical
Django POC documents remain evaluation evidence and are not current setup
instructions.

## Application identity contract

A TailTag application user and a Clerk user are related identities with
different responsibilities:

- `accounts.User.id` is the repository-standard `BigAutoField` primary key and
  canonical identity inside TailTag.
- `accounts.User.clerk_user_id` is the required, unique link to the external
  Clerk authentication-provider identity. It is opaque, case-sensitive, and is
  neither a TailTag primary key nor a domain foreign identity.
- `accounts.User.is_staff` and the inherited Django password, last-login,
  superuser, group, and permission fields support Django administration. They do
  not define TailTag product roles or account lifecycle behavior.
- Ordinary application-user creation rejects Django privilege flags and local
  Django passwords. A normal `is_staff=True` operator can use a usable local
  Django password for Django administration; ordinary non-staff application
  users cannot. Configured password validation compares that password with the
  administrative user's Clerk ID. The dedicated Staging provisioning procedure
  is in the [operator authorization and audit runbook](../../docs/operations/operator-authorization-audit.md).
- No email address, username, display name, avatar, biography, profile state, or
  gameplay data is stored on the application-user model.

When Clerk request authentication is enabled, the completed request flow is:

```text
Bearer token -> verified Clerk subject -> exact TailTag user resolution or
minimal first-use provisioning -> accounts.User as request.user
```

The application-facing contract is provider-neutral: successful DRF
authentication exposes the resolved `accounts.User` as `request.user` and
leaves `request.auth` as `None`. Request code must use the TailTag application
identity rather than treating an external provider identity as a domain foreign
key.

Model declarations must refer to the configured user model, never to a Clerk ID:

```python
from django.conf import settings
from django.db import models


class FutureDomainModel(models.Model):
    user = models.ForeignKey(settings.AUTH_USER_MODEL, on_delete=models.CASCADE)
```

Runtime code that needs the model class uses
`django.contrib.auth.get_user_model()`. Domain rows store the resulting TailTag
primary key in their foreign-key columns. Do not use `clerk_user_id` as a domain
foreign key, expose it as TailTag's canonical identity, or copy other fields from
Clerk into this model without a separately approved requirement.

### Existing development database prerequisite

The initial custom-user migration is the supported baseline for a fresh
PostgreSQL database. A database that already applied Django's admin migrations
while `AUTH_USER_MODEL` was `auth.User` has an incompatible applied migration
graph and admin-log foreign key; #95 intentionally does not rewrite that history
in place.

Do not deploy this user-model switch to an already-migrated development database
until maintainers have separately authorized and coordinated its reset or
transition. The normal `task api-migrate` and the Render pre-deploy migration command
do not perform that operation. This repository contains no production
environment, and #95 does not authorize any database or environment reset.

## Local configuration

Before using either supported workflow, create the ignored local environment
file from the repository root:

```bash
cp services/api/.env.example services/api/.env
```

The template contains safe local-only defaults and no real secrets. `.env` is
ignored by Git: never commit it, paste it into tickets, or share it as a log
attachment. Local Django settings load `services/api/.env`; production settings
do not load it implicitly.

| Setting | Required | Used by |
| --- | --- | --- |
| `DATABASE_URL` | Yes | Django database connection. The native template uses `127.0.0.1:5432`. |
| `DJANGO_SECRET_KEY` | Yes | Django. The template value is safe only for local development. |
| `POSTGRES_DB` | Yes for Compose | PostgreSQL 17 bootstrap. |
| `POSTGRES_USER` | Yes for Compose | PostgreSQL 17 bootstrap. |
| `POSTGRES_PASSWORD` | Yes for Compose | PostgreSQL 17 bootstrap. |
| `DJANGO_ALLOWED_HOSTS` | No | Django; local settings have safe defaults when omitted. |
| `DJANGO_CSRF_TRUSTED_ORIGINS` | No | Django; local settings have safe defaults when omitted. |

Django reads its database connection only from `DATABASE_URL`; it does not read
`POSTGRES_*`. Compose uses `POSTGRES_*` to bootstrap PostgreSQL and gives
containerized Django a `db:5432` connection. Native Django uses the explicit
`DATABASE_URL` in `.env` and reaches the same published database at
`127.0.0.1:5432`. This hostname difference is expected: container and host
processes are in different network namespaces.

PostgreSQL 17 is the supported local major version. There is no SQLite fallback
and host-installed PostgreSQL is not a supported contributor workflow. If `.env`
is absent or `DATABASE_URL` is invalid, local Django stops with a sanitized
configuration error that does not print credentials.

## V0 media storage and image handling

The local settings profile used by native Django, direct Compose, and the
devcontainer stores media on the ignored `services/api/.media/` filesystem
directory (the Django `MEDIA_ROOT`), with `/media/` as its local URL base. Do
not add R2 credentials to `.env`: ordinary automated tests override storage
with Django in-memory storage or focused fakes and make no R2 or other
object-storage network requests.

The reusable media boundary accepts only fully decoded JPEG, PNG, and static
WebP images. It rejects source streams over 10 MiB, decoded images over
25,000,000 pixels, malformed or truncated data, decompression-bomb warnings or
errors, animated WebP, and all other formats (including SVG, GIF, HEIC/HEIF,
and AVIF). Filename, extension, and claimed content type are not authorities.

Accepted images are orientation-normalized and re-encoded in their decoded
format: JPEG becomes `image/jpeg` with `.jpg`, PNG becomes `image/png` with
`.png`, and WebP becomes `image/webp` with `.webp`. The stored canonical bytes
exclude source EXIF, XMP, comments, textual chunks, ICC data, and other source
metadata; the source byte stream is not retained. Cropping, presentation
resizing, thumbnails, filters, and alternate renditions are outside V0.

Production uses the private S3-compatible storage backend and fails at startup
unless all five Render service variables are present and valid:

| Variable | Requirement |
| --- | --- |
| `MEDIA_STORAGE_ENDPOINT_URL` | HTTPS root endpoint URL. |
| `MEDIA_STORAGE_BUCKET_NAME` | Private development bucket name. |
| `MEDIA_STORAGE_REGION` | S3-compatible bucket region. |
| `MEDIA_STORAGE_ACCESS_KEY_ID` | Minimum-scope object-storage credential identifier. |
| `MEDIA_STORAGE_SECRET_ACCESS_KEY` | Matching secret credential. |

These are production-only variables, not local defaults. Record only their
names and ownership; never commit, print, ticket, or otherwise disclose their
values. The storage backend permits only opaque server-generated keys and only
creates 600-second presigned `GET` read URLs. Such URLs are bearer credentials:
they must not be persisted, logged, or copied into documentation. V0 has no
public bucket URL, presigned upload URL, or direct-to-R2 upload path.

### Opt-in live Development storage verification

The only supported live storage check is maintainer-run from the checked-out
branch. Render has no command that copies service variables into a local
process, so the check runs locally with values that the maintainer enters at
hidden prompts. The
[backend development delivery operations guide](../../docs/development/backend-delivery-operations.md#smoke-checks)
has the exact command block. It ends with:

```bash
TAILTAG_MEDIA_STORAGE_SMOKE_CONFIRM=run-r2-render-development-media-storage-smoke \
task api-media-storage-smoke
```

It is not part of `task api-check`, application startup, deployment, or
ordinary CI. The command requires the pinned Render Development service ID, the
fixed confirmation value above, production Django settings, and
`S3MediaStorage`; it rejects production and any unknown target. It uses only
synthetic canonical image bytes, verifies upload, existence, a 600-second
presigned GET with exact byte equality, deletion, and confirmed absence. Its
cleanup and post-delete absence checks are fatal if they fail.

Its fixed pre-upload failure stage is `prepare synthetic image`, covering
opaque-key creation and canonical synthetic-image generation. `upload` is
reserved for a storage write failure after preparation succeeds.

The command emits only sanitized stage results and safe target identity. Do not
record or share storage identifiers, credentials, object keys, presigned URLs,
request signatures, or response material as evidence. The operations guide
contains the required private-bucket provisioning steps and sanitized evidence
template.

Media lifecycle operations are deliberately narrow. Replacement uploads the
new object, commits the new database reference, then best-effort deletes the
old object. A failed commit triggers best-effort deletion of the new object
while preserving the original exception. Optional removal commits an absent
reference before best-effort deletion of the prior object. Failed cleanup after
a successful commit can leave an orphan; the committed reference remains
authoritative. V0 provides no generalized garbage collection, bucket inventory
reconciliation, account/fursuit deletion handling, or generic asset-lifecycle
platform. An application rollback neither restores nor deletes R2 objects.

For the required Render Development setup, controlled validation, and rollback
boundary, follow the [backend development delivery operations guide](../../docs/development/backend-delivery-operations.md).

## Clerk request authentication and identity resolution (#96/#97)

Clerk request authentication is disabled by default. Set
`CLERK_AUTHENTICATION_ENABLED=true` only when the following complete
configuration is available:

| Setting | Required | Purpose |
| --- | --- | --- |
| `CLERK_AUTHENTICATION_ENABLED` | No; defaults to `false` | Enables Clerk bearer-token verification. |
| `CLERK_JWT_KEY` | Yes when enabled | Configured Clerk instance JWT public key used for verification. |
| `CLERK_AUTHORIZED_PARTIES` | Yes when enabled | Comma-separated list of authorized parties. The `azp` rule below uses it. |
| `CLERK_SECRET_KEY` | No | Clerk Backend API secret key (`sk_...`) for account deletion only (#555). Without it, `DELETE /api/account/` returns 503. The daily cron job also needs it, with authentication disabled, to finish account deletions (#559). |
| `APPLE_SIGN_IN_PRIVATE_KEY`, `APPLE_SIGN_IN_KEY_ID`, `APPLE_SIGN_IN_TEAM_ID` | No | The Apple key for Sign in with Apple revocation (#561). Set all three or none. A partial or malformed set stops startup. Without them, `POST /api/account/apple-revocation/` returns 503 and account deletion still works. |

The verifier checks the `azp` claim (authorized party, the web origin that asked
for the token) itself. In Development and Staging, the rule is:

- If a token has an `azp` claim, the value must be in `CLERK_AUTHORIZED_PARTIES`.
  Otherwise the API returns `401`. This kind of token has no extra lifetime
  limit. Its `exp` claim still applies.
- If a token has no `azp` claim, the API accepts it only when `exp - iat` is 60
  seconds or less. The native mobile app sends tokens of this kind. A longer
  lifetime gives `401`.

The 60-second limit is the default session-token lifetime of a Clerk instance.
If a maintainer changes that lifetime in the Clerk dashboard, the
`_MAX_LIFETIME_WITHOUT_AUTHORIZED_PARTY_SECONDS` constant in
`authentication/clerk.py` must change in the same release. See the
[native session-token acceptance spec](../../docs/specs/2026-10-16-native-session-token-acceptance.md)
and issue [#329](https://github.com/TailTag-Game/tailtag/issues/329).

Verification uses Clerk backend SDK 7.0.0 with the configured instance JWT
public key and does not make network requests. It does not require, read, or
document a Clerk secret key or publishable key. TailTag does not independently
validate or claim to validate `iss`.

TailTag accepts exactly one `Bearer` token credential in the `Authorization`
header; the scheme is case-insensitive. An absent header causes no verification
attempt. Every supplied malformed or invalid credential fails with the same
generic authentication failure.

The SDK is explicitly configured to accept a `session_token`. TailTag also
requires the verified claims to include nonempty `sid` as a session-bound
discriminator and nonempty `sub`. The resulting
`VerifiedClerkIdentity` is immutable and exposes only the subject; it never
exposes `sid` or raw claims downstream.

When enabled, `TailTagAuthentication` is the sole global DRF authentication
class. It verifies a supplied credential, passes only the verified subject to
the resolver, and returns the resolved application user with `request.auth` set
to `None`. Authentication is global, but authorization is not: this change adds
no global permission class, so existing `AllowAny` views remain public for
headerless requests. A supplied invalid Bearer credential still fails
authentication before permissions run.

### V0 product API boundary

`/api/` is the current V0 product API namespace. No URL API-version prefix is
established: do not infer `/api/v0/`, `/api/v1/`, or another versioned path from
the V0 product milestone.

`GET /api/me/` is the first product endpoint. It explicitly declares
`IsAuthenticated` and returns only the authenticated TailTag application-user
primary key as `{"id": <integer>}`. It is an identity-proof endpoint, not a
player profile, user-directory, or reusable user representation; it never
exposes Clerk identifiers or other account/profile fields.

TailTag authentication is globally available through the configured
authentication class. Endpoints requiring an authenticated TailTag user
explicitly declare `IsAuthenticated`; there is no global default permission
class. Public health, OpenAPI schema, and documentation views remain public.

When authentication is explicitly disabled, the authenticator does no Clerk
verification or database resolution and the request remains anonymous. Enabled
authentication still requires the complete configuration above; missing or
invalid enabled configuration fails closed while settings load rather than
silently making requests anonymous.

The resolver matches the verified subject exactly and, on first use, provisions
only the minimal application user. PostgreSQL's Clerk-ID uniqueness constraint
is the authoritative guard for simultaneous first use: the resolver recovers
only the expected duplicate-insert race and returns the row created by the
winning request. Other integrity failures are not treated as successful
provisioning.

A conservatively classified transient persistence dependency failure becomes a
fixed generic `503 Service Unavailable` response. Unexpected persistence,
invariant, programming, schema, integrity, or unclassified database failures
remain on the generic `500` path. Public responses do not expose credentials,
external subjects, SQL, connection information, constraint details, or provider
internals.

`DELETE /api/account/` deletes the signed-in player's account
([#555](https://github.com/TailTag-Game/tailtag/issues/555)). Account deletion
is the only code that calls the Clerk Backend API, with the optional
`CLERK_SECRET_KEY`. The server commits the deletion first, and then deletes the
Clerk user and the images. If one of those steps fails, the daily
`sweep_account_deletions` command finishes it
([#559](https://github.com/TailTag-Game/tailtag/issues/559)). After a deletion, a tombstone makes the resolver reject
the deleted subject with 401 and the body code `account_deleted` instead of
creating a new user. The
`delete_player_account` management command runs the same deletion for a web
request. See [account deletion](../../docs/operations/account-deletion.md).

Issue #99 owns reusable and live developer tooling. Issue #100 owns the
historical Railway validation. This README makes no claim about provider metadata sync,
webhooks, or production operations.

## V0 player profiles

The dedicated `profiles` module owns player-facing product state separately
from canonical `accounts.User` identity. Its authenticated endpoints are:

```text
GET   /api/profile/
PUT   /api/profile/
PATCH /api/profile/
PUT   /api/profile/avatar/
DELETE /api/profile/avatar/
```

Profile reads and successful mutations return exactly `handle`, `display_name`,
`avatar_url`, `onboarding_complete`, and `is_enabled`. `handle` is normalized to
lowercase before validation and persistence; `display_name` is NFC-normalized,
trimmed, and has internal Unicode whitespace collapsed. Initial onboarding is
the atomic `PUT` of both valid text fields. After onboarding, `PUT` replaces the
complete text profile and `PATCH` changes either or both fields. Avatar upload,
replacement, and removal are independent of onboarding.

Every application user has a conceptual incomplete, enabled profile. A profile
surface read may lazily materialize its otherwise invisible default row; this
does not occur during Clerk identity resolution or application-user creation.
Profile mutations require both authentication and an enabled profile. Disabled
players retain profile-read and identity-proof access, while their text and
avatar mutations return `403`. Later domains must use the non-creating,
fail-closed participation-eligibility predicate rather than treating a profile
read as eligibility.

Only opaque avatar object keys persist. Read URLs are generated fresh when a
profile is represented and are never persisted or logged. Profile tests use
PostgreSQL plus deterministic in-memory or recording media storage and make no
Clerk or object-storage network requests. `GET /api/me/` remains identity-only,
returning only the TailTag application-user ID; it is not a profile endpoint.
There is no Issue #113 live profile smoke command.

## V0 fursuits

The `fursuits` module owns a durable participating-character record. A fursuit
belongs to exactly one TailTag application user (`accounts.User`); its owner is
immutable and no Clerk identifier is stored or exposed. Its name and required
photo can be updated by its owner, while `is_enabled` is a global,
operator-controlled moderation state. Player representations contain only the
fursuit ID, name, fresh short-lived `photo_url`, and read-only `is_enabled`.
Object keys and persistent URLs are never exposed.

Authenticated players use these owner-scoped endpoints:

```text
POST  /api/fursuits/
GET   /api/fursuits/
GET   /api/fursuits/stats/
GET   /api/fursuits/{id}/
PATCH /api/fursuits/{id}/
PUT   /api/fursuits/{id}/photo/
```

`POST` accepts a required name and required photo as closed multipart input.
`PATCH` accepts only a name as closed JSON input, and photo replacement accepts
only one photo as closed multipart input. Creation is intentionally
non-idempotent: each successful repeated request creates a distinct fursuit.
The owner list is unpaginated and ordered by ascending ID. Missing and
cross-owner detail IDs both return `404`; player endpoints never permit owner,
enablement, or photo-key mutation.

`GET /api/fursuits/stats/` returns one row for each suit of the caller, in
ascending suit ID. A row has the number of catches, the number of catch
sessions, and the start of the newest session, over all conventions. It names
no catch and no catcher. The request runs one stats statement for any number
of suits.

Reads require authentication and remain available for incomplete or
profile-disabled players. Writes require the existing, non-creating
participation-eligibility predicate: authenticated, onboarding completed, and
profile enabled. An operator-disabled fursuit remains editable by an otherwise
eligible owner so it can be remediated. The complete behavior contract,
including status and closed-schema rules, is in the
[V0 fursuit domain specification](../../docs/specs/2026-08-24-v0-fursuit-domain.md).

Fursuit photos use the established #112 media boundary: image validation,
server-generated opaque object keys, short-lived read URLs, and compensating
cleanup. URLs are generated afresh for every successful player representation
and are never persisted or logged. PostgreSQL-backed API and concurrency tests,
with deterministic media fakes where appropriate, are the acceptance boundary;
this issue introduces no live hosted or object-storage smoke workflow.

Django admin permits fursuit inspection and per-object `is_enabled` changes
only. It does not permit fursuit creation, deletion, bulk enablement changes,
owner changes, or manually supplied media references; it identifies owners by
their TailTag application ID, not Clerk identity.

Controlled V0 deliberately has no fursuit deletion, archival, ownership
transfer, aggregate storage quota, fursuit-specific throttling, or general
orphaned-object reconciliation. Storage exhaustion for authenticated users is
an accepted controlled-V0 risk that requires reassessment before a broader
untrusted rollout. The fursuit migration may be reversed only before durable
fursuit data exists. After use begins, preserve the table, rows, and migration
history; use compatible code or a forward schema repair rather than destructive
reversal.

## Complete Wave 2 participation validation

Issue #120 owns the composed Development proof (recorded on Railway, before the Render move) across authentication,
profiles, Conventions, enrollment, fursuit media, per-Convention activation,
catch sessions, and Convention-scoped catch credentials. The maintained
[Wave 2 participation validation procedure](../../docs/development/wave-2-participation-validation.md)
defines its two-user fixture policy, security boundary, exact validation
matrix, benign final state, and sanitized evidence format. It is a controlled
one-off integration exercise, not a permanent smoke target, and it never
records a catch.

## Complete Wave 3 catching and collection validation

Issue #179 owns the composed Development proof (recorded on Railway, before the Render move) from explicit catch
confirmation through durable Catch persistence, private player
collection/history, retry and PostgreSQL concurrency integrity, and restricted
operator correction. The maintained
[Wave 3 catching and collection validation procedure](../../docs/development/wave-3-catching-validation.md)
defines its two-user fixture policy, temporary-probe security boundary,
live-versus-automated evidence split, ordered Catch evidence/deletion lifecycle,
benign final state, and sanitized evidence format. It is a controlled one-off
integration exercise, not a permanent smoke target or alternate operator
surface.

## Canonical backend commands

Run these commands from the repository root. They are the supported interface
for normal setup, Django operations, and validation; they avoid contributors
having to remember `uv`, Django, or individual quality-tool invocations.

| Command | Purpose | Required state |
| --- | --- | --- |
| `task help` | List canonical backend commands. | None. |
| `task api-setup` | Synchronize locked API and Semgrep dependencies. | `uv` available; does not start services or change schema. |
| `task api-run` | Run Django on port 8000. | Dependencies, `services/api/.env`, and PostgreSQL available. |
| `task api-test` | Run PostgreSQL-backed backend tests. | Dependencies, `services/api/.env`, and PostgreSQL available. |
| `task api-semgrep-check` | Run deterministic TailTag Semgrep security analysis. | Run `task api-setup` first. |
| `task api-check` | Run complete local pre-PR backend validation. | Dependencies, `services/api/.env`, and PostgreSQL available. |
| `task api-migrate` | **Apply existing Django migrations.** | Dependencies, `services/api/.env`, and PostgreSQL available; mutates schema. |
| `task api-migrations` | **Create Django migrations from model changes.** | Dependencies and `services/api/.env`; mutates migration state but does not apply migrations. |
| `task api-migrations-check` | Check for migration drift. | Dependencies, `services/api/.env`, and PostgreSQL available; does not create migrations. |
| `task api-schema` | **Regenerate the committed OpenAPI snapshot** `services/api/openapi/schema.yaml`. | Dependencies available; needs no database. `task api-schema-check` (part of `task api-check`) fails when the snapshot is stale. |
| `task api-shell` | Open the Django shell. | Dependencies, `services/api/.env`, and PostgreSQL available. |
| `task api-smoke` | HTTP-check an already-running API. | API already running; never starts services or applies migrations. |
| `task api-auth-smoke` | Manually exercise Clerk Development authentication against `/api/me/`. | Interactive terminal, an already-running approved Development API, and explicitly supplied non-secret smoke-user configuration. Never CI or production. |

`task api-setup` synchronizes the two locked development projects:
`services/api/` and the separate non-package `.semgrep/` project. Once setup
has completed, `task api-semgrep-check` uses locked, no-sync environments to
run the fail-closed fixture-contract preflight, Semgrep's fixture tests, and
the local blocking scan. It explicitly clears any inherited Semgrep baseline;
the command is deterministic both normally and with the supported forced
offline boundary.

`task api-check` runs formatting, linting, strict typing, the Semgrep rule
tests and local blocking scan, PostgreSQL-backed tests, Django system checks,
migration-drift detection, OpenAPI validation, and Gunicorn
production-configuration loading. It neither synchronizes dependencies nor
creates or applies migrations. It remains the single local and CI validation
contract.

The Semgrep gate uses local rules owned and reviewed by TailTag, with no
Semgrep account, token, Registry rule, remote configuration or rule download,
or result upload. It uses no scan-time network. It does not provide dependency
or SCA scanning, secret scanning, SARIF output, AppSec Platform integration,
interfile analysis, or complete security coverage. See
[TailTag Semgrep rules](../../.semgrep/README.md) for rule-authoring, fixture,
scope, and limitation guidance.

## Authenticated Development API smoke

`task api-auth-smoke` is the only supported live Clerk Development workflow.
It is a manual, interactive Development-only operation: it is not a dependency
of `task api-check`, `task api-smoke`, ordinary tests, or CI, and it must never
be run against or configured for production.

### One-time Development setup

In the Clerk Development instance, a maintainer manually creates and retains
exactly one dedicated smoke user. Copy that user's opaque Clerk ID, not an
email, name, username, or other mutable profile attribute. The selected API
will resolve the corresponding TailTag `accounts.User`; both the dedicated
Clerk user and that TailTag user are intentional persistent state and must not
be deleted or recreated by the command.

Set `CLERK_SMOKE_USER_ID` only as a non-secret shell environment value. For a
non-default remote destination, set `TAILTAG_DEVELOPMENT_API_BASE_URL` to the
exact HTTPS API root. The tool does not automatically load `.env`; export or
prefix these non-secret values instead. Do not define any Clerk secret in `.env`
or another configuration source for this helper.

The prompted credential is accepted only after authoritative instance metadata
reports the authoritative environment type as Development. Before creating a
ticket, the fixed Backend API client obtains Domains metadata through that same
transport and accepts exactly one non-satellite primary domain with a canonical
Development Frontend API root. A ticket URL is nullable and ignored; it is not
an authority source. No provider URL, proxy, redirect target, or alternate
server can be configured by a contributor.

The helper uses the fixed synthetic origin `http://localhost:3000` for every
Clerk token exchange, including against Render. Add that exact origin to
`CLERK_AUTHORIZED_PARTIES` in **both** local and Render development API
settings. This is backend tooling, so no frontend needs to listen on port 3000.
Do not add the synthetic origin to production settings.

### Verified Development runtime

This section is a historical record from Railway, before the Render move. It is not a current procedure. The Render values are in the [delivery operations guide](../../docs/development/backend-delivery-operations.md#runtime-variables).

Issue [#100](https://github.com/TailTag-Game/tailtag/issues/100) validated the
complete Clerk-to-TailTag identity path against Railway Development at revision
`8f11558a41d57cf375316a8f5095a535474f3624`. The `api` service's Development
runtime contains exactly these TailTag-owned Clerk settings:

- `CLERK_AUTHENTICATION_ENABLED=true`;
- `CLERK_JWT_KEY`, containing the Clerk Development instance's RSA JWKS Public
  Key without any Clerk secret key; and
- `CLERK_AUTHORIZED_PARTIES=http://localhost:3000`.

Apply that configuration as one complete fail-closed contract. Do not add an
extra authorized party merely because the smoke destination is remote: the
fixed origin identifies the credential-creation context, while
`API_BASE_URL` identifies the independently validated API destination.

`CLERK_SMOKE_USER_ID` and `TAILTAG_DEVELOPMENT_API_BASE_URL` remain local
operator/tooling inputs and do not belong in the API runtime. The
interactive `sk_test_` credential also remains local process-only input and
must never be configured on Render. The verified configuration and its
operational limitations are maintained in this README and the
[backend delivery operations guide](../../docs/development/backend-delivery-operations.md).

### Invocation

With a local API already running at its fixed local target:

```bash
CLERK_SMOKE_USER_ID=<opaque-development-user-id> task api-auth-smoke
```

For Render development, both URL variables must name the same exact API root:

```bash
API_BASE_URL=https://<exact-development-api-host> \
TAILTAG_DEVELOPMENT_API_BASE_URL=https://<exact-development-api-host> \
CLERK_SMOKE_USER_ID=<opaque-development-user-id> \
task api-auth-smoke
```

After its credential-free baseline smoke succeeds, the command requires a TTY
and prompts invisibly for the Clerk Development secret for that invocation.
It never stores, prints, accepts as configuration, or passes the secret between
processes. It sends the resulting short-lived credential only to the selected,
validated API's exact `GET /api/me/` endpoint.

Each invocation creates ephemeral sign-in-ticket, session, and bearer-token
state. It cleans up supported created authentication resources on both success
and failure; any cleanup failure makes the command unsuccessful. Output and
failures are sanitized stage-level diagnostics, never secrets, tokens, user
identifiers, sessions, or raw provider responses. The API verifier itself still
requires no Clerk secret: the prompted credential belongs exclusively to this
separate developer-tooling process.

The bounded failure categories are:

- `target configuration invalid`
- `baseline smoke unsuccessful`
- `interactive terminal unavailable`
- `credential form invalid`
- `Clerk instance not validated as Development`
- `configured smoke user unavailable`
- `provider development-browser flow unsuccessful`
- `provider development-browser request invalid`
- `provider development-browser request unauthenticated`
- `provider development-browser request forbidden`
- `provider development-browser browser challenge required`
- `provider development-browser origin rejected`
- `provider development-browser hostname rejected`
- `provider development-browser request rejected`
- `provider development-browser transport unavailable`
- `provider development-browser response invalid`
- `provider client initialization unsuccessful`
- `provider ticket flow unsuccessful`
- `provider sign-in-ticket credential unavailable`
- `provider Frontend API authority unavailable`
- `provider session-token flow unsuccessful`
- `provider session-token request invalid`
- `provider session-token request unauthenticated`
- `provider session-token request forbidden`
- `provider session-token request not found`
- `provider session-token request rejected`
- `provider session-token transport unavailable`
- `provider session-token response invalid`
- `token claims or lifetime invalid`
- `TailTag verifier rejected the token`
- `authenticated API response invalid`
- `cleanup incomplete`

The refined session-token entries are fixed, non-sensitive classifications only.
Diagnostics never emit raw provider status, body, headers, or identifiers.

## Render development migrations

The shared Render `development` API service applies Django migrations through
its pre-deploy command, which `render.yaml` declares:

```text
python -m config.replacement_migrate
```

The command runs the guarded migration. It prints one word: `PASS`,
`FAIL_GUARD`, or `FAIL_MIGRATION`. Render builds the new API image, runs the
command before the new version takes traffic, and keeps the previous version
serving if the command fails. Render checks `/health/ready` after the new
version starts.

```text
build new image
-> run the guarded migration in Render pre-deploy
-> start new Gunicorn process
-> Render readiness check
-> task api-smoke in the Render Development deploy workflow
```

The pre-deploy command runs for each API deployment attempt. A redeploy
is a new attempt and can run it again; Django's migration table normally makes
already-applied migrations a no-op. This is deliberately not a global
exactly-once guarantee and does not require distributed locking for V0.

Migrations must remain absent from Docker CMD/entrypoint, Gunicorn and Django
startup, health/readiness endpoints, and normal local commands such as `task
api-run`. Local contributors continue to run `task api-migrate` explicitly.
The Render pre-deploy command uses the same database
configuration as the API; do not add a second database URL, expose a public
PostgreSQL endpoint, or put database credentials in source or logs.

### Render migration failures and recovery

A failed pre-deploy command fails the deploy before the new version takes
traffic. Inspect the deploy's state and log in the Render dashboard, as the
[delivery operations guide](../../docs/development/backend-delivery-operations.md#find-state-and-logs)
describes.

Do not blindly redeploy a failed migration. Inspect the migration or
configuration error, correct it in a reviewed change, run the normal CI checks,
then inspect and reconcile the database state before retrying deployment.
Django records a migration only after it completes, so a failed, unrecorded
migration is rerun from its first operation rather than resumed at the failed
operation. This is especially important after non-transactional operations,
which can leave state that requires direct inspection of the specific migration
and database; no automatic repair is provided.

Rolling back or redeploying an older application revision does **not** roll back
the PostgreSQL schema. Only redeploy an older revision when it remains compatible
with the current schema. Do not automatically run reverse Django migrations:
they can be destructive, irreversible, or data-losing. A schema reversal is a
reviewed operator action for the specific migration.

Prefer forward-compatible migrations during deployment transitions where
practical: add tables or columns before code requires them, use nullable columns
or safe defaults when appropriate, and defer destructive cleanup until older
revisions no longer use the old schema. This is guidance, not a claim that every
schema change is backward compatible or a mandate for a separate migration
framework.

The `Render Development deploy` workflow runs the same `task api-smoke`
contract after each deploy. It does not migrate or start the API. Render owns
those separate responsibilities.

Use the commands for distinct purposes:

- `task doctor` diagnoses environment readiness; it does not repair or mutate
  the environment. On macOS and Linux, `./scripts/doctor.sh` runs the same
  checks.
- `task api-test` is the normal feedback loop while developing.
- `task api-smoke` verifies an already-running API over HTTP.
- `task api-check` is the pre-pull-request validation suite.

## Recommended devcontainer workflow

The repository devcontainer is the primary supported backend workflow. Install
Git, Docker Desktop (or another Docker Engine with the Compose plugin), and use
a devcontainer-capable editor. Host Python, `uv`, and PostgreSQL are not
required.

After creating `services/api/.env`, open the repository root in the editor and
choose **Reopen in Container**. The devcontainer uses `services/api/compose.yaml`
with the `api` service as the repository-root workspace, forwards port 8000, and
starts the PostgreSQL service with its health check.

Its post-create hook synchronizes locked dependencies. It does not apply
migrations or make schema changes. Inside the devcontainer, run:

```bash
task doctor
task api-migrate
task api-run
```

Leave `task api-run` running. In another terminal, run:

```bash
task api-smoke
```

Use `task api-test` while developing and `task api-check` before a pull request.
Migrations remain explicit after a new, reopened, or rebuilt devcontainer.

## Supported native workflow

The secondary supported path is intentionally narrow:

- Python 3.13 and `uv` installed on the host
- Docker Engine with the Compose plugin available on the host
- PostgreSQL 17 supplied by this repository's Compose `db` service
- Django run natively on the host with `services/api/.env`

From the repository root, start only the database infrastructure, then use the
same canonical commands:

```bash
docker compose -f services/api/compose.yaml up -d db
task api-setup
task api-migrate
task api-run
```

In a second terminal, use `task api-smoke`. The host connects to the
Compose-published database at `127.0.0.1:5432`, as configured by `.env`.

This support boundary excludes host-installed PostgreSQL, SQLite, Python versions
other than 3.13, arbitrary environment managers, and OS-specific setup variants.
Other arrangements may work, but they are not documented or supported contracts.

## PostgreSQL lifecycle

Compose stores local PostgreSQL data in the named `postgres_data` volume. Normal
service stop/start, image rebuilds, and devcontainer reopen/rebuild operations
preserve that volume and its data.

For infrastructure lifecycle operations, run Compose from the repository root:

```bash
docker compose -f services/api/compose.yaml ps
docker compose -f services/api/compose.yaml logs db
docker compose -f services/api/compose.yaml down
```

`down` stops services while preserving the volume. To intentionally erase local
database state, use the following **destructive** command:

```bash
docker compose -f services/api/compose.yaml down --volumes
```

This deletes local PostgreSQL data. Start the database again and run `task
api-migrate` explicitly; no workflow automatically recreates schema state.

## HTTP surfaces

With `task api-run` running, local development surfaces are:

| URL | Purpose |
| --- | --- |
| `http://127.0.0.1:8000/health/live` | Process/application liveness; does not query PostgreSQL. |
| `http://127.0.0.1:8000/health/ready` | Required local configuration and lightweight PostgreSQL readiness check. |
| `http://127.0.0.1:8000/health/identity` | Safe #201 runtime identity: source SHA, deployment ID, and environment. |
| `http://127.0.0.1:8000/api/me/` | Authenticated TailTag identity proof; not a profile endpoint. |
| `http://127.0.0.1:8000/api/feature-flags/` | Public feature flags. Needs no sign-in (#548). |
| `http://127.0.0.1:8000/api/account/apple-revocation/` | `POST` revokes the player's Sign in with Apple grant before the deletion (#561). |
| `http://127.0.0.1:8000/api/account/` | `DELETE` deletes the signed-in player's account, data, and Clerk user (#555). |
| `http://127.0.0.1:8000/account-deletion/` | Public page that explains account deletion (#555). |
| `http://127.0.0.1:8000/api/schema/` | Generated OpenAPI schema. |
| `http://127.0.0.1:8000/api/docs/` | Interactive OpenAPI documentation. |
| `http://127.0.0.1:8000/admin/` | Django development/operational administration. |

`task api-smoke` is the normal HTTP verification path. It requires an already
running service and checks liveness, readiness, schema, and interactive docs for
HTTP 200. It defaults to `http://127.0.0.1:8000`; target another running
environment only when appropriate:

```bash
API_BASE_URL=https://example.internal task api-smoke
```

If `/health/ready` returns `503`, required configuration or PostgreSQL is not
ready. The response is sanitized; use operator diagnostics to investigate.
Readiness validates Clerk and media configuration locally without probing vendors.
Liveness remains independent of configuration and database health.

The [Staging preflight](../../docs/development/staging.md) requires the exact
canonical Staging origin, valid public runtime identity, and successful readiness.
It needs no hosting-provider credentials or deployment timestamp; exact-deployment operator
correlation remains optional #201 evidence.

### Post-deploy development verification

The `Render Development deploy` workflow runs `task api-smoke` after each
deploy, once `/health/identity` shows the deployed commit. A maintainer can also
run the workflow by hand with an empty SHA to check the current deploy without
deploying. Both paths use the non-secret repository Actions variable
`TAILTAG_DEVELOPMENT_API_BASE_URL` and run the canonical
`API_BASE_URL=... task api-smoke` command.

The workflow fails its GitHub Actions job if any smoke endpoint fails. It does
not provision a database, migrate, roll back, or stop the service. A stable-URL
smoke result proves the HTTP contract after the deploy, not that each response
is provably served by that deployment's SHA. The identity check covers the SHA.

### Protected main-to-development delivery

Normal contributor delivery is a composed GitHub and Render control path:

1. A contributor opens a pull request. The active `Protect main` ruleset
   requires one approval, resolved review conversations, squash merge, and the
   stable `API foundation checks` status check.
2. The API workflow runs that one named job on every pull request. Relevant
   changes run `task api-check`; irrelevant changes take the explicit
   successful skip path.
3. A normal merge creates a `main` commit. The same workflow force-runs the
   canonical `task api-check` contract for that push.
4. For a merge that changes `services/api/**`, the `Render Development deploy`
   workflow waits until every workflow on the commit passes, except the iOS
   build. It does not deploy after a failed workflow or when a newer backend
   commit exists. Otherwise it calls the Render deploy hook. Render auto-deploy
   is off.
5. Render runs the guarded pre-deploy migration, checks `/health/ready`, and
   then takes traffic. The workflow waits until `/health/identity` shows the
   commit, then runs `task api-smoke` against the public API.

The workflow runs only for pushes that change `services/api/**`. Its deployment
relevance is intentionally narrower than backend CI relevance: a change only to
the root `Taskfile.yml`, `scripts/api_smoke.py`, `.github/workflows/api.yml`,
documentation, or frontend code does not rebuild the running API unless an
approved runtime build change makes that path relevant.

The repository owner retains a pull-request-only bypass for exceptional,
auditable administrative or recovery use. It is not a normal development or
delivery shortcut and must not be used to validate this path. The guarantee is
for normal contributors, not an assertion that a privileged administrator can
never intentionally override repository protections.

Use the first failing boundary to diagnose delivery:

| Symptom | First place to inspect |
| --- | --- |
| PR cannot merge because backend CI failed | The GitHub `API foundation checks` job. |
| PR cannot merge because review is incomplete | GitHub ruleset and PR merge requirements. |
| The deploy waits or does not start | GitHub Actions for the pushed `main` SHA, then the `Render Development deploy` run. |
| Deploy fails before app startup | The failed deploy's pre-deploy log in Render. |
| Deploy build or readiness fails | The failed deploy's state and log in Render. |
| Render succeeds but API verification fails | The smoke step of the `Render Development deploy` run. |

No automatic rollback occurs. A failed migration, deployment, readiness check,
or smoke run must be diagnosed through its owning surface before any deliberate
recovery action.

For revision evidence, match the merged `main` SHA to the push workflow SHA, the
`Render Development deploy` run, and the commit that `/health/identity` shows.
A stable development-domain smoke result proves the HTTP contract after that
deploy, not a cryptographic response-to-SHA binding. Record a later superseding
deployment as a race limitation rather than adding an application version
endpoint.

## Django admin

`/admin/` exists for Django framework, development, and operational
administration. It provides read-oriented inspection of TailTag application-user
IDs and their Clerk identity links without rendering password material. User
creation and deletion are not available through the admin; just-in-time
application-user provisioning and account deletion remain outside #95.

A Django superuser is an `accounts.User` with Django's staff and superuser flags
and a local admin password. Those flags are Django administration infrastructure,
not TailTag product roles, and the local password does not implement Clerk player
authentication. The implemented fursuit admin is intentionally restricted to
inspection and per-object `is_enabled` changes; it does not imply broader
profile or fursuit administration. Convention and catch domain workflows remain
outside this administrative surface.

Create a development-only Django superuser after PostgreSQL is available. There
is no canonical task for this one Django operation, so use this narrow
low-level command from the repository root:

```bash
uv --directory services/api run python manage.py createsuperuser
```

Supply a unique Clerk user ID for the administrative user when prompted, then
sign in at `http://127.0.0.1:8000/admin/` with that ID and the local admin
password.

Feature flags start off in a local database. If you want passkey options in a
local app build, open "Feature flags", select "Turn on" next to
`passkeys_enabled`, and confirm the change.

### Render Development operator

The local procedure above is not the Render procedure. To establish or recover
the dedicated operator in Render Development, open the Shell tab of
`tailtag-api-dev` in the Render dashboard and run:

```text
python manage.py bootstrap_development_operator --settings=config.settings.production
```

The command creates the dedicated operator when its identifier is unused. On a
rerun, it safely reconciles an account that is already both staff and superuser
by rotating its local password without creating another account. It refuses an
ordinary, staff-only, or superuser-only player account and leaves that account
unchanged; investigate and use a separate dedicated identifier rather than
trying to elevate a player.

Enter the operator identifier and password only through the command's hidden
interactive prompts. At its visible confirmation prompt, type the exact
non-secret phrase `bootstrap Render Development operator`. Never put either
credential in command arguments, environment variables, shell history, logs,
issues, pull requests, or committed evidence. No Clerk secret is required. Do
not add a task or script, set a
`DJANGO_SUPERUSER_PASSWORD`, configure credential variables, or run the
command automatically during build, pre-deploy, startup, health checks, or
Gunicorn.

If the command rejects the target, exit and make sure that the Shell belongs
to `tailtag-api-dev`. If it rejects the terminal or confirmation, use the
dashboard Shell tab and re-run the command manually. For empty, mismatched,
or invalid passwords, correct the hidden input and run it again. For a database
failure or any unexpected refusal, make no account changes by hand; retain only
sanitized failure details and follow the operations runbook.

## Direct Compose usage

Running the API service itself through plain Compose is lower-level reference
material for infrastructure debugging; it is not a third onboarding workflow.
To build and run the API and database services from the repository root:

```bash
docker compose -f services/api/compose.yaml up --build
```

Compose waits for database health before starting its dependent API service, but
migrations never run automatically. After the services are available, apply them
explicitly with this low-level command:

```bash
docker compose -f services/api/compose.yaml exec api python manage.py migrate
```

Use `docker compose -f services/api/compose.yaml down` to stop these services
while retaining database data. See [PostgreSQL lifecycle](#postgresql-lifecycle)
before resetting a volume.

## Troubleshooting

Use this compact pattern: identify the symptom, run a safe diagnostic, then
apply the recovery for the supported workflow.

| Symptom | Likely cause and diagnostic | Safe recovery |
| --- | --- | --- |
| `task doctor` reports Docker or Compose `FAIL` | Docker CLI is missing, daemon is stopped, or the Compose plugin is unavailable. Re-run `task doctor` after checking Docker Desktop/Engine. | Install or start a compatible Docker Engine with Compose, then re-run doctor. A missing Dev Container CLI is only a `WARN` when a compatible editor is used. |
| Devcontainer cannot open or build | Docker/Compose is unhealthy, or `services/api/.env` is missing. Check host `task doctor` and the editor's devcontainer build output. | Restore Docker/Compose, create `.env` from the template, then rebuild or reopen the container. |
| Devcontainer post-create dependency sync fails | Locked dependencies could not synchronize. Inside the container, run `task doctor` to distinguish dependency and database readiness. | Resolve the reported environment problem, then run `task api-setup`; reopen or rebuild only if the editor environment itself is stale. |
| Django reports missing configuration or an invalid `DATABASE_URL` | `services/api/.env` is missing, incomplete, or malformed. | Recopy the template if appropriate and edit only local values. Do not paste `.env` contents into logs or commit the file. |
| Database is unreachable or unhealthy | The `db` service is not running or has failed its health check. Run `docker compose -f services/api/compose.yaml ps` and `docker compose -f services/api/compose.yaml logs db`. | Start it with `docker compose -f services/api/compose.yaml up -d db`, then retry the canonical command. |
| Port 5432 is already in use | Another host process is using the published PostgreSQL port. Check the host process or Compose output. | Stop or reconfigure the conflicting local process; do not substitute a host-installed PostgreSQL workflow. |
| Port 8000 is already in use | Another Django/API process is still listening. | Stop that process, then rerun `task api-run`; `task api-smoke` must target the API instance you intend to verify. |
| Migration errors or drift | Existing migrations have not been applied, or model changes need review. | Use `task api-migrate` for existing migrations. Use `task api-migrations-check` to inspect drift; create migrations only with `task api-migrations` when approved work changes models. |
| `/health/ready` is unavailable or `task api-smoke` fails | The service is not running, PostgreSQL is not ready, or the target URL/status is wrong. Run `task api-smoke` against the running service and inspect `db` status/logs. | Start or repair the intended service/database, then rerun smoke. Use `API_BASE_URL` only for another already-running target. |
| Local database state must be discarded | The named volume intentionally persists through normal stops and rebuilds. | Use the destructive `down --volumes` command in [PostgreSQL lifecycle](#postgresql-lifecycle), then explicitly run `task api-migrate`. |

`FAIL` from `task doctor` means a required condition for the environment it is
checking is absent. `WARN` is advisory and does not cause the command to fail.

## Validation boundary

These instructions document the implemented Phase 0 workflow. Independent
clean-environment onboarding validation is tracked separately and may result in
documentation corrections. Do not treat that validation as already complete.
