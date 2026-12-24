# Operator console

The operator console is the TailTag Django admin site at `/admin/`. It covers V0 operations without a database shell. [#549](https://github.com/TailTag-Game/tailtag/issues/549) built it, and [#576](https://github.com/TailTag-Game/tailtag/issues/576) adds task-based pages to it. The owner is the only V0 operator.

The [operator authorization and audit runbook](operator-authorization-audit.md) covers the sensitive actions and their permissions. This page covers the console pages. [ADR 0016](../adrs/0016-build-operator-dashboard-inside-django-admin.md) explains why they live inside Django admin.

## Terms

- The console is the Django admin site. The class is `operator_console.site.TailTagAdminSite`.
- A console page is a custom page from #576. The overview and the convention pages are console pages.
- An old admin page is a page that Django admin builds for one record type.
- The managed operator is the normal Staging operator. It holds an exact permission set.
- A flag is one stored on or off switch. Each environment database holds its own flags.
- A cleanup run is one run of the `cleanup_catch_requests` command.
- The review window is the time when owners can still act on catch requests.
- A report is one player's complaint about a suit or a player. Its status is open or closed.

## Pages and navigation

The navigation shows only the areas that you can view.

| Area | Page today |
| --- | --- |
| Overview, Conventions | Console pages |
| Reports, Players, Suits, Catches, Catch requests, Audit log, Feature flags | Old admin pages, until #576 replaces them |
| All records | The full list of old admin pages, at `/admin/records/` |

Every old admin page keeps its URL, permissions, actions, and audit behavior. If a console page fails, open the same record from "All records". Users and their Clerk identity links are on the old admin pages only.

Each console page uses the permission checks of the matching old admin page. The server checks every request, also when a control is hidden.

A console page does not refresh itself. It shows an "As of" time and a "Refresh" link. Lists show 50 rows on each page.

If an address contains a value that looks like a tag token or a catch credential, the console removes that value and reloads the page.

## Environment badge

Every console page shows the header "TailTag Operator Console". The login page shows it too. A stripe at the top of each console page has the badge color. Next to the header, a badge names the environment, and the short commit follows it.

| Build identity | Badge | Color |
| --- | --- | --- |
| `development` | Development | Blue |
| `staging` | Staging | Amber |
| No environment, for example a local run | Local | Grey |
| The identity read fails | unknown | Grey |

The commit is the first 12 characters of `source_sha`. If the build has no commit, the badge shows "unknown". A failed identity read never stops a page from loading.

Before you change anything, read the badge. Make sure that it names the environment you mean to change.

## Dates and times

The console shows plain dates as MM-DD-YYYY, for example 11-28-2026. Date fields accept MM-DD-YYYY, and they also accept YYYY-MM-DD. The API keeps ISO 8601 for every date and time.

| Page | Timestamp format | Example |
| --- | --- | --- |
| Console pages | `MM-DD-YYYY HH:MM UTC` | `11-28-2026 17:52 UTC` |
| Old admin pages | ISO 8601 in UTC | `2026-11-28T17:52:06+00:00` |

If a record belongs to a convention with a time zone, a console page also shows the convention local time.

## Overview

The console home page at `/admin/` shows the overview. The page computes each value when it loads.

"Needs attention" comes first. It lists the open report count and each Active convention without a time zone.

| Value | What it counts | Permission |
| --- | --- | --- |
| Active conventions | Each Active convention with its name, dates, and time zone | `conventions.view_convention` |
| Enrolled players | Every enrollment row at that convention | `conventions.view_conventionenrollment` |
| Active suits | Active suit activations at that convention | `conventions.view_fursuitactivation` |
| Pending requests | `pending` requests whose review window is still open | `catches.view_catchrequest` |
| Enabled player profiles | All enabled profiles in the environment | `profiles.view_playerprofile` |
| Enabled fursuits | All enabled fursuits in the environment | `fursuits.view_fursuit` |
| Latest cleanup run | Start, finish, outcome, and deleted counts, with deleted reports | `catches.view_cleanuprun` |
| Open reports | Every open player report in the environment | `reports.view_report` |

A user without a permission does not see that value. The overview shows counts and convention fields only. It never shows a player, suit, request, token, or Clerk identifier.

If an Active convention has no time zone, the overview shows a warning on it. Catch requests stay unavailable at that convention until an operator sets the zone.

Testers join their own convention, so the per-convention counts keep them apart from the Staging synthetic baseline. The global totals include synthetic records.

## Conventions

"Conventions" lists every convention, newest start date first. You can filter by status, and you can search for a part of the name or an exact ID.

The page of one convention shows its details, its enrollments, its suit activations, and its audit history. The table shows what each part needs:

| Part | Permission |
| --- | --- |
| Details | `conventions.view_convention` |
| New convention | `conventions.add_convention` |
| Edit details | `conventions.change_convention` |
| Enrollments | `conventions.view_conventionenrollment` |
| Player names | `profiles.view_playerprofile` |
| Remove an enrollment | `conventions.remove_convention_enrollment` |
| Suit activations | `conventions.view_fursuitactivation` |
| Suit names and owner IDs | `fursuits.view_fursuit` |
| Deactivate a suit | `conventions.deactivate_fursuit_activation` |
| Audit history | `operator_audit.view_operatorauditevent` |

A permission for an action also opens the part that holds it. For example, `conventions.remove_convention_enrollment` opens the enrollments.

The managed Staging operator cannot create or edit a convention, so it does not see those controls. Use the emergency superuser for Staging convention setup.

A new convention is always a Draft. A create, a detail edit, and a status change each write a Django admin log entry. The old admin page shows them under "History".

### Change the status

1. Open the convention.
2. In "Change status", select the change.
3. Read the consequences and the environment name.
4. Confirm the change.

| Change | Permission | Audit row |
| --- | --- | --- |
| Into or out of Active | `conventions.set_convention_playability` | `set_convention_playability` |
| Into Cancelled | `conventions.set_convention_playability` | `set_convention_playability` |
| Paused to Completed | `conventions.change_convention` | None |

The page does not offer every status change. To move a convention back to Draft, or from Completed or Cancelled to Paused, use the old admin page.

If the server refuses a change, the page returns with the reason and nothing changes. A refused audited change records `rejected`. This also happens when someone changed the status after you opened the page. If you do not hold the permission, the response is HTTP 403 and the audit row records `denied`.

## Activation readiness

A convention can move into Active only when it is ready:

- It has a time zone. The saved zone counts, and so does a zone submitted with the change.
- Its end date is today or later in the convention's time zone.

The rule applies to every move into Active, for example from Draft or Paused. The convention page shows an "Activation readiness" field, and the old admin page does too. It lists each missing item, or it shows "Ready".

If an operator saves a move into Active that is not ready, the console refuses it and nothing is saved. A console page shows the reason, and the old admin page returns HTTP 403. The save checks readiness again after it locks the convention, with a fresh clock read. A save that crosses local midnight on the end date is refused too. The audit log records one `set_convention_playability` row with the outcome `rejected`.

A convention that was already Active without a time zone stays Active. An edit that does not change playability still saves.

## Audit viewer

The console lists `OperatorAuditEvent` rows under "Operator audit events". Opening the list needs `operator_audit.view_operatorauditevent`, or a superuser.

The list shows time, action, outcome, actor class, actor, record type, and record ID. Newest rows come first. You can filter by action, outcome, and actor class, and drill down by date.

The viewer keeps the audit redaction rules:

- The actor shows as "TailTag user N". The viewer never shows a Clerk ID, an operator identifier, or an email.
- The record ID is plain text with no link. Cleanup can delete the record that an older row names.
- The list has no search box and no export.

The page of a convention also shows the 10 newest audit rows of that convention, with the same redaction.

The viewer is read-only for every user, superusers included. No path adds, changes, or deletes an audit row.

## Report queue

Players report a suit or a player from the app ([#567](https://github.com/TailTag-Game/tailtag/issues/567)). The console lists reports under "Reports". Opening the list needs `reports.view_report`, `reports.close_report`, or a superuser.

Open reports come first, and newest reports come first within each status. Each row shows:

- the time, the target type, and the snapshot. The snapshot is the suit name, or the handle and display name, at the time of the report. The detail page of a suit report also shows the bio snapshot (`bio_snapshot`), which is the suit bio at the time of the report.
- a link to the reported suit or player profile
- the reason, the note, and the status
- the reporter's TailTag user ID and handle

You can filter by status, target type, and reason. Every field is read-only. No path adds or deletes a report.

To act on a report:

1. Open the target link.
2. If the content breaks the terms of use, turn off "Is enabled" on the suit or the profile and save. The audit log records `set_fursuit_enabled` or `set_profile_enabled`. Other players then see "Unavailable suit" or "Unavailable player".
3. Open the report. In "Close this report as", pick "Action taken" or "No action", and save.

Closing needs `reports.close_report`. The server saves the close time and the operator. The audit log records `close_report` on `reports.report`:

| Case | Audit outcome |
| --- | --- |
| The report was open | `succeeded` |
| The report was already closed, or the save picked no resolution | `rejected` |
| The user lacks `reports.close_report` | `denied` |

A player can report the same target again only after an operator closes the open report. The first daily [catch request cleanup](catch-request-cleanup.md) that runs more than 30 days after a report closes deletes it. Account deletion deletes the reports that the player sent and the reports about the player.

The owner reviews open reports within 24 hours. See [field beta operations](field-beta-operations.md) for monitor M10.

## Feature flags

The console lists flags under "Feature flags". A migration seeds each flag. No console path adds, renames, or deletes a flag.

| Flag | Seeded value | Meaning |
| --- | --- | --- |
| `passkeys_enabled` | Off | The app shows passkey options only when this flag is on. [#548](https://github.com/TailTag-Game/tailtag/issues/548) added the app behavior. |
| `terms_required` | Off | When this flag is on, a player must accept the current terms of use before they take part. [#567](https://github.com/TailTag-Game/tailtag/issues/567) added the gate. |

To change a flag:

1. Open the flag in "Feature flags".
2. Change "Enabled".
3. Select "Save".

Anyone can read a public flag at `GET /api/feature-flags/` without sign-in. The app reads it at start and each time it returns to the foreground. A change shows in the app after its next return to the foreground.

Each change is a sensitive action with the audit action `set_feature_flag`. A change needs `feature_flags.set_feature_flag`. Inspecting a flag needs `feature_flags.view_featureflag` or `feature_flags.set_feature_flag`. A save that keeps the same value records `rejected`. A staff user without the permission records `denied`. The audit row never holds the flag value.

### Development step after #548

The flag starts off in every environment. After the #548 build deploys to Development, turn `passkeys_enabled` on in the Development console. Development already has the Clerk passkey setup. Leave Staging off until its passkey setup is ready.

### The `terms_required` flag

The terms of use are at `/terms/` on the API host. A player accepts them with the onboarding checkbox. A player who onboarded before #567 accepts them on a blocking screen in the app.

While the flag is off, the server records each acceptance but does not require one. While the flag is on, the server applies these rules:

- A player who has not accepted the current terms is not eligible to take part. Other players cannot find or catch that player's suits.
- Profile edits, avatar uploads after onboarding, and suit writes return 403 with the code `terms_acceptance_required`.
- Onboarding without the terms checkbox returns 400.

The flag starts off in every environment. Turn it on only after testers have a build that matches the current terms version. An older build cannot accept a newer terms version while the flag is on. If you increase the terms version, turn the flag off before you deploy the API. Turn it back on after testers update their app. Turning it off keeps every recorded acceptance.

The simulator pool accepts the current terms during setup, so simulator runs keep working while the flag is on.

## Permissions

The Development operator is a superuser, so it sees every console page.

The managed Staging operator holds the exact set in `EXPECTED_PERMISSION_NAMES`. #549 added four permissions to that set:

- `operator_audit.view_operatorauditevent`
- `feature_flags.set_feature_flag`
- `feature_flags.view_featureflag`
- `catches.view_cleanuprun`

#567 added two more:

- `reports.view_report`
- `reports.close_report`

`managed-upgrade` upgrades only a group that holds exactly the set before the latest addition. After #567, that is the #549 set. After the promotion that carries #567, the owner runs `managed-upgrade` on Staging. The [operator authorization and audit runbook](operator-authorization-audit.md#normal-staging-operator-provisioning) describes the steps.

If Staging has not run the #549 upgrade yet, run it before the promotion that carries #567. After that promotion, the inspector refuses the pre-#549 set as `FAIL_MANAGED_OPERATOR_PERMISSION`.
