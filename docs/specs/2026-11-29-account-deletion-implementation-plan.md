# Account deletion implementation plan (#555)

## Status

Draft, 11-29-2026. This plan covers [#555](https://github.com/TailTag-Game/tailtag/issues/555). The refinement in `.refinement/555.md` is the source of truth for the criteria. The owner approved every gap decision (G1 to G20) on 11-29-2026, and the refinement comment on the issue records them.

The work lands as one pull request. It merges after the V0 dry run window ends on 12-07-2026, because a backend merge to `main` deploys to Development and the dry-run rule blocks that during play.

## Goal

A player deletes their TailTag account from the app, or asks for deletion from a public web page. The server removes the player's TailTag rows, their stored images, and their Clerk user. Other players keep valid records.

## Terms

- The purge is the deletion service run: TailTag rows, R2 objects, then the Clerk user, inside one database transaction.
- A tombstone is a row that holds the SHA-256 digest of a deleted Clerk user ID.
- A blocked account is a staff user, an operator audit actor, or a user that a `StagingResetIdentity` row names.
- The deletion window is the time from the first row lock to the commit.

## Workflow

- Scope: STANDARD EXPANDED. The review units are the backend, the web page, the mobile app, and the docs.
- Assurance: SECURITY (a new Clerk secret with full instance admin power), DATA INTEGRITY (a multi-table purge across three systems), and MIGRATION (one additive table).
- Review: one fresh `reviewer` on the whole diff before the pull request opens. It returns SPEC, QUALITY, TEST, SCOPE, SECURITY, and DATA INTEGRITY verdicts. If it leaves a trust question open about the Clerk secret, the parent asks `security-reviewer` for that one question.
- Reversibility: every change is a two-way door. The new table is additive. Turning off the endpoint needs only a revert. A deleted account cannot come back, and that is the approved product behavior (G10).

## Constraints found in the code

| Constraint | Evidence | Plan response |
| --- | --- | --- |
| Sign-in creates a `User` for any verified Clerk subject. | `accounts/resolution.py:30` | The tombstone check runs before the create (AC16). |
| Postgres checks foreign keys at commit, not at each statement. | `sqlmigrate` shows `DEFERRABLE INITIALLY DEFERRED` on every foreign key. | The service locks rows and forces the constraint check before the first R2 delete. |
| Gunicorn runs 3 sync workers with the default 30 s timeout. | `gunicorn.conf.py` | The service has a 20 s deadline before the Clerk call. |
| One R2 delete can take up to 14 s (2 attempts, 2 s connect, 5 s read). | `media/storage.py:26` | The deadline covers it. A retry is fast, because a delete of a missing object succeeds. |
| `related_objects` hides `related_name="+"` foreign keys. | `rehearsal/models.py:28` | The inventory below comes from `get_fields(include_hidden=True)`. |
| The app has no `url_launcher` dependency. | `apps/mobile/pubspec.yaml` | The Apple support link shows as selectable text (AC33). No new dependency. |

### Foreign key inventory

| Points at | From | `on_delete` | Purge action |
| --- | --- | --- | --- |
| `User` | `PlayerProfile.user`, `ConventionEnrollment.user`, `admin.LogEntry.user` | CASCADE | Deleted with the user |
| `User` | `Catch.catcher_user`, `CatchRequest.player`, `CatchBlock.player`, `Fursuit.owner` | PROTECT | Deleted first |
| `User` | `OperatorAuditEvent.actor`, `StagingResetIdentity.owner`, `StagingResetIdentity.catcher` | PROTECT | Blocks the deletion (AC18) |
| `Fursuit` | `Catch`, `CatchRequest`, `CatchBlock`, `FursuitActivation`, `FursuitTag` | PROTECT | Deleted first |
| `Fursuit` | `StagingResetIdentity.first_fursuit`, `.second_fursuit` | PROTECT | Not reached, because the owner is blocked |
| `FursuitActivation` | `Catch`, `CatchRequest`, `FursuitCatchSession`, `FursuitCatchCredential` | PROTECT | Deleted first |

## Owner steps

Before the mobile unit:

1. Run the sign-out probe. Done on 11-29-2026 on simulators (see Mobile app).

Before the pull request merges:

2. Choose the contact address for web requests. The page names it. `tailtag.app` accepts no mail today, so an address on that domain needs new DNS records first. The pull request does not merge without it.
3. Make sure that "delete self" is off on the Clerk Development and Staging instances (AC38).
4. Add `CLERK_SECRET_KEY` to the Render Development service as a secret (AC39). Use the Development instance key.

After the merge:

5. Run the live proof (AC46). Record it in an issue comment, not a pull request.

## Design

### Tombstone and sign-in (AC15, AC16, AC40a)

- A new model `accounts.DeletedClerkIdentity` holds `subject_digest` (64-character lowercase hex, unique) and `deleted_at`. One additive migration adds it.
- `accounts/deleted_identities.py` holds `subject_digest(clerk_user_id) -> str`. It uses plain SHA-256 with no salt. Clerk IDs are random, and the digest only has to stop a match.
- `resolve_application_user` checks the tombstone only when no `User` row exists, before the create. A match raises a new `ApplicationUserDeleted`.
- `TailTagAuthentication` catches it. It records `tailtag.authentication.verification` as `rejected` with the new reason `account_deleted`, and it raises `AuthenticationFailed` with the body code `account_deleted`. No other 401 carries that code (review finding F1). The three shared 401 response schemas gain an optional `code` property, because authentication runs before every view.
- The M7 alert query in `docs/specs/2026-09-30-field-beta-operations-dashboard.md` does not add `account_deleted`.

### Clerk client (AC1)

- `config/settings/clerk.py` loads `CLERK_SECRET_KEY` into `settings.CLERK_SECRET_KEY`.
  - Authentication off: the key must be absent, the same as the other Clerk values.
  - Authentication on: the key is optional. A present key must start with `sk_`. A missing key leaves the setting `None`.
- `accounts/clerk_users.py` defines a `ClerkUserDeleter` protocol with one method, `delete(clerk_user_id) -> None`. The real class wraps `clerk_backend_api.Clerk(bearer_auth=...)` and calls `users.delete(user_id=..., retries=None)` through an httpx client with per-phase limits (connect 2 s, read 4 s, write 1 s, pool 1 s). The phases add up to 8 s. That is not a hard wall-clock limit, because each socket read has its own limit and DNS time is not covered. The SDK `timeout_ms` is not used, because it sets each phase, not the total.
  - A `ClerkErrors` or `SDKError` with HTTP 404 counts as deleted.
  - Every other error raises `ClerkUserDeletionFailed`. The message holds no key and no Clerk ID.
- `get_clerk_user_deleter()` returns the real class, or raises `AccountDeletionNotConfigured` when the key is `None`.
- No other module reads the key.
- `render.yaml` lists `CLERK_SECRET_KEY` with `sync: false` on both web services. The cron jobs run with authentication off, so the loader refuses the key there. `services/api/.env.example` documents it.

### Deletion service (AC2 to AC14, AC5a, AC18 to AC20, AC40)

`accounts/deletion.py` exposes `delete_account(clerk_user_id, *, storage=None, deleter=None) -> AccountDeletionResult`. The result is `DELETED` or `ALREADY_DELETED`. It raises `AccountDeletionBlocked` or `AccountDeletionUnavailable`.

Order inside `transaction.atomic()`:

1. Lock the user row with `select_for_update()`. If no row exists and a tombstone exists, return `ALREADY_DELETED`. If neither exists, raise `AccountNotFound` (the command reports it, see Plan decisions).
2. If the user is blocked, raise `AccountDeletionBlocked`. Nothing changes.
3. Lock the player's suits and their activations with plain `select_for_update()`. Plain locks stop a new catch session, credential, or request from being added under a suit during the window.
4. Collect the image keys: the profile `avatar_key` and every suit `photo_key`.
5. Delete in this order: catches, catch requests, and catch blocks (the player's own and those on the player's suits), then catch credentials, catch sessions, activations, tags, suits, and the `User` row. CASCADE removes the profile, enrollments, and admin log rows.
6. Write the tombstone.
7. Call `connection.check_constraints()`. A late insert fails here, before any external call.
8. Delete each R2 object through the storage `delete`. S3 and R2 return success for a missing key.
9. If more than 20 s have passed since step 1, raise `AccountDeletionUnavailable`. The 20 s is the 30 s worker timeout minus the 8 s Clerk maximum and a 2 s margin. A worker killed during the R2 step only rolls back. Only a kill after the Clerk call is harmful, so the check sits right before it.
10. Call the Clerk deleter.
11. Commit.

Failure mapping is closed. Any exception in steps 3 to 11 rolls back and becomes `AccountDeletionUnavailable` with a bounded reason. That covers storage errors, Clerk errors, the deadline, `ProtectedError`, `IntegrityError`, deadlock (SQLSTATE 40P01), and connection errors. `AccountDeletionBlocked` never rolls back data, because nothing changed.

AC5a recovery: if the commit fails after the Clerk call succeeds, the `User` row and the data come back and the Clerk user is gone. Running the command again purges the rows, finds the R2 objects already gone, and gets a Clerk 404. It then commits.

Telemetry: the new signal `tailtag.accounts.deletion` records one of these:

| Outcome | Reasons |
| --- | --- |
| `succeeded` | none |
| `rejected` | `blocked` |
| `failed` | `deletion_not_configured`, `storage_unavailable`, `clerk_unavailable`, `deadline_exceeded`, `database_unavailable`, `other` |

No signal carries an identifier.

### API (AC21 to AC24)

- `AccountDeletionView` in `accounts/views.py`, routed at `api/account/` in `config/urls.py`. It takes `DELETE` only, with `IsAuthenticated`.
- 204 with no body on `DELETED`.
- 409 `{"code": "account_deletion_blocked", "detail": ...}` on `AccountDeletionBlocked`.
- 503 `{"code": "account_deletion_unavailable", "detail": ...}` on `AccountDeletionUnavailable` or `AccountDeletionNotConfigured`.
- 401 comes from authentication, including a tombstoned subject.
- `ALREADY_DELETED` cannot reach the view, because authentication rejects a tombstoned subject first.
- `extend_schema` lists all four responses. `task api-schema` refreshes the snapshot.

### Operator command (AC25, AC26)

`accounts/management/commands/delete_player_account.py` takes `--clerk-user-id`. It prints one line and sets the exit code:

| Result | Output | Exit |
| --- | --- | --- |
| Deleted | `deleted` | 0 |
| Already deleted | `already deleted` | 0 |
| No TailTag account | `not found` | 1 |
| Blocked | `blocked` | 2 |
| Unavailable | `unavailable: <reason>` | 3 |

The command never prints the Clerk ID, a handle, or a name.

### Web page (AC35 to AC37)

- `AccountDeletionPageView` (a `TemplateView` with `AllowAny`) at `account-deletion/` in `config/urls.py`. The template is `accounts/templates/accounts/account_deletion.html`.
- The page is static HTML with no script and no form. It names TailTag.
- It covers how to delete in the app, how to ask by email, the 30-day promise, what TailTag deletes and keeps, and the Apple manual revocation link.
- The contact address is a literal in the template. Owner step 2 supplies it.

### Mobile app (AC27 to AC34, AC31a)

- `task mobile-api-generate` regenerates `packages/tailtag_api` from the snapshot.
- `lib/core/session/account_deletion_repository.dart` calls the generated delete operation (drf-spectacular names it `account_destroy`). It maps responses to `AccountDeletionOutcome`:
  - 204 → `deleted`
  - 401 with code `account_deleted` → `deleted`, under G20 as amended after F1
  - any other 401 → the existing `ApiFailure`, so the screen shows the retry message
  - 409 with code `account_deletion_blocked` → `blocked`
  - Every other failure throws the existing `ApiFailure`.
  - The repository must catch the transport's 401 before the generic recheck path runs.
- `lib/features/account_deletion/` holds the screen, a controller, and the strings. The screen lists what TailTag deletes, shows the Apple note with the support URL as selectable text, and has a destructive button. The button opens a confirmation dialog.
- `EntryStage` gains `EntryAccountDeletion`, with `AppPaths.accountDeletion`. `EntryController` gains `openAccountDeletion()`, `closeAccountDeletion()`, and `finishDeletedAccount()`.
- `finishDeletedAccount()` calls `signOut()` on the session and ignores any error. It then calls `recheckSession()`, ignoring errors, and sets `EntrySignedOut`.
- Sign-out probe, 11-29-2026, Development, debug builds, a throwaway email account stopped at onboarding, deleted in the Clerk dashboard:
  - iOS (iPhone 17 simulator, iOS 26.5): the app showed the welcome screen on its own within 2 minutes. It stayed signed out after a resume and a cold launch.
  - Android (Pixel 6 emulator, API 35): the app stayed on onboarding for 2 minutes in the foreground. The SDK ended the session when the app came back from the background, with no app code involved. A cold launch also showed the welcome screen.
  - Neither platform got stuck in a signed-in or sign-out-failed state. The probe did not call `signOut()` on a dead session, so `finishDeletedAccount()` keeps its error-tolerant steps, and AC46 proves them on devices.
- `AccountMenuButton` gains `onDeleteAccount`. It is wired wherever `onManagePasskeys` is wired: onboarding, convention home, identity failed, and account unavailable. It follows the same `canLeave` rule.
- Results on the screen: 503, connection, and timeout show the retry message and keep the player signed in. A blocked result shows the contact-the-owner message.

### Docs (AC41 to AC43)

- New `docs/operations/account-deletion.md` covers:
  - what TailTag deletes and keeps, with retention
  - the web request procedure
  - AC5a recovery
  - the Clerk "delete self" rule
  - the secret setup for each environment
- Add the new auth reason to `docs/specs/2026-09-30-domain-outcome-telemetry.md`. `docs/architecture/backend/telemetry-privacy.md` needs no edit, because its allowed values come from the `Signal`, `Outcome`, and `Reason` enumerations.
- Add the new signal and auth reason to `docs/operations/backend-domain-outcomes.md`.
- Point the contract row at `docs/specs/2026-11-09-reusable-tailtag-catch-request-contract.md:610` to the new doc. Add one line to `docs/specs/2026-08-19-v0-media-storage.md`.
- Add the endpoint, the page, the command, and `CLERK_SECRET_KEY` to `services/api/README.md`. Add `CLERK_SECRET_KEY` to the Development runtime variables in `docs/development/backend-delivery-operations.md`.
- Add the delete flow and the Clerk setting to `docs/development/mobile.md`.

## Tests

### Failure mode inventory

| Failure mode | Consequence | Existing protection | Layer |
| --- | --- | --- | --- |
| A purge misses a table, or a PROTECT foreign key blocks the delete | Error, or personal data left behind | None | API service test on real Postgres |
| A rollback leaves partial rows | Half-deleted account | None | Service test with a failing fake deleter or storage |
| An old token re-creates the user | A new empty account after deletion | None | Authentication test |
| A blocked account deletes | Broken audit trail or Staging reset | None | Service test (parameterized) |
| Another player's data is deleted by mistake | Data loss | None | Service test with a second player |
| The endpoint deletes someone other than the caller | Account takeover by deletion | Auth tests for other views | Endpoint test |
| The secret reaches a log or a response | Clerk instance compromise | Telemetry privacy Semgrep rules | Settings and service test with log capture |
| The app shows an error after a deletion that worked | Confused player | None | Widget test |
| The app signs out on 503 | Player loses their session for nothing | None | Widget test |

### Test value map

| Test | Source | Catches |
| --- | --- | --- |
| `test_account_deletion_service.py::test_purge_removes_every_owned_row` | AC6 to AC14 | A missed table or a FK order bug. It seeds the player with a profile, avatar, two suits with tags, activations, sessions, credentials, catches both ways, requests both ways, and blocks. It also seeds a second player whose unrelated rows must survive. |
| `::test_rollback_on_external_failure` (parameterized: storage error, Clerk error, deadline) | AC4 | A partial delete on failure |
| `::test_retry_after_partial_attempt` | AC5, AC5a | A non-idempotent step |
| `::test_blocked_accounts` (parameterized: staff, audit actor, rehearsal owner, rehearsal catcher) | AC18 | A blocked account that deletes |
| `::test_disabled_and_unonboarded_players_delete` | AC19, AC20 | An over-broad block |
| `test_account_deletion_api.py::test_status_codes` (parameterized: 204, 409, 503 missing key, 503 failure) | AC21 to AC23 | A wrong contract |
| `test_account_deletion_api.py::test_tombstoned_token_gets_401_without_new_user` | AC16, AC17, AC40a | Re-creation by an old token |
| `test_clerk_user_deleter.py` | AC1 | 404 handling, error narrowing, and no secret in messages |
| `test_local_settings.py` and `test_production_settings.py` (extend) | AC1 | Loader rules for the key |
| `test_delete_player_account_command.py` | AC25, AC26 | Exit codes, and no personal data in output |
| `test_account_deletion_page.py` | AC35 | The page is public and has no script or form |
| `account_deletion_flow_test.dart` | AC27 to AC32, AC31a, AC45 | The sheet item, the dialog, and the 204, 401, 409, 503, and connection results |

For the tag preview (AC12), the purge test previews the old tag as the second player after the deletion. It asserts the neutral 404 `catch_target_unavailable` result and no player data. No separate test is needed.

### Test surface contract

- Allowed fakes: `ClerkUserDeleter` (the external network boundary) and `RecordingStorage` from `tests/profile_test_support.py`. Everything else runs for real on local Postgres.
- Injection seams: the `storage` and `deleter` arguments of `delete_account`, and `get_clerk_user_deleter` for view and command tests through `monkeypatch`.
- The deadline test injects a clock through a `monotonic` argument with a default of `time.monotonic`.
- No test-only API reaches production code.
- Mobile tests use the existing `api_test_support.dart` and `auth_test_support.dart` fakes.

## Delivery order

One branch, `feat/555-account-deletion`, with one commit per unit:

1. Tombstone model, migration, and the sign-in check.
2. Clerk settings and the Clerk client.
3. Deletion service, telemetry, endpoint, command, and the OpenAPI snapshot.
4. Web page.
5. Mobile client regeneration, repository, feature, and entry wiring. This waits for the owner sign-out probe.
6. Docs.

Then the fresh review, fixes, and one pull request that says "Closes #555". It opens ready for review and merges after 12-07-2026.

## Verification

- `task api-check`. This covers format, lint, types, Django checks, migrations, the schema, Semgrep, and the full API suite on local Postgres at port 5432.
- `task mobile-check`.
- `task doctor` and `git diff --check`.
- Live proof after the merge (AC46): two throwaway Development accounts, one on Android and one on iOS. For each:
  - The Clerk user is gone in the dashboard.
  - A saved token gets 401 from `GET /api/me/`.
  - The `api-media-storage-smoke` style check shows the object keys are gone. The owner reads the keys before the deletion.
  - An old tag scan from another account shows the unavailable result.

  The proof records no identifiers.

## Plan decisions for owner review

These choices fill gaps that the refinement left open. Each one is easy to change.

| Item | Choice | Why |
| --- | --- | --- |
| Command with no TailTag account and no tombstone | Print `not found`, exit 1, change nothing. The owner deletes the Clerk user in the dashboard. | It adds no new behavior. The app creates a TailTag user at first sign-in, so this case is rare. |
| Deadline before the Clerk call | 20 s | 30 s worker timeout, minus the 8 s Clerk maximum, minus a 2 s margin. |
| Clerk SDK retries | None | A retry inside the window risks the worker timeout. The player or the command retries the whole purge. |
| Apple support link | Selectable text, no tap | It avoids a new `url_launcher` dependency. |

## Out of scope

- Data export, Django admin deletion, and a grace period.
- The privacy policy and Apple REST revocation. Each gets its own issue.
- The Staging secret. #547 sets it from the runbook.
- A check that finds the AC5a state on its own.
