# Build the operator dashboard inside Django admin

**Status:** accepted (12-23-2026)

**Related issues:** [#576](https://github.com/TailTag-Game/tailtag/issues/576) (this decision and its approved criteria), [#549](https://github.com/TailTag-Game/tailtag/issues/549) (the current operator console), [#567](https://github.com/TailTag-Game/tailtag/issues/567) (player reports)

This ADR builds on [ADR 0001](0001-use-django-and-drf-for-backend.md) and [ADR 0005](0005-use-modular-monolith-for-v0.md). Both stay in force.

Terms used here:

- A console page is a new custom page for operators.
- An old admin page is a page that Django admin builds for one record type.
- A sensitive action is one of the 12 actions in `OperatorAction`, for example disabling a suit.
- The coordinator is `run_sensitive_admin_attempt`. It authorizes one sensitive action and writes its audit row.

## Context and constraints

Operators run conventions through the [operator console](../operations/operator-console.md), which is a branded Django admin site. It works, but it has one page for each database table. A common task crosses many pages. For example, an operator who acts on a report opens the report, then the suit, and then the report again.

The owner raised this during the V0 dry run. #576 asks for task-based pages and for a decision on how to build them.

Facts that shape the decision:

- Operators sign in with a local password and a Django session. The API accepts only Clerk bearer tokens ([`authentication/drf.py`](../../services/api/authentication/drf.py)), so an operator session cannot call it.
- The coordinator takes a Django request and returns a Django response ([`operator_audit/admin_actions.py`](../../services/api/operator_audit/admin_actions.py)). Each domain change already lives in a service function outside the admin classes.
- The repository has no Node toolchain. The production image installs Python packages only and serves static files with WhiteNoise.
- The API runs on 0.5 CPU in each environment, and it reached that limit in a load run ([#499](https://github.com/TailTag-Game/tailtag/issues/499)).
- The owner is the only operator in V0.

Constraints:

- Every permission and business rule stays on the server.
- The permissions, the sensitive actions, and the audit contract do not change.
- Every task works at widths from 360 px.

## Decision

Build the console pages as server-rendered Django views on the existing `TailTagAdminSite`, under `/admin/`.

| Topic | Decision |
| --- | --- |
| Routing | `TailTagAdminSite.get_urls()` adds the console pages before the built-in admin URLs. Each view uses `admin_view()`, which checks for a staff session and stops caching. |
| Home page | `/admin/` shows the new overview. The old app list moves to an "All records" page. |
| Sign-in | The current login form and session stay the same. |
| Permissions | A console page uses the same permission checks as the matching old admin page. |
| Sensitive actions | A console page sends a POST through the coordinator to the existing service function. No page changes domain data in another way. |
| Convention edits | A create or an ordinary edit uses the same form rules and service as today, and writes a Django `LogEntry`. |
| Old admin pages | They keep their URLs, permissions, actions, and audit behavior, as a fallback. |
| Frontend | Django templates, one first-party stylesheet, and small first-party scripts. There is no Node build, and no script, style, or font loads from another host. |
| Colors | The stylesheet copies its color values from the [design tokens](../design/README.md). A test fails if the values differ. |

The console pages add no API endpoint, so the OpenAPI schema does not change. They add no database table or permission.

## Alternatives considered

| Option | Why not |
| --- | --- |
| A separate web app on new staff API endpoints | It needs a second way to sign in, a staff API, and a new path through the coordinator. It also adds the first Node toolchain and one more thing to deploy. One operator does not justify that cost. |
| An admin theme package, `django-unfold` | It supports Django 6.0, but its default pages keep one page for each table. Each admin class must also move to its base class, which adds a dependency to every sensitive path. |
| New templates on the old admin pages | It is the smallest change. The pages still follow tables, so a report or a convention still needs many pages. |
| Read-only old admin pages after each move | It leaves one write path. The owner chose a full fallback instead. |

## Consequences and risks

- Operators get task pages with no new sign-in, service, or vendor.
- Two pages can start the same sensitive action. Both use the same service and coordinator, so the rules and the audit row stay the same. The page code and its tests exist twice.
- A new sensitive action needs a control on a console page and on an old admin page. If only one gets it, the two drift apart.
- The coordinator allows one sensitive action for each request. A page that offers two actions, such as "Disable suit" and "Close report", needs two controls.
- The coordinator raises the same error for a refused action and a missing permission. The console page must tell them apart, because only a refused action returns to the page.
- The pages reload in full after each action. Live updates need a new decision.
- The pages share CPU with the player API. Lists show at most 50 rows, and no page refreshes itself.
- An admin outage and an API outage stay linked, because one service runs both.

## Validation and rollback

- Validation: the first child task of #576 ships the page shell, the overview, and the convention pages. Tests cover each permission, each audit outcome, and the query count. The owner then checks the pages on Development.
- Rollback: revert the pull request for that child task. The old admin pages still do every task, and no data needs a migration.

Review this decision if one of these becomes true:

- Convention staff need their own accounts or access to one convention only.
- Operators need live updates or offline use.
- Another TailTag web app creates a shared frontend toolchain.

A separate web app then needs a new ADR. It can reuse the service functions, but it needs its own sign-in and its own path to the coordinator.
