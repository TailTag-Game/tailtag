# Field-beta operator authorization and audit

This runbook covers the 12 sensitive Django-admin actions for
field-beta operations. It is not an operator-management UI or a product API.
The [operator console](operator-console.md) page covers the audit viewer and
the other console pages. A console page from #576 and the matching Django admin
page use the same permission, service, and audit row for each action.
Do not run the Staging procedure or mutate Staging without separate explicit
authorization.
The [replacement #243 live-evidence record](../development/staging-operator-validation-243-execution-attempts.md)
records the current bounded Staging validation result and its four Case 9 live
limitations. The [#205 handoff](../development/staging-operator-validation-205.md)
is historical context for the retired-generation gap.

## Authority and inspection matrix

Every sensitive operation requires an authenticated staff user. `is_staff=True`
never authorizes or grants sensitive operations. `change_*`, `delete_*`, and
`view_*` are generic model permissions. Generic model permissions neither
substitute nor authorize sensitive operations, nor are they an additional
prerequisite for a sensitive operation. Generic model permissions never
substitute for or authorize sensitive operations. The listed operation
permission is independently sufficient for its action; it does not require
generic model permission. The Catch exception is intentional:
`catches.delete_catch` is Django's built-in model permission, preserved solely
as the explicit Catch correction authority. It is not a generic substitution
for other sensitive actions.

| Audit action | Target | Operation and inspection boundary |
| --- | --- | --- |
| `remove_catch` | `catches.catch` | `catches.delete_catch` is independently sufficient for this correction action; `catches.view_catch` or `catches.delete_catch` permits inspection. `catches.change_catch` is not required. |
| `revoke_catch_credential` | `conventions.fursuitcatchcredential` | `conventions.revoke_catch_credential` is independently sufficient for this action; `conventions.view_fursuitcatchcredential` or `conventions.revoke_catch_credential` permits inspection. `conventions.change_fursuitcatchcredential` and `conventions.delete_fursuitcatchcredential` are not required. |
| `terminate_catch_session` | `conventions.fursuitcatchsession` | `conventions.terminate_catch_session` is independently sufficient for this action; `conventions.view_fursuitcatchsession` or `conventions.terminate_catch_session` permits inspection. `conventions.change_fursuitcatchsession` and `conventions.delete_fursuitcatchsession` are not required. |
| `deactivate_fursuit_activation` | `conventions.fursuitactivation` | `conventions.deactivate_fursuit_activation` is independently sufficient for this action; `conventions.view_fursuitactivation` or `conventions.deactivate_fursuit_activation` permits inspection. `conventions.change_fursuitactivation` and `conventions.delete_fursuitactivation` are not required. |
| `remove_convention_enrollment` | `conventions.conventionenrollment` | `conventions.remove_convention_enrollment` is independently sufficient for this action; normal explicit `conventions.view_conventionenrollment` is required for inspection, but generic permission is not required before executing the action. `conventions.change_conventionenrollment` and `conventions.delete_conventionenrollment` are not required. |
| `set_profile_enabled` | `profiles.playerprofile` | `profiles.set_profile_enabled` is independently sufficient for this action; normal explicit `profiles.view_playerprofile` is required for inspection, but generic permission is not required before executing the action. `profiles.change_playerprofile` and `profiles.delete_playerprofile` are not required. |
| `set_fursuit_enabled` | `fursuits.fursuit` | `fursuits.set_fursuit_enabled` is independently sufficient for this action; normal explicit `fursuits.view_fursuit` is required for inspection, but generic permission is not required before executing the action. `fursuits.change_fursuit` and `fursuits.delete_fursuit` are not required. |
| `set_convention_playability` | `conventions.convention` | `conventions.set_convention_playability` is independently sufficient for this action; normal explicit `conventions.view_convention` is required for inspection, but generic permission is not required before executing the action. `conventions.change_convention` and `conventions.delete_convention` are not required. |
| `revoke_fursuit_tag` | `fursuits.fursuittag` | `fursuits.revoke_fursuit_tag` is independently sufficient for this action. `fursuits.view_fursuittag` or `fursuits.revoke_fursuit_tag` permits inspection. `fursuits.change_fursuittag` and `fursuits.delete_fursuittag` are not required. The admin never shows a tag token or payload, and revocation creates no replacement. |
| `invalidate_catch_request` | `catches.catchrequest` | `catches.invalidate_catch_request` is independently sufficient for this action. `catches.view_catchrequest` or `catches.invalidate_catch_request` permits inspection. Only a pending or declined request in an open review window can be invalidated. Any other target records `rejected`. No admin path approves, declines, restores, edits, or deletes a request (#507). |
| `set_feature_flag` | `feature_flags.featureflag` | `feature_flags.set_feature_flag` is independently sufficient for this action. `feature_flags.view_featureflag` or `feature_flags.set_feature_flag` permits inspection. Only migrations add or delete a flag. A save that keeps the same value records `rejected`. The audit row never holds the flag value (#549). |
| `close_report` | `reports.report` | `reports.close_report` is independently sufficient for this action. `reports.view_report` or `reports.close_report` permits inspection. Only an open report can be closed, with the resolution `action_taken` or `no_action`. A closed report, or a save with no resolution, records `rejected`. No admin path adds, edits, or deletes a report (#567). |

Normal `change_convention` still governs ordinary metadata corrections and
non-playable lifecycle changes; it does not cross the playability boundary.
Since #507, a move into `cancelled` from any status also crosses that
boundary. It requires `conventions.set_convention_playability` and records the
`set_convention_playability` action, because cancellation invalidates the
convention's open catch requests.

Since #549, a move into Active also needs a ready convention: a time zone and
an end date of today or later in that zone. A move that is not ready records
`rejected`. See [activation readiness](operator-console.md#activation-readiness).

`catches.view_catchblock` permits read-only inspection of owner blocks. No
operator action changes or removes a block.

Some actions also invalidate open catch requests (#507). Each records only its
one top-level audit row:

- `remove_convention_enrollment` invalidates the user's pending and declined
  requests at that convention, both as player and as suit owner.
- `deactivate_fursuit_activation` invalidates pending and declined requests on
  that suit at that convention.
- A move into `cancelled` invalidates every pending and declined request at
  that convention.

Invalidation acts only while the convention's review window is open.
Catch add/edit/bulk correction, credential replacement, session history edits,
activation/reactivation, enrollment creation/selection changes, playable
Convention creation/deletion, and other alternate gameplay-authority paths
remain unavailable.

## Normal Staging operator provisioning

The normal Staging operator is `is_staff=True`, `is_superuser=False`, and has
the exact explicit permissions in the matrix plus their listed inspection
permissions. The normal operator uses explicit permissions for every sensitive
operation. The named `TailTag Field Beta Operators` group is assignment
convenience only: authorization/admin checks use explicit permissions, never a
group-name check. Provisioning does not create or make a normal operator a
superuser.

Render Staging provisions the normal operator through one launcher. Run it from
the repository root in your own terminal:

```bash
uv --directory services/api run --locked --no-sync python ../../scripts/api_staging_render_ssh.py managed-create
```

[Operator commands over render ssh](../development/staging.md#operator-commands-over-render-ssh)
describes the launcher checks and results. The launcher accepts only the pinned
Render Staging service `tailtag-api-stg`. It rejects a wrong or different
target, a non-TTY, and a confirmation other than
`bootstrap Render Staging operator`. The
[replacement #243 execution record](../development/staging-operator-validation-243-execution-attempts.md)
documents the bounded operator evidence from the Railway era.

At the hidden, not echoed input prompts, enter the dedicated operator identifier,
password, and password confirmation. Never put an identifier, password, or
credential in a command argument or environment variable, and never retain one
in shell history, logs, chat, tickets, or committed evidence.

The command creates an unused dedicated identity, or rotates the password only
for an existing exact managed staff/non-superuser identity with the sole named
group and exact permission set. It fails closed for an ordinary player,
superuser, ambiguous account, group collision, unavailable permissions, or
database failure, without manually elevating an account. Do not run it
automatically during build, pre-deploy, startup, health check, or Gunicorn.

#504 added `fursuits.revoke_fursuit_tag` and `fursuits.view_fursuittag` to the
exact permission set. #507 added `catches.invalidate_catch_request`,
`catches.view_catchrequest`, and `catches.view_catchblock`. #549 added
`operator_audit.view_operatorauditevent`, `feature_flags.set_feature_flag`,
`feature_flags.view_featureflag`, and `catches.view_cleanuprun`. #567 added
`reports.view_report` and `reports.close_report`. An operator made before #567
holds the previous set. The operator inspector then reports
`FAIL_MANAGED_OPERATOR_UPGRADABLE`. In that state, the other managed and
emergency commands stop at their precondition. The upgrade path accepts only
the set from just before #567, which is the #549 set. Staging upgraded to the
#504 set on 2026-11-10. If Staging still holds the set from before #549, run
the #549 upgrade before the promotion that carries #567.

To upgrade, run the same launcher with `managed-upgrade` instead of
`managed-create`, after the promotion that carries #567:

```bash
uv --directory services/api run --locked --no-sync python ../../scripts/api_staging_render_ssh.py managed-upgrade
```

Enter the same confirmation phrase as for `managed-create`, the existing
operator identifier, and a new password twice. The command adds the missing permissions,
sets the new password, and prints `Staging operator reconciled and upgraded.`
The launcher then requires the inspector result `PASS`. Any other permission
set fails closed with `FAIL_MANAGED_OPERATOR_PERMISSION`.

## Emergency superuser

A superuser is the emergency-only break-glass path, not the normal operator
role. Django's normal superuser bypass permits the sensitive operation, and the
durable audit record labels every such attempt
`actor_class=emergency_superuser`. This runbook adds no justification field or
break-glass account-management workflow.

## Durable audit evidence

`OperatorAuditEvent` is the authoritative durable database audit record. Its
closed minimum audit record schema fields are stable event ID, action, actor
application/Django user ID, actor class, affected record type, affected record
ID, outcome, and timestamp. Operators inspect audit rows in the read-only
[audit viewer](operator-console.md#audit-viewer), or through approved database
or operator procedures. The viewer shows only these closed fields.

`succeeded` means the requested state transition committed with its audit row.
`denied` means an authenticated staff actor lacked the required permission.
`rejected` means an authorized actor requested an invalid current state or
domain-contract transition. `failed` means an unexpected failure occurred and
the requested transition did not commit. A lifecycle cascade records exactly one
top-level operator action, not separate operator intent for each consequence.

Django `LogEntry` is not authoritative, and structured application or platform
logs are not authoritative. OperatorAuditEvent audit records contain only the
closed allowed fields. They must not include secrets, credentials, tokens, Clerk
identifiers, provider identifiers, emails, QR payloads, private URLs, raw
request bodies, broad object snapshots, broad permission snapshots, broad group
snapshots, or exception detail.

Audit rows retain under normal application-data durability expectations: no
automatic V0 expiry applies, and retain them until a future documented retention
policy explicitly purges them. #204 may restore/reset disposable domain records,
but does not delete audit evidence. A catastrophic database failure can prevent
both the attempted work and a follow-up failure event; do not substitute log
retention for this database-backed contract.
