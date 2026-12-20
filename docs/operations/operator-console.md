# Operator console

The operator console is the TailTag Django admin site at `/admin/`. It covers V0 operations without a database shell. [#549](https://github.com/TailTag-Game/tailtag/issues/549) built it. The owner is the only V0 operator.

The [operator authorization and audit runbook](operator-authorization-audit.md) covers the sensitive actions and their permissions. This page covers the console pages that #549 added.

## Terms

- The console is the Django admin site. The class is `operator_console.site.TailTagAdminSite`.
- The managed operator is the normal Staging operator. It holds an exact permission set.
- A flag is one stored on or off switch. Each environment database holds its own flags.
- A cleanup run is one run of the `cleanup_catch_requests` command.
- The review window is the time when owners can still act on catch requests.
- A report is one player's complaint about a suit or a player. Its status is open or closed.

## Environment badge

Every console page shows the header "TailTag Operator Console". The login page shows it too. Next to the header, a badge names the environment, and the short commit follows it.

| Build identity | Badge | Color |
| --- | --- | --- |
| `development` | Development | Blue |
| `staging` | Staging | Amber |
| No environment, for example a local run | Local | Grey |
| The identity read fails | unknown | Grey |

The commit is the first 12 characters of `source_sha`. If the build has no commit, the badge shows "unknown". A failed identity read never stops a page from loading.

Before you change anything, read the badge. Make sure that it names the environment you mean to change.

## Dates and times

The console shows plain dates as MM-DD-YYYY, for example 11-28-2026. Date fields accept MM-DD-YYYY, and they also accept YYYY-MM-DD. Timestamps are in UTC and use the ISO 8601 format, for example `2026-11-28T17:52:06+00:00`. The API keeps ISO 8601 for every date and time.

## Overview

The admin home page shows the overview above the app list. The page computes each value when it loads.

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

## Activation readiness

A convention can move into Active only when it is ready:

- It has a time zone. The saved zone counts, and so does a zone submitted with the change.
- Its end date is today or later in the convention's time zone.

The rule applies to every move into Active, for example from Draft or Paused. The convention change page shows an "Activation readiness" field. It lists each missing item, or it shows "Ready".

If an operator saves a move into Active that is not ready, the console refuses it with HTTP 403. Nothing is saved. The save checks readiness again after it locks the convention, with a fresh clock read. A save that crosses local midnight on the end date is refused too. The audit log records one `set_convention_playability` row with the outcome `rejected`.

A convention that was already Active without a time zone stays Active. An edit that does not change playability still saves.

## Audit viewer

The console lists `OperatorAuditEvent` rows under "Operator audit events". Opening the list needs `operator_audit.view_operatorauditevent`, or a superuser.

The list shows time, action, outcome, actor class, actor, record type, and record ID. Newest rows come first. You can filter by action, outcome, and actor class, and drill down by date.

The viewer keeps the audit redaction rules:

- The actor shows as "TailTag user N". The viewer never shows a Clerk ID, an operator identifier, or an email.
- The record ID is plain text with no link. Cleanup can delete the record that an older row names.
- The list has no search box and no export.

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
