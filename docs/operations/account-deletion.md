# Account deletion

This runbook covers player account deletion
([#555](https://github.com/TailTag-Game/tailtag/issues/555),
[#559](https://github.com/TailTag-Game/tailtag/issues/559),
[#561](https://github.com/TailTag-Game/tailtag/issues/561)). It says what
TailTag deletes, and what it keeps and for how long. It also covers deletion
requests from the web and deletions that are still unfinished.

Terms used here:

- The deletion commit is the one database transaction that deletes a player's
  TailTag rows. After it, the deletion is accepted, and nobody can cancel it.
- The outside steps are the Clerk user delete and the R2 image deletes.
- An unfinished record is a database row that holds what the outside steps still
  need. The deletion commit adds it.
- The sweep is the daily task that runs the outside steps again for each
  unfinished record.
- A tombstone is a stored SHA-256 digest of a deleted Clerk user ID. Sign-in
  rejects that subject with 401 and the code `account_deleted`.
- An Apple grant is the permission that Sign in with Apple gives TailTag. While
  it exists, TailTag is in the player's Apple Account list.
- A shell is a Render shell on a service. It starts outside the app folder, so
  run `cd /app` first in each new shell.
- A blocked account is a staff user, an operator audit actor, or a user that a
  Staging reset identity row names. It cannot delete itself.

## How a player deletes an account

- In the app: the account menu has a Delete account item. A confirmation step
  sends `DELETE /api/account/`. After a 204 the app signs out. On iOS, a player
  with a linked Apple account first
  [confirms with Apple](#sign-in-with-apple-revocation).
- Without the app: the public page at `/account-deletion/` on each API host
  explains the steps. The Play Store listing links to it. The player sends an
  email, and the owner runs the
  [web request procedure](#web-deletion-requests).

The page names the contact address `finn@finnthepanther.com`. Requests to it
reach the owner.

## What TailTag deletes

The server works in this order:

1. The deletion commit deletes the rows, writes the tombstone, and adds one
   unfinished record. If it fails, the API returns 503, and nothing changed.
   [Time limits](#time-limits) describes one rare exception.
2. The same request deletes the Clerk user, and then each image. If one step
   fails, the others still run.
3. When every outside step is done, the server deletes the unfinished record.

After step 1 the API returns 204, even if an outside step failed. The player's
game data is gone, and the old session gets 401 `account_deleted`. The
[sweep](#the-daily-sweep) finishes the outside steps. This usually takes less
than a day.

| System | Deleted |
| --- | --- |
| Clerk | The Clerk user: email addresses, Google and Apple links, passkeys, and sessions |
| TailTag database | The user row, profile, convention enrollments, suits, tags, activations, catch sessions, and catch credentials |
| TailTag database | The player's catches, catch requests, and blocks |
| TailTag database | Catches, catch requests, and blocks that other players made of the player's suits |
| TailTag database | Player events that the player got or caused, and events about the player's suits ([#687](https://github.com/TailTag-Game/tailtag/issues/687)) |
| TailTag database | Reports that the player sent, and reports about the player's profile or suits, open or closed ([#567](https://github.com/TailTag-Game/tailtag/issues/567)) |
| TailTag database | The player's registered phones and notification settings ([#688](https://github.com/TailTag-Game/tailtag/issues/688)) |
| R2 | The avatar and every suit photo |

Other players lose the catches of the deleted player's suits from their catch
history. The owner approved this in #555 G4.

The handle is free at once. Another player can take it.

### Sign in with Apple revocation

On iOS, the app removes the Apple grant before it deletes the account
([#561](https://github.com/TailTag-Game/tailtag/issues/561)):

1. The app shows the Apple sheet and gets an authorization code. The code works
   once and expires after five minutes.
2. The app sends the code to `POST /api/account/apple-revocation/`.
3. The server exchanges the code for Apple tokens, and revokes the refresh
   token. It stores no code and no token.
4. After a 204, the app sends `DELETE /api/account/`.

A failed revocation never blocks a deletion. If the player cancels the sheet or
a step fails, the app deletes nothing yet. The player then chooses "Try again",
"Delete anyway", or "Keep account".

Android players, web requests, and iPhone players with no linked Apple account
have no Apple sheet. Those players remove TailTag themselves with
[Apple's steps](https://support.apple.com/en-us/102571). The app shows the steps
before the deletion, also to a player who never used Apple. TailTag does not
record whether a player who removed Apple still has the grant.

Nobody can revoke the grant after the deletion. TailTag holds no Apple token,
and only the player can get a new code.

## What TailTag keeps, and for how long

| Data | Where | Kept |
| --- | --- | --- |
| A SHA-256 digest of the Clerk user ID | `accounts_deletedclerkidentity` | No expiry. It holds no raw ID, name, or email. |
| The raw Clerk user ID, the image keys, and the time of an unfinished deletion | `accounts_unfinishedaccountdeletion` | Until the Clerk user and the images are gone. It has no expiry. |
| A copy of the deleted rows | Render point-in-time recovery | Up to 7 days |
| Request logs | Render | 14 days, with no player, Clerk, or suit IDs |
| Error, trace, and metric data, and app error reports | Sentry | 30 days, with no player, Clerk, or suit IDs |
| Operator audit rows that name a deleted record | `operator_audit_operatorauditevent` | No expiry. Rows keep the record number only. |
| Any manual database export | Wherever the owner keeps it | Until the owner deletes it |

See [telemetry retention](../architecture/backend/telemetry-retention-access.md)
for the log and Sentry limits.

### After a database restore

A restore to a point before a deletion brings the deleted rows back. It also
removes the tombstone and the unfinished record. The restored database then
does not know which Clerk user and images were still left. So finish every
deletion first, and then repeat the deletions in the restored database.

Before the restore:

1. Make sure that no player can start a deletion until the restored database
   serves traffic.
2. In a shell on the environment's web service, run
   `python manage.py sweep_account_deletions`. Run it again until the output shows `0 unfinished`.
   If a record stays unfinished,
   [find the reason](#find-and-finish-unfinished-deletions) and fix it.
3. Save the tombstones. Run this command. Copy the count and the long line that
   it prints:

   ```bash
   python manage.py shell -c "from accounts.models import DeletedClerkIdentity as D; print(D.objects.count()); print(*D.objects.values_list('subject_digest', flat=True))"
   ```

If step 2 or step 3 is not possible, stop. Keep the old database, and do not let
the restored database serve traffic. The old database then holds the only list
of what is left, and the next step needs a reviewed plan.

After the restore, and before the restored database serves traffic:

1. Point one shell at the restored database, as in
   [catch request cleanup](catch-request-cleanup.md#after-a-database-restore)
   steps 2 to 4.
2. Run this command, and then paste the saved long line:

   ```bash
   read -r TOMBSTONES && export TOMBSTONES
   ```

3. Run this command. It adds each tombstone, and then deletes each restored
   account. It prints one result for each account, with no Clerk ID:

   ```bash
   python manage.py shell -c "
   import os
   from accounts.deleted_identities import subject_digest
   from accounts.deletion import delete_account
   from accounts.models import DeletedClerkIdentity, User
   digests = set(os.environ['TOMBSTONES'].split())
   for digest in digests:
       DeletedClerkIdentity.objects.get_or_create(subject_digest=digest)
   for subject in list(User.objects.values_list('clerk_user_id', flat=True)):
       if subject_digest(subject) in digests:
           print(delete_account(subject).result)
   print(len(digests), 'tombstones checked')
   "
   ```

4. Make sure that the last line shows the saved count. A terminal can cut a long
   pasted line. If the count is lower, set `TOMBSTONES` again in smaller parts,
   and run step 3 for each part.
5. Make sure that each result is `deleted`. If a result is `unfinished`, run
   `python manage.py sweep_account_deletions` in the same shell session until the
   output shows `0 unfinished`.

A restore can also bring back an unfinished record that was already finished.
The sweep repeats its steps with no harm.

### With an older API image

An API image cannot delete an account that has rows in a table that the image does
not know. The API returns 503, and nothing changes. Images from before
[#688](https://github.com/TailTag-Game/tailtag/issues/688) have this limit for a
player with a registered phone or saved notification settings. Images from before
#687 have it for player events.

If a release has a fault, fix it with a newer image. If you must return to an image
from before #688, empty both tables right before the return:

1. Open a shell on the environment's web service, while it still runs the newer
   image.
2. Run this command. It deletes every registered phone and every saved setting:

   ```bash
   python manage.py shell -c "from notifications.models import NotificationSettings, Phone; print(Phone.objects.all().delete()[0], NotificationSettings.objects.all().delete()[0])"
   ```

3. Deploy the older image at once.
4. When the older image is live, open a new shell on the same web service. Run this
   command. It deletes the phones and the settings that players stored between steps
   2 and 3. The older image does not know these tables, so the command uses SQL:

   ```bash
   python manage.py shell -c "from django.db import connection; c = connection.cursor(); c.execute('DELETE FROM notifications_phone'); print(c.rowcount); c.execute('DELETE FROM notifications_notificationsettings'); print(c.rowcount)"
   ```

Until step 4 is done, an account deletion can still return 503 for those players. It
works again after step 4. Players also lose their saved notification settings. After
the next newer image, each phone registers again when the player opens the app.

## Web deletion requests

TailTag stores no email address, so the owner matches the sender in Clerk.

1. Open the Clerk dashboard for the environment that the player uses. Find the
   user by the sender's email address. Make sure that Clerk shows the address as
   verified on that user. An unverified address can belong to another person, so
   it is not a match. Copy the user ID. If no user matches, reply that TailTag
   has no account for that address.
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
   | `unavailable: <reason>` | 3 | The deletion did not finish. Fix the reason, then run the command again. A second run is always safe. |
   | `unfinished: <reason>` | 4 | The game data is gone. The sweep finishes the rest. To finish it sooner, fix the reason, then run the command again. |

6. Reply to the player within 30 days of the request. Reply only after the
   command prints `deleted` or `already deleted`. Include this text in the
   reply: "If you signed in with Apple, remove TailTag from your Apple Account.
   Apple explains how at https://support.apple.com/en-us/102571."

Copy no email address, Clerk ID, handle, or name into an issue, a pull request,
or the repository.

## Unfinished deletions

A Clerk fault, an R2 fault, or a stopped server process can leave outside steps
undone after the deletion commit. The unfinished record then stays, and the
sweep finishes the deletion. The player has nothing left to do.

If the player signs in again before the Clerk user is gone, the API returns 401
`account_deleted`. The app signs out and says that a new account can take about
a day.

### The daily sweep

The cron jobs `tailtag-cleanup-dev` and `tailtag-cleanup-stg` run
`python manage.py run_daily_jobs` at 10:00 UTC each day. That command runs the
[catch request cleanup](catch-request-cleanup.md) first, and then
`sweep_account_deletions`. If the first task fails, the second task still runs.

The sweep tries each unfinished record once. If one record fails, the sweep
continues with the next one, and the next run tries the failed record again. Two
sweeps can overlap with no harm, because a missing image and a Clerk 404 both
count as deleted.

If any record stays unfinished, the cron run exits with status 1. On Staging,
monitor M9 also sends an alert. See
[field beta operations](field-beta-operations.md#monitors).

### Find and finish unfinished deletions

1. Open a shell on the environment's web service. Run:

   ```bash
   python manage.py sweep_account_deletions
   ```

2. Read the output. It shows how many deletions the run finished, how many stay
   unfinished, and the age of the oldest one. It shows no Clerk ID and no image
   key. The exit status is 0 when none stay unfinished.
3. If some stay unfinished, find the reason. Read `tailtag_reason` on the
   `tailtag.accounts.deletion_sweep` log lines of that run:

   | Reason | Next step |
   | --- | --- |
   | `clerk_unavailable` | Check the Clerk status page, and make sure that `CLERK_SECRET_KEY` is the current key of this environment. |
   | `storage_unavailable` | Follow [storage or media failure](staging-first-response.md#storage-or-media-failure). |
   | `deletion_not_configured` | [Add the Clerk secret key](#clerk-secret-key) to the service. |
   | `database_unavailable` | Follow [database unavailable or degraded](staging-first-response.md#database-unavailable-or-degraded). |
   | `other` | Read the log line `Unexpected account deletion failure.` It names the error type. |

4. Run the command again.

To finish one known account, run `delete_player_account` with its Clerk user ID.
It runs the outside steps that are left.

## Configuration

### Clerk secret key

The server calls the Clerk Backend API with `CLERK_SECRET_KEY`. That key has
full admin power over its Clerk instance.

- Only `services/api/accounts/clerk_users.py` reads it. No log, response, or
  error message carries it.
- Set it as a Render secret on the web service and on the cron job of the same
  environment. Set it nowhere else. `render.yaml` lists it with `sync: false`
  on all four services.
- A Blueprint sync does not add a new `sync: false` value to an existing
  service. Add the key to each cron job by hand, on its **Environment** page.
  Do this only after the cron job runs an image that includes #559. An older
  image refuses to start with the key, and then no daily task runs.
- Copy the key from the web service of the same environment. With the key of
  another Clerk instance, Clerk answers 404 for every user. The sweep counts 404
  as deleted, so it removes the records and sends no alert. The Clerk users
  then stay, and no later sweep can find them.
- The cron jobs keep Clerk request authentication off. They serve no HTTP
  traffic, and only the sweep uses the key.
- Without the key on the web service, `DELETE /api/account/` returns 503
  `account_deletion_unavailable` and changes nothing. The rest of the API works.
- Without the key on the cron job, the sweep deletes the images. It cannot
  delete the Clerk users, so each unfinished record stays and the run fails.
- On the web service, use the key of the same Clerk instance as `CLERK_JWT_KEY`.

| Environment | Owner |
| --- | --- |
| Development | #555 owner setup step |
| Staging | [#547](https://github.com/TailTag-Game/tailtag/issues/547) |
| Production | A later issue |

If the key leaks, roll it in the Clerk dashboard under API keys. Then update the
Render secret on the web service and on the cron job.

### Apple key

The server signs its calls to Apple with one private key. Three settings hold
it:

| Setting | Value |
| --- | --- |
| `APPLE_SIGN_IN_PRIVATE_KEY` | The full text of the `.p8` file, with its first and last lines |
| `APPLE_SIGN_IN_KEY_ID` | The 10-character key ID |
| `APPLE_SIGN_IN_TEAM_ID` | The 10-character Apple team ID |

- Only `services/api/accounts/apple_tokens.py` uses the key. No log, response,
  or error message carries it.
- Set all three as Render secrets on the web service, or set none. A partial or
  malformed set stops the API at startup. An empty value counts as not set.
- Do not set them on a cron job. The sweep never calls Apple.
- Without them, the revocation endpoint returns 503
  `apple_revocation_unavailable`. Account deletion still works.
- Development and Staging use the same key, because both use the app ID
  `app.tailtag`. A later issue adds a Production key.
- Never put the key, the key ID, or the team ID in the repository, an issue, or
  a pull request.

To set up the key:

1. In the Apple Developer account, open Certificates, Identifiers & Profiles,
   and then Keys. Add a key with Sign in with Apple, and choose `app.tailtag` as
   its primary App ID.
2. Download the `.p8` file. Apple lets you download it only once. Keep it in the
   owner's password manager, and then delete the downloaded file.
3. In Render, open the **Environment** page of `tailtag-api-dev`. Add
   the three values in one save. A Blueprint sync does not add them to an
   existing service.
4. Make sure that the service starts. Then do the same on the Staging web
   service, `tailtag-api-stg`.

To rotate the key:

1. Add a second key at Apple with the same steps.
2. Set the new private key and key ID in one save on each web service. A
   rotation always changes both services.
3. Delete one test account on each environment, and make sure that
   `tailtag.accounts.apple_revocation` records `succeeded`.
4. Revoke the old key at Apple.

If the key leaks, revoke it at Apple first, and then add and set a new one. Until
the new key is set, revocation returns 503 and players see the choice above.

### Clerk "delete self" stays off

Keep "Allow users to delete their accounts" off on every Clerk instance. With
it on, a client can delete its Clerk user directly. That skips the server and
leaves the player's TailTag data behind with no way to sign in.

### Time limits

The deletion commit makes no network call to Clerk or R2. The outside steps run
after it, with no open transaction.

The request stops before the 30 s Gunicorn worker limit. It starts a step only
if the longest normal run of that step ends within 28 s of the start of the
deletion:

- The Clerk delete takes at most about 8 s, so it starts in the first 20 s.
- One image delete takes at most about 15 s, so it starts in the first 13 s.

These limits do not count DNS lookup time. If the worker stops anyway, the
unfinished record stays, and the sweep finishes the work. The sweep has no time
limit of its own.

One rare case looks wrong but is safe. If the database connection breaks during
the deletion commit, the API can return 503 although the commit succeeded. The
retry then gets 401 `account_deleted`, and the sweep finishes the deletion.

## Monitoring

`tailtag.accounts.deletion` records one outcome per request.
`tailtag.accounts.apple_revocation` records one outcome per revocation request.
No monitor watches it.
`tailtag.accounts.deletion_sweep` records one outcome for each record that a
sweep tries, and monitor M9 watches its failures. A sign-in with the
token of a deleted account records `tailtag.authentication.verification` as
`rejected` with reason `account_deleted`. The M7 authentication alert does not
count that reason. See
[backend domain outcomes](backend-domain-outcomes.md#account-deletion).

## Limits

- TailTag cannot remove the Apple grant for an Android player, for a web
  request, for a player who removed Apple from the sign-in methods, or after
  "Delete anyway". The app and the page show Apple's steps.
- The iPhone app reads the linked accounts from Clerk before the deletion. If
  that read fails and the player linked Apple on another device since the last
  read, the app does not ask Apple. TailTag then stays in the Apple Account list.
- The server tries a failed revocation one more time only in the first 8 s.
  This keeps most answers inside the 15 s limit of the app. It is not a hard
  limit: DNS lookups do not count, and each socket read has its own limit. If
  the app gives up first, the revocation can still succeed on the server.
- The player privacy policy is at `/privacy/`. See
  [Privacy policy and store answers](privacy.md).
