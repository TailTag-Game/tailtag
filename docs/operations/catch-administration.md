# Catch administration and operator correction

## Overview

Catch administration provides authorized TailTag operators with visibility into confirmed catch records and an operational mechanism to remove invalid, disputed, or erroneous catches.

Catch records represent immutable gameplay facts created through player interactions. In rare operational scenarios—such as duplicate or mistaken confirmations during on-site dispute resolution—operators require a safe, auditable method to inspect and correct catch records.

## Immutable catch records

Catches cannot be manually created or edited through the Django administration interface:

- **No manual creation:** Catches can only be minted through the authoritative confirmation pipeline (`confirm_catch` in `catches.services`). Operators cannot create synthetic catches or arbitrary awards via admin.
- **No modification:** Catch attributes (`id`, `catcher_user`, `fursuit`, `convention`, `activation`, `catch_session`, and `caught_at`) are read-only. Gameplay provenance cannot be altered after the fact.
- **Bulk actions disabled:** Standard Django admin bulk actions (including bulk delete) are explicitly removed (`actions = None`, `delete_queryset` raises `PermissionDenied`). Each correction must be reviewed and executed individually.

## Permission boundary and operator authorization

Access to the Catch administration interface is restricted to authorized deletion operators:

- **Staff and superuser authorization:** Access requires an authenticated staff user (`is_staff=True`) with Django's built-in `catches.delete_catch` model permission, preserved solely as the explicit Catch correction authority, or superuser status.
- **Proportional inspection:** Catch inspection requires `catches.view_catch` or `catches.delete_catch`. The latter is not a generic substitution for another sensitive action; a read-only viewer cannot remove a Catch.
- **Player access barred:** Non-staff player accounts and unauthenticated requests are denied access and redirected to login.

## Console pages (#576)

The [operator console](operator-console.md) has its own pages for catches, catch requests, and owner blocks. They use the same permissions, services, and audit actions as the Django admin pages that this runbook describes. The Django admin pages stay available under "All records".

| Task | Console page | Action permission |
| --- | --- | --- |
| Remove a catch | Catches, then the catch, then "Remove catch" | `catches.delete_catch` |
| Invalidate a request | Catch requests, then the request, then "Invalidate request" | `catches.invalidate_catch_request` |
| Read owner blocks | Catch requests, then "Owner blocks" | None. The list is read-only. |

- The search matches a part of a player, suit, or convention name. It also matches an exact record ID, player user ID, or TailTag ID.
- You can filter each list by convention, and requests also by state.
- Names show only if you can view that player, suit, or convention. Otherwise the pages show the ID, and the search does not match the name.
- The console never searches by Clerk ID. Use the Django admin page for that.
- "Invalidate request" shows only for a pending or declined request in an open review window.
- After you remove a catch, the player can catch the same suit at that convention again, if the normal rules allow it.

## Safe search and inspection workflows

This section describes the Django admin page for catches. The console pages have the same browser guard and server redirect.


Operators locate catch records using safe, non-sensitive search identifiers:

- **Supported search fields:**
  - Catch ID (exact match)
  - Catcher user ID (exact internal integer ID)
  - Catcher Clerk user ID (e.g., `user_...`)
  - Fursuit name (substring match)
  - Fursuit TailTag ID (exact UUID string, e.g. `3fa85f64-5717-4562-b3fc-2c963f66afa6`)
  - Convention name (substring match)

### Sensitive credential protection, query sanitization, and logging boundaries

Raw QR catch credentials and payload strings (e.g., `tailtag:catch:v1:...`) represent short-lived secrets. Operators must never query credential tokens, store them in operational notes, or enter them into browser address bars.

The privacy and sanitization guarantees are divided into application-controlled technical controls and an operational perimeter boundary:

#### Application-controlled guarantees

1. **Client-side submission prevention:** The admin changelist template (`admin/catches/catch/change_list.html`) attaches an active guard to `#changelist-search`. If any input field contains a pattern matching a sensitive QR catch credential token (`CATCH_CREDENTIAL_TOKEN_PATTERN`), client-side JavaScript intercepts the submit event (`event.preventDefault()`), clears the input field, and alerts the operator. This ensures standard operator searches never transmit credential tokens across the wire as HTTP GET query strings.
2. **Server-side multi-parameter sanitization and redirect:** If a credential-bearing GET request reaches Django (e.g. from direct URL navigation, automated scripts, or with JavaScript disabled), `CatchAdmin.changelist_view` scans all query parameters (keys and values). If any sensitive credential token is detected, Django immediately issues an HTTP 302 redirect (`HttpResponseRedirect`) to a sanitized URL:
   - Sensitive search values under `q` are replaced with `__tailtag_admin_credential_query_redacted__`.
   - Any additional or arbitrary query parameters containing sensitive tokens (such as `?foo=<token>` or `?<token>=value`) are stripped and dropped entirely.
   - Non-sensitive parameters (such as convention or timestamp filters) are preserved.
   This redirect replaces the browser's address bar and history, preventing downstream same-origin navigation from leaking credential tokens via `Referer` headers.
3. **Application and container logging boundaries:**
   - **Django structured logging:** Application audit logging (including operator deletion logs) logs only internal entity IDs and never dumps raw GET query strings.
   - **Gunicorn container runtime:** In production, Gunicorn is invoked without `--access-logfile` (`CMD ["gunicorn", "config.wsgi:application", "--bind", "0.0.0.0:8000"]`). Gunicorn does not emit HTTP request-line access logs to container stdout or stderr, ensuring container runtime logs in Render do not capture query parameters.

#### Edge HTTP-log boundary and operational constraint

- Render edge HTTP logs: TailTag runs Development and Staging on Render. Render
  HTTP request logs show the method, path, status, and a `requestID`. No one
  has yet checked whether a query string can appear in a Render HTTP request
  log. Until someone repeats the Railway-era check below on Render, make no
  guarantee about Render edge logs.
- Railway-era record: the next three bullets are dated evidence from Railway
  Development, which is now frozen. They do not describe Render.
- **Documented Railway HTTP-log shape:** Railway's maintained
  [`railway logs` documentation](https://docs.railway.com/cli/logs#http-logs)
  describes edge HTTP logs as separate structured fields, including `method`,
  `path`, status, timing, and request ID. It documents no query-string, URL, or
  request-target field. This is distinct from application and container logs.
- **Verified Railway Development behavior:** On 2026-09-15, a direct GET to the
  deployed Catch admin changelist used a unique non-secret user agent and a
  synthetic 43-character value under `q` that matched
  `CATCH_CREDENTIAL_TOKEN_PATTERN`. The request returned HTTP 302. The single
  matching record retrieved with `railway logs --http --json` reported `GET
  /admin/catches/catch/`, status 302, and the documented HTTP metadata fields;
  it contained neither the synthetic value nor any query-related field. The
  synthetic value was not copied into durable evidence.
- **Supported guarantee:** On the verified Railway Development edge HTTP-log
  surface, the query string is not included in or exposed by the documented
  HTTP-log record: the `path` field contains only `/admin/catches/catch/`. This
  evidence supports the no-raw-credential-log requirement for Railway's
  documented, operator-visible edge HTTP logs. It does not claim visibility
  into undocumented Railway-internal telemetry; any future schema or platform-
  behavior change requires the check to be repeated before making a broader
  guarantee.
- **Operational rule:** Edge-log omission is defense in depth, not permission to
  transmit credentials in URLs. Operators must never manually craft, bookmark,
  or navigate to direct GET URLs containing raw QR credential tokens or payload
  strings. Catch inspection must always use the supported safe identifiers
  (Catch ID, Catcher user ID, Clerk ID, Fursuit name, Fursuit TailTag UUID, or
  Convention name) submitted through the admin changelist search form.

## Operator correction and deletion

When a catch is confirmed to be invalid or disputed, authorized staff operators can remove it through the individual object delete view in Django admin.

### Atomic execution and data integrity

Catch removal is executed by `remove_catch_as_operator` in `catches.services`:

1. **Transaction isolation and row locking:** Execution occurs within an atomic transaction (`transaction.atomic()`). The target `Catch` row is locked with `select_for_update()`.
2. **Referential integrity:** The `Catch` model references foreign keys (`catcher_user`, `fursuit`, `convention`, `activation`, `catch_session`) with `on_delete=models.PROTECT`. The removal deletes the `Catch` row and the catcher's `catch_approved` [player event](../specs/2026-11-09-reusable-tailtag-catch-request-contract.md#player-events). The event for the suit owner stays, because it stops a second alert (#687). Accounts, fursuits, activations, and convention records do not change.
3. **Durable audit evidence:** The admin boundary commits the deletion with one
   privacy-safe `OperatorAuditEvent` record. Structured application logs and
   `transaction.on_commit()` callbacks may aid operations, but are not
   authoritative audit evidence. The durable record contains no credential
   payloads, tokens, or other secrets; see the
   [operator authorization and audit runbook](operator-authorization-audit.md).

## Catch requests and blocks (#507)

A catch request is one catch attempt that waits for, or got, an owner decision. A block is an owner's refusal of one player for one suit at one convention. The [catch request contract](../specs/2026-11-09-reusable-tailtag-catch-request-contract.md#operator-operations) sets the operator rules.

### Find and inspect requests

An operator with `catches.view_catchrequest` or `catches.invalidate_catch_request` opens **Catches > Catch requests**.

- The list shows the player, suit, convention, stored state, request time, and whether the decline added a block.
- Filters: state and convention.
- Search: request ID (exact), player user ID (exact), suit TailTag ID (exact UUID), and convention name.
- The detail page also shows the activation, the session, and every decision time.
- Operators see the stored state `invalidated`. Players and owners see `unavailable` instead.
- Operators see a request after the review deadline until cleanup deletes it. See [catch request cleanup](catch-request-cleanup.md).

No admin path adds, edits, or deletes a request. No admin path approves, declines, undoes, or restores a request for an owner.

### Invalidate one request

An operator with `catches.invalidate_catch_request` ticks **Invalidate this pending or declined request** on the detail page and saves.

- A pending or declined request in an open review window becomes `invalidated`. A declined request keeps its decline time, so its cooldown still counts.
- Any other state, or a closed window, changes nothing and records `rejected`.
- Each attempt records one `invalidate_catch_request` audit row. See the [operator audit runbook](operator-authorization-audit.md).
- Re-enrollment or an owner action never restores an invalidated request. The player can submit a new request when the normal checks allow it.

### Actions that also invalidate requests

These existing operator actions invalidate pending and declined requests in an open window:

| Operator action | Requests that it invalidates |
| --- | --- |
| Remove a convention enrollment | The user's requests at that convention, as player and as suit owner |
| Deactivate a fursuit activation | Requests on that suit at that convention |
| Move a convention into `cancelled` | Every request at that convention |

An owner's own deactivation, a session end, a tag revocation, and a disabled profile or suit invalidate nothing. A disabled party only pauses approval.

### Inspect blocks

An operator with `catches.view_catchblock` opens **Catches > Catch blocks**. The list is read-only. Only the owner can remove a block, through the app. Cleanup deletes blocks with request history.
