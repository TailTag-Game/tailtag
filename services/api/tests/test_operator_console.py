"""Operator console branding and overview (#549).

The criteria live in .refinement/549.md.
"""

from __future__ import annotations

import datetime
import zoneinfo
from typing import Any, Protocol, cast
from unittest.mock import patch

import pytest
from django.contrib import admin
from django.contrib.auth.models import Permission
from django.test import Client
from django.urls import reverse
from django.utils import timezone

from accounts.admin import OperatorAdminAuthenticationForm
from accounts.management.commands.bootstrap_staging_operator import (
    EXPECTED_PERMISSION_NAMES,
)
from accounts.models import User
from catches.models import Catch, CatchRequest, CatchRequestState, CleanupRun
from conventions.models import (
    Convention,
    ConventionEnrollment,
    ConventionStatus,
    FursuitActivation,
)
from conventions.review_deadline import apply_review_schedule, database_now
from feature_flags.models import FeatureFlag
from fursuits.models import Fursuit
from notifications.models import WorkerStatus
from operator_audit.models import (
    OperatorAction,
    OperatorActorClass,
    OperatorAuditEvent,
    OperatorAuditOutcome,
    OperatorTargetType,
)
from operator_console.site import TailTagAdminSite
from player_events.models import PlayerEventKind
from profiles.models import PlayerProfile
from tests.fursuit_tag_test_support import (
    create_convention,
    create_player,
    create_preview_scenario,
    create_suit,
)
from tests.notification_worker_test_support import add_event, turn_switch

pytestmark = pytest.mark.django_db

INDEX = "/admin/"
LOGIN = "/admin/login/"
SHA = "0123456789abcdef0123456789abcdef01234567"


@pytest.fixture(autouse=True)
def gate_on(settings: Any) -> None:
    settings.CATCH_REQUESTS_ENABLED = True


class _PermissionManager(Protocol):
    def add(self, *permissions: Permission) -> None: ...


class _UserWithPermissions(Protocol):
    user_permissions: _PermissionManager


def _staff(*permissions: str) -> User:
    user, _ = create_player(f"staff_{len(permissions)}_{User.objects.count()}")
    user.is_staff = True
    user.save(update_fields=["is_staff"])
    cast(_UserWithPermissions, user).user_permissions.add(
        *[
            Permission.objects.get(
                content_type__app_label=name.split(".")[0],
                codename=name.split(".")[1],
            )
            for name in permissions
        ]
    )
    return User.objects.get(pk=user.pk)


def _superuser() -> User:
    return User.objects.create_superuser("console_owner", password="safe-local-pw-1")


def _client(user: User) -> Client:
    client = Client()
    client.force_login(user)
    return client


def test_console_is_the_default_site_and_keeps_every_model_and_the_login_form() -> None:
    """AC1, AC2."""
    registry = cast(dict[type[Any], Any], cast(Any, admin.site)._registry)

    assert isinstance(admin.site, TailTagAdminSite)
    assert admin.site.login_form is OperatorAdminAuthenticationForm
    assert {
        User,
        Convention,
        ConventionEnrollment,
        FursuitActivation,
        Fursuit,
        PlayerProfile,
        Catch,
        CatchRequest,
    } <= set(registry)


@pytest.mark.parametrize(
    ("identity", "label", "tone", "commit"),
    [
        (
            {"source_sha": SHA, "deployment_id": None, "environment": "development"},
            "Development",
            "development",
            SHA[:12],
        ),
        (
            {"source_sha": SHA, "deployment_id": None, "environment": "staging"},
            "Staging",
            "staging",
            SHA[:12],
        ),
        (
            {"source_sha": None, "deployment_id": None, "environment": None},
            "Local",
            "unknown",
            "unknown",
        ),
        (ValueError("staging identity incomplete"), "unknown", "unknown", "unknown"),
    ],
)
def test_every_page_and_the_login_page_show_the_header_and_environment_badge(
    identity: dict[str, str | None] | Exception,
    label: str,
    tone: str,
    commit: str,
) -> None:
    """AC3 to AC7, #576 AC4: the badge follows the build identity on every page."""
    target = "config.build_identity.get_identity"
    patcher = (
        patch(target, side_effect=identity)
        if isinstance(identity, Exception)
        else patch(target, return_value=identity)
    )
    with patcher:
        login = Client().get(LOGIN)
        client = _client(_superuser())
        page = client.get(reverse("admin:conventions_convention_changelist"))
        console = client.get(INDEX)

    for response in (login, page, console):
        html = response.content.decode()
        assert response.status_code == 200
        assert "TailTag Operator Console" in html
        assert (
            f'tailtag-environment--{tone}" data-testid="console-environment">'
            f"{label}</span>"
        ) in html
        assert f'data-testid="console-commit">{commit}</span>' in html
        assert SHA not in html


def _render_overview(user: User) -> tuple[str, Any]:
    response = _client(user).get(INDEX)
    assert response.status_code == 200
    return response.content.decode(), response.context["overview"]


def test_overview_counts_active_conventions_open_window_requests_and_enabled_totals() -> (
    None
):
    """AC8 to AC12, AC15."""
    scenario = create_preview_scenario("overview")
    left, _ = create_player("overview_left")
    ConventionEnrollment.objects.create(
        user=left, convention=scenario.convention, is_active=False
    )
    now = timezone.now()
    for player, state in (
        (scenario.catcher, CatchRequestState.PENDING),
        (left, CatchRequestState.PENDING),
        (scenario.catcher, CatchRequestState.APPROVED),
    ):
        CatchRequest.objects.create(
            player=player,
            fursuit=scenario.fursuit,
            convention=scenario.convention,
            activation=scenario.activation,
            catch_session=scenario.session,
            state=state,
            requested_at=now,
            **({"approved_at": now} if state == CatchRequestState.APPROVED else {}),
        )
    no_zone = create_convention("overview_no_zone", window_open=None)
    create_convention("overview_draft", status=ConventionStatus.DRAFT)
    create_player("overview_disabled", enabled=False)
    create_suit(scenario.owner, enabled=False)
    owner = _superuser()

    html, overview = _render_overview(owner)
    Convention.objects.filter(pk=scenario.convention.pk).update(
        review_deadline_at=timezone.now() - datetime.timedelta(seconds=1)
    )
    _, after_deadline = _render_overview(owner)

    rows = {row.name: row for row in overview.conventions}
    assert set(rows) == {scenario.convention.name, no_zone.name}
    open_row = rows[scenario.convention.name]
    assert (
        open_row.enrolled_players,
        open_row.active_activations,
        open_row.pending_requests,
        open_row.time_zone,
    ) == (3, 1, 2, "America/New_York")
    assert rows[no_zone.name].time_zone is None
    assert html.count('data-testid="missing-time-zone"') == 1
    assert (overview.enabled_profiles, overview.enabled_fursuits) == (3, 1)
    assert 'id="tailtag-overview"' in html
    after = {row.name: row for row in after_deadline.conventions}
    assert after[scenario.convention.name].pending_requests == 0
    for private in (
        scenario.owner.clerk_user_id,
        scenario.catcher.clerk_user_id,
        scenario.fursuit.name,
        scenario.payload,
    ):
        assert private not in html


def test_overview_shows_the_latest_cleanup_run_or_says_none_is_recorded() -> None:
    """AC13."""
    owner = _superuser()
    empty_html, empty = _render_overview(owner)
    started = timezone.now() - datetime.timedelta(hours=2)
    CleanupRun.objects.create(
        started_at=started,
        finished_at=started + datetime.timedelta(minutes=1),
        outcome="failed",
        failed_conventions=1,
    )
    latest = CleanupRun.objects.create(
        started_at=started + datetime.timedelta(hours=1),
        finished_at=started + datetime.timedelta(hours=1, minutes=1),
        outcome="succeeded",
        deleted_requests=4,
        deleted_blocks=2,
    )

    html, overview = _render_overview(owner)

    assert empty.cleanup.run is None
    assert "No cleanup run recorded" in empty_html
    assert overview.cleanup.run == latest
    outcome = html.split('data-testid="cleanup-outcome">')[1].split("</dd>")[0]
    assert "Succeeded" in outcome


_NEVER_RAN = "No notification worker has run in this environment"
_STOPPED = "The notification worker has not run for more than 2 minutes"
_SLOW = "An event has waited more than 5 minutes for its alert"


@pytest.mark.parametrize(
    ("on", "last_run", "waited", "problem"),
    [
        (False, None, None, None),
        (False, 600, 600, None),
        (True, None, None, _NEVER_RAN),
        (True, 110, None, None),
        (True, 130, None, _STOPPED),
        (True, 5, 290, None),
        (True, 5, 310, _SLOW),
        # It is too old for an alert, so nobody waits for it.
        (True, 5, 3_700, None),
    ],
)
def test_the_overview_shows_a_notification_worker_that_stopped(
    *, on: bool, last_run: int | None, waited: int | None, problem: str | None
) -> None:
    """#689 AC33a: only an environment with the switch on needs attention."""
    turn_switch(on=on, ago=datetime.timedelta(hours=2))
    now = timezone.now()
    if last_run is not None:
        WorkerStatus.objects.create(
            last_run_at=now - datetime.timedelta(seconds=last_run)
        )
    if waited is not None:
        scenario = create_preview_scenario("overview_worker")
        at = now - datetime.timedelta(seconds=waited)
        add_event(scenario, PlayerEventKind.CATCH_APPROVED, visible_at=at)

    html, overview = _render_overview(_staff("feature_flags.view_featureflag"))

    assert overview.alert_problem == problem
    assert overview.needs_attention is (problem is not None)
    assert ("Needs attention" in html) is (problem is not None)
    assert (problem or "Notification worker") in html
    card = html.split('data-testid="alerts"')[1].split("</section>")[0]
    assert ("<dd>On</dd>" in card) is on
    assert ("No run recorded" in card) is (last_run is None)
    assert ("minutes" in card) is (on and waited is not None and waited < 3_600)


VALUE_LABELS = (
    "Enrolled players",
    "Active suits",
    "Pending requests",
    "Enabled player profiles",
    "Enabled fursuits",
    "Latest cleanup run",
    "Open reports",
    "Notification worker",
)


@pytest.mark.parametrize(
    ("permissions", "visible"),
    [
        ((), ()),
        # The managed Staging operator sees every value (#549 G1).
        (
            tuple(sorted(EXPECTED_PERMISSION_NAMES)),
            ("Active conventions", "Totals", *VALUE_LABELS),
        ),
        (
            ("conventions.view_convention", "conventions.view_conventionenrollment"),
            ("Active conventions", "Enrolled players"),
        ),
        (
            ("conventions.view_convention", "conventions.view_fursuitactivation"),
            ("Active conventions", "Active suits"),
        ),
        (
            ("conventions.view_convention", "catches.view_catchrequest"),
            ("Active conventions", "Pending requests"),
        ),
        (("profiles.view_playerprofile",), ("Totals", "Enabled player profiles")),
        (("fursuits.view_fursuit",), ("Totals", "Enabled fursuits")),
        (("catches.view_cleanuprun",), ("Latest cleanup run",)),
        (("reports.view_report",), ("Open reports",)),
        (("feature_flags.view_featureflag",), ("Notification worker",)),
    ],
)
def test_each_overview_value_needs_its_own_view_permission(
    permissions: tuple[str, ...], visible: tuple[str, ...]
) -> None:
    """AC14: each permission shows exactly its own value."""
    create_preview_scenario("overview_permissions")

    html, _ = _render_overview(_staff(*permissions))

    for text in ("Active conventions", "Totals", *VALUE_LABELS):
        assert (text in html) == (text in visible), text


def _guard_convention(
    status: str, *, time_zone: str | None, end_date: datetime.date
) -> Convention:
    convention = Convention(
        name=f"Guard {status} {time_zone} {end_date}",
        status=status,
        start_date=end_date - datetime.timedelta(days=3),
    )
    apply_review_schedule(convention, end_date=end_date, time_zone=time_zone)
    convention.save()
    return convention


def _guard_post(convention: Convention, **changes: str) -> dict[str, str]:
    return {
        "name": convention.name,
        "status": ConventionStatus.ACTIVE,
        "start_date": convention.start_date.isoformat(),
        "end_date": convention.end_date.isoformat(),
        "time_zone": convention.time_zone or "",
        **changes,
    }


def _zone_today(time_zone: str) -> datetime.date:
    return database_now().astimezone(zoneinfo.ZoneInfo(time_zone)).date()


FUTURE_END = datetime.date(2036, 6, 5)


@pytest.mark.parametrize(
    ("status", "time_zone", "end_date", "blocker"),
    [
        (ConventionStatus.PAUSED, None, FUTURE_END, "Time zone not set"),
        (
            ConventionStatus.COMPLETED,
            "America/New_York",
            datetime.date(2026, 7, 5),
            "End date has passed in the convention&#x27;s time zone",
        ),
    ],
)
def test_a_move_into_active_is_blocked_until_the_convention_is_ready(
    status: str, time_zone: str | None, end_date: datetime.date, blocker: str
) -> None:
    """AC20 to AC23, AC25."""
    convention = _guard_convention(status, time_zone=time_zone, end_date=end_date)
    owner = _superuser()
    client = _client(owner)
    url = reverse("admin:conventions_convention_change", args=(convention.pk,))

    page = client.get(url).content.decode()
    response = client.post(url, _guard_post(convention))

    convention.refresh_from_db()
    assert blocker in page
    assert response.status_code == 403
    assert convention.status == status
    assert list(
        OperatorAuditEvent.objects.values_list(
            "action", "outcome", "affected_record_id"
        )
    ) == [
        (
            OperatorAction.SET_CONVENTION_PLAYABILITY,
            OperatorAuditOutcome.REJECTED,
            convention.pk,
        )
    ]


def test_a_ready_convention_becomes_active_and_shows_ready() -> None:
    """AC21 boundary, AC25: an end date of today in the zone is still ready."""
    time_zone = "Pacific/Kiritimati"
    convention = _guard_convention(
        ConventionStatus.DRAFT, time_zone=time_zone, end_date=_zone_today(time_zone)
    )
    client = _client(_superuser())
    url = reverse("admin:conventions_convention_change", args=(convention.pk,))

    page = client.get(url).content.decode()
    response = client.post(url, _guard_post(convention))

    convention.refresh_from_db()
    assert "Ready" in page
    assert response.status_code == 302
    assert convention.status == ConventionStatus.ACTIVE
    assert OperatorAuditEvent.objects.get().outcome == OperatorAuditOutcome.SUCCEEDED


def test_console_dates_show_and_accept_mm_dd_yyyy() -> None:
    """Owner request (11-28-2026): plain dates use the US format MM-DD-YYYY."""
    convention = _guard_convention(
        ConventionStatus.DRAFT, time_zone="America/Chicago", end_date=FUTURE_END
    )
    client = _client(_superuser())
    url = reverse("admin:conventions_convention_change", args=(convention.pk,))

    page = client.get(url).content.decode()
    response = client.post(
        url,
        _guard_post(convention, status=ConventionStatus.DRAFT, end_date="06-07-2036"),
    )

    convention.refresh_from_db()
    assert 'value="06-05-2036"' in page
    assert response.status_code == 302
    assert convention.end_date == datetime.date(2036, 6, 7)


def test_a_zone_submitted_with_the_activation_satisfies_the_guard() -> None:
    """AC20: the submitted time zone counts, not only the saved one."""
    convention = _guard_convention(
        ConventionStatus.DRAFT, time_zone=None, end_date=FUTURE_END
    )
    client = _client(_superuser())
    url = reverse("admin:conventions_convention_change", args=(convention.pk,))

    response = client.post(url, _guard_post(convention, time_zone="Europe/Berlin"))

    convention.refresh_from_db()
    assert response.status_code == 302
    assert (convention.status, convention.time_zone) == (
        ConventionStatus.ACTIVE,
        "Europe/Berlin",
    )


def test_the_locked_save_rechecks_readiness_after_the_form_check() -> None:
    """Review finding: readiness is decided again on the locked row.

    The form check passes, as if the operator saved just before local
    midnight. The locked save then reads a fresh clock and refuses the move.
    """
    convention = _guard_convention(
        ConventionStatus.DRAFT,
        time_zone="America/New_York",
        end_date=datetime.date(2026, 7, 5),
    )
    client = _client(_superuser())
    url = reverse("admin:conventions_convention_change", args=(convention.pk,))

    with patch("conventions.admin.activation_blockers", return_value=[]):
        response = client.post(url, _guard_post(convention))

    convention.refresh_from_db()
    assert response.status_code == 403
    assert convention.status == ConventionStatus.DRAFT
    assert OperatorAuditEvent.objects.get().outcome == OperatorAuditOutcome.REJECTED


def test_an_existing_active_convention_without_a_zone_stays_editable() -> None:
    """AC26."""
    convention = _guard_convention(
        ConventionStatus.ACTIVE, time_zone=None, end_date=datetime.date(2026, 7, 5)
    )
    client = _client(_superuser())
    url = reverse("admin:conventions_convention_change", args=(convention.pk,))

    response = client.post(url, _guard_post(convention, name="Renamed active"))

    convention.refresh_from_db()
    assert response.status_code == 302
    assert (convention.name, convention.status) == (
        "Renamed active",
        ConventionStatus.ACTIVE,
    )
    assert not OperatorAuditEvent.objects.exists()


def _audit_row(
    actor: User, outcome: OperatorAuditOutcome = OperatorAuditOutcome.SUCCEEDED
) -> Any:
    return OperatorAuditEvent.objects.create(
        action=OperatorAction.SET_PROFILE_ENABLED,
        actor=actor,
        actor_class=OperatorActorClass.OPERATOR,
        affected_record_type=OperatorTargetType.PLAYER_PROFILE,
        affected_record_id=4242,
        outcome=outcome,
    )


AUDIT_LIST = "admin:operator_audit_operatorauditevent_changelist"


def test_audit_viewer_lists_closed_fields_newest_first_without_identifiers() -> None:
    """AC27 to AC30."""
    actor = _staff("profiles.set_profile_enabled")
    older = _audit_row(actor, OperatorAuditOutcome.REJECTED)
    newer = _audit_row(actor)
    # Fixed timestamps keep both rows in one year whatever the clock says.
    newer_at = datetime.datetime(2025, 6, 15, 12, 0, tzinfo=datetime.UTC)
    OperatorAuditEvent.objects.filter(pk=newer.pk).update(occurred_at=newer_at)
    OperatorAuditEvent.objects.filter(pk=older.pk).update(
        occurred_at=newer_at - datetime.timedelta(hours=1)
    )
    client = _client(_superuser())

    listing = client.get(reverse(AUDIT_LIST))
    html = listing.content.decode()
    filtered = client.get(reverse(AUDIT_LIST), {"outcome__exact": "rejected"})
    this_year = client.get(reverse(AUDIT_LIST), {"occurred_at__year": "2025"})
    other_year = client.get(reverse(AUDIT_LIST), {"occurred_at__year": "2001"})

    assert list(listing.context["cl"].result_list) == [newer, older]
    assert html.count(f"TailTag user {actor.pk}") == 2
    assert actor.clerk_user_id not in html
    assert 'id="searchbar"' not in html
    assert 'name="action"' not in html
    assert "4242</a>" not in html and "4242" in html
    for heading in ("By action", "By outcome", "By actor class"):
        assert heading in html
    assert list(filtered.context["cl"].result_list) == [older]
    assert len(this_year.context["cl"].result_list) == 2
    assert list(other_year.context["cl"].result_list) == []


def test_audit_viewer_is_read_only_for_every_user_including_superusers() -> None:
    """AC31, AC32."""
    row = _audit_row(_staff())
    client = _client(_superuser())
    change = reverse("admin:operator_audit_operatorauditevent_change", args=(row.pk,))
    delete = reverse("admin:operator_audit_operatorauditevent_delete", args=(row.pk,))

    detail = client.get(change)
    responses = [
        client.post(change, {"outcome": "failed"}).status_code,
        client.post(delete, {"post": "yes"}).status_code,
        client.get(reverse("admin:operator_audit_operatorauditevent_add")).status_code,
    ]

    row.refresh_from_db()
    assert detail.status_code == 200
    assert 'name="outcome"' not in detail.content.decode()
    assert responses == [403, 403, 403]
    assert (row.outcome, OperatorAuditEvent.objects.count()) == ("succeeded", 1)


@pytest.mark.parametrize(
    ("permissions", "status"),
    [((), 403), (("operator_audit.view_operatorauditevent",), 200)],
)
def test_audit_viewer_needs_its_view_permission(
    permissions: tuple[str, ...], status: int
) -> None:
    """AC33."""
    assert _client(_staff(*permissions)).get(reverse(AUDIT_LIST)).status_code == status


def _passkeys_flag() -> FeatureFlag:
    return FeatureFlag.objects.get(key="passkeys_enabled")


def _flag_url(flag: FeatureFlag) -> str:
    return reverse("admin:feature_flags_featureflag_change", args=(flag.pk,))


def test_the_passkeys_flag_is_seeded_off_and_flags_cannot_be_added_or_deleted() -> None:
    """AC34 to AC36."""
    flag = _passkeys_flag()
    client = _client(_superuser())
    assert flag.enabled is False

    page = client.get(_flag_url(flag)).content.decode()
    add = client.get(reverse("admin:feature_flags_featureflag_add"))
    delete = client.post(
        reverse("admin:feature_flags_featureflag_delete", args=(flag.pk,)),
        {"post": "yes"},
    )
    renamed = client.post(_flag_url(flag), {"key": "renamed", "enabled": "on"})

    flag.refresh_from_db()
    assert (flag.key, FeatureFlag.objects.count()) == ("passkeys_enabled", 3)
    assert 'name="enabled"' in page and 'name="key"' not in page
    assert (add.status_code, delete.status_code, renamed.status_code) == (403, 403, 302)
    assert flag.enabled is True


def _flag_events() -> list[tuple[str, str, str, str, int]]:
    return list(
        OperatorAuditEvent.objects.order_by("occurred_at", "id").values_list(
            "action",
            "actor_class",
            "outcome",
            "affected_record_type",
            "affected_record_id",
        )
    )


def test_a_flag_change_is_a_sensitive_audited_attempt() -> None:
    """AC37 to AC39: succeeded, same-value rejected, and missing permission denied."""
    flag = _passkeys_flag()
    operator = _staff("feature_flags.set_feature_flag")
    viewer = _staff("feature_flags.view_featureflag")
    url = _flag_url(flag)
    target = (OperatorTargetType.FEATURE_FLAG, flag.pk)

    viewer_page = _client(viewer).get(url)
    denied = _client(viewer).post(url, {"enabled": "on"})
    turned_on = _client(operator).post(url, {"enabled": "on"})
    repeated = _client(operator).post(url, {"enabled": "on"})

    flag.refresh_from_db()
    assert viewer_page.status_code == 200
    assert (denied.status_code, turned_on.status_code, repeated.status_code) == (
        403,
        302,
        403,
    )
    assert flag.enabled is True
    assert _flag_events() == [
        (OperatorAction.SET_FEATURE_FLAG, "unauthorized_actor", "denied", *target),
        (OperatorAction.SET_FEATURE_FLAG, "operator", "succeeded", *target),
        (OperatorAction.SET_FEATURE_FLAG, "operator", "rejected", *target),
    ]
    assert {field.name for field in OperatorAuditEvent._meta.get_fields()} == {
        "id",
        "action",
        "actor",
        "actor_class",
        "affected_record_type",
        "affected_record_id",
        "outcome",
        "occurred_at",
    }


def test_flag_inspection_needs_a_flag_permission() -> None:
    """AC40."""
    assert _client(_staff()).get(_flag_url(_passkeys_flag())).status_code == 403
