# Account deletion

This runbook covers player account deletion
([#555](https://github.com/TailTag-Game/tailtag/issues/555)). It says what
TailTag deletes, and what it keeps and for how long. It also covers deletion
requests from the web and recovery after a failed deletion.

Terms used here:

- The purge is the server step that deletes a player's TailTag rows, stored
  images, and Clerk user.
- A tombstone is a stored SHA-256 digest of a deleted Clerk user ID. Sign-in
  rejects that subject with 401 and the code `account_deleted`.
- A blocked account is a staff user, an operator audit actor, or a user that a
  Staging reset identity row names. It cannot delete itself.

## How a player deletes an account

- In the app: the account menu has a Delete account item. A confirmation step
  sends `DELETE /api/account/`. After a 204 the app signs out.
- Without the app: the public page at `/account-deletion/` on each API host
  explains the steps. The Play Store listing links to it. The player sends an
  email, and the owner runs the
  [web request procedure](#web-deletion-requests).

The page names the contact address `finn@finnthepanther.com`. Requests to it
reach the owner.

## What TailTag deletes

The purge runs in one database transaction. It deletes the rows, writes the
tombstone, deletes the images, calls Clerk last, and then commits.

| System | Deleted |
| --- | --- |
| Clerk | The Clerk user: email address, Google and Apple links, passkeys, and sessions |
| TailTag database | The user row, profile, convention enrollments, suits, tags, activations, catch sessions, and catch credentials |
| TailTag database | The player's catches, catch requests, and blocks |
| TailTag database | Catches, catch requests, and blocks that other players made of the player's suits |
| R2 | The avatar and every suit photo |

Other players lose the catches of the deleted player's suits from their catch
history. The owner approved this in #555 G4.

The handle is free at once. Another player can take it.

## What TailTag keeps, and for how long

| Data | Where | Kept |
| --- | --- | --- |
| A SHA-256 digest of the Clerk user ID | `accounts_deletedclerkidentity` | No expiry. It holds no raw ID, name, or email. |
| A copy of the deleted rows | Render point-in-time recovery | Up to 7 days |
| Request logs | Render | 14 days, with no player, Clerk, or suit IDs |
| Error, trace, and metric data, and app error reports | Sentry | 30 days, with no player, Clerk, or suit IDs |
| Operator audit rows that name a deleted record | `operator_audit_operatorauditevent` | No expiry. Rows keep the record number only. |
| Any manual database export | Wherever the owner keeps it | Until the owner deletes it |

See [telemetry retention](../architecture/backend/telemetry-retention-access.md)
for the log and Sentry limits.

### After a database restore

A restore to a point before a deletion brings the deleted rows back. Nobody
can sign in to that account, because its Clerk user is gone. Delete it again:

1. Before the restore, save the `subject_digest` values from
   `accounts_deletedclerkidentity`.
2. After the restore, find each user whose Clerk ID digest is on that list.
3. Run `delete_player_account` for each one, as in
   [web deletion requests](#web-deletion-requests) step 4.

## Web deletion requests

TailTag stores no email address, so the owner matches the sender in Clerk.

1. Open the Clerk dashboard for the environment that the player uses. Find the
   user by the sender's email address. Copy the user ID. If no user matches,
   reply that TailTag has no account for that address.
2. If the sender address does not match the Clerk user, do not delete. Ask the
   player to write from the address that they use with TailTag.
3. A sender address can be forged, so prove control of the address first.
   Write a new email to the address that the Clerk user holds, not a reply to
   the request. Include a short one-time code. Delete only after a reply from
   that address returns the code.
4. Open a shell on the environment's web service, not the cron job. Run:

   ```bash
   python manage.py delete_player_account --clerk-user-id <user-id>
   ```

5. Read the one result line:

   | Output | Exit | Next step |
   | --- | --- | --- |
   | `deleted` | 0 | Done |
   | `already deleted` | 0 | Done. A tombstone exists. |
   | `not found` | 1 | TailTag has no row for this user. Delete the user in the Clerk dashboard. |
   | `blocked` | 2 | The account is staff, an audit actor, or a rehearsal user. The owner decides by hand. |
   | `unavailable: <reason>` | 3 | The deletion did not finish. Fix the reason, then run the command again. |

6. Reply to the player within 30 days of the request.

Copy no email address, Clerk ID, handle, or name into an issue, a pull request,
or the repository.

## Recovering a failed deletion

The app shows a retry message after any 503. The database rows are unchanged,
and a retry is safe. Some images can already be gone, because R2 deletes do
not roll back. A retry finishes the job, because a missing image and a Clerk
404 both count as deleted.

One case leaves data behind. If Clerk deleted the user and the database commit
then failed, the rows come back, but nobody can sign in. To finish it:

1. Find the profile by handle in the
   [operator console](operator-console.md). Note its TailTag user number. The
   console never shows a Clerk ID.
2. On the environment's web service, open `python manage.py shell` and read
   `User.objects.get(pk=<number>).clerk_user_id` from `accounts.models`. Do not
   copy the value anywhere.
3. Run `delete_player_account` with that ID. Clerk returns 404, which counts as
   deleted, and the command commits the purge.

No automatic check finds this case.

## Configuration

### Clerk secret key

The server calls the Clerk Backend API with `CLERK_SECRET_KEY`. That key has
full admin power over its Clerk instance.

- Only `services/api/accounts/clerk_users.py` reads it. No log, response, or
  error message carries it.
- Set it as a Render secret on the web service only. `render.yaml` lists it
  with `sync: false` on `tailtag-api-dev` and `tailtag-api-stg`.
- The cron jobs run with Clerk authentication off. The settings refuse the key
  there, so never add it to a cron job.
- Without the key, `DELETE /api/account/` returns 503
  `account_deletion_unavailable`, and the rest of the API works.
- Use the key of the same Clerk instance as `CLERK_JWT_KEY`.

| Environment | Owner |
| --- | --- |
| Development | #555 owner setup step |
| Staging | [#547](https://github.com/TailTag-Game/tailtag/issues/547) |
| Production | A later issue |

If the key leaks, roll it in the Clerk dashboard under API keys, then update
the Render secret.

### Clerk "delete self" stays off

Keep "Allow users to delete their accounts" off on every Clerk instance. With
it on, a client can delete its Clerk user directly. That skips the purge and
leaves the player's TailTag data behind with no way to sign in.

### Time limits

The purge keeps one database transaction open across the R2 and Clerk calls.
The Clerk call has short limits for each phase: connect 2 s, read 4 s, write
1 s, and pool 1 s. A normal call stays well under 8 s. The limits are not a
hard wall-clock limit, and DNS lookup time is not covered. If 20 s have passed
before the Clerk call starts, the purge rolls back and returns 503. This keeps
the call inside the 30 s Gunicorn worker timeout in normal conditions.

## Monitoring

`tailtag.accounts.deletion` records one outcome per request. A sign-in with the
token of a deleted account records `tailtag.authentication.verification` as
`rejected` with reason `account_deleted`. The M7 authentication alert does not
count that reason. See
[backend domain outcomes](backend-domain-outcomes.md#account-deletion).

## Limits

- Apple Sign in with Apple tokens are not revoked through the Apple REST API.
  The app and the page tell Apple players how to remove TailTag in their Apple
  Account settings. A follow-up issue adds REST revocation before public App
  Store review.
- The player privacy policy is at `/privacy/`. See
  [Privacy policy and store answers](privacy.md).
