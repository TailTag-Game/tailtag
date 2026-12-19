"""The operator report queue and the audited close (#567 AC22 to AC26)."""

from __future__ import annotations

import datetime
from typing import Any

import pytest
from django.contrib.auth.models import Permission
from django.test import Client
from django.urls import reverse
from django.utils import timezone

from accounts.models import User
from operator_audit.models import (
    OperatorAction,
    OperatorActorClass,
    OperatorAuditEvent,
    OperatorAuditOutcome,
    OperatorTargetType,
)
from reports.models import (
    Report,
    ReportReason,
    ReportResolution,
    ReportStatus,
    ReportTarget,
)
from tests.authentication_support import create_test_user
from tests.fursuit_tag_test_support import create_preview_scenario

pytestmark = pytest.mark.django_db

LIST_URL = "admin:reports_report_changelist"
CHANGE_URL = "admin:reports_report_change"


@pytest.fixture(autouse=True)
def gate_on(settings: Any) -> None:
    settings.CATCH_REQUESTS_ENABLED = True


def _staff(*codenames: str) -> tuple[Client, User]:
    user = create_test_user()
    user.is_staff = True
    user.save(update_fields=["is_staff"])
    user.user_permissions.add(  # pyright: ignore[reportUnknownMemberType]
        *[
            Permission.objects.get(
                content_type__app_label=name.split(".")[0],
                codename=name.split(".")[1],
            )
            for name in codenames
        ]
    )
    client = Client()
    client.force_login(User.objects.get(pk=user.pk))
    return client, user


def _reports() -> tuple[Report, Report, Report]:
    """An old open suit report, a new open player report, and a closed one."""
    scenario = create_preview_scenario("console")
    now = timezone.now()
    common: dict[str, Any] = {"reporter": scenario.catcher, "reason": "other"}
    old_open = Report.objects.create(
        **common,
        target_type=ReportTarget.SUIT,
        fursuit=scenario.fursuit,
        snapshot="Old suit",
        note="Old note",
        created_at=now - datetime.timedelta(hours=2),
    )
    new_open = Report.objects.create(
        reporter=scenario.owner,
        reason=ReportReason.HARASSMENT,
        target_type=ReportTarget.PLAYER,
        player_profile=scenario.catcher_profile,
        snapshot="catcher (Catcher)",
        created_at=now - datetime.timedelta(hours=1),
    )
    closed = Report.objects.create(
        **common,
        target_type=ReportTarget.SUIT,
        fursuit=scenario.fursuit,
        snapshot="Closed suit",
        created_at=now,
        status=ReportStatus.CLOSED,
        resolution=ReportResolution.NO_ACTION,
        closed_at=now,
        closed_by=create_test_user(),
    )
    return old_open, new_open, closed


def _close(client: Client, report: Report, resolution: str) -> Any:
    return client.post(
        reverse(CHANGE_URL, args=(report.pk,)), {"close_with": resolution}
    )


def _events(report: Report) -> list[tuple[str, str, str, str]]:
    return [
        (event.action, event.actor_class, event.affected_record_type, event.outcome)
        for event in OperatorAuditEvent.objects.filter(
            affected_record_id=report.pk
        ).order_by("occurred_at")
    ]


def test_the_queue_lists_open_reports_first_and_allows_no_add_or_delete() -> None:
    """AC22: the order, the row values, and no add, delete, or close for viewers."""
    old_open, new_open, closed = _reports()
    viewer, _ = _staff("reports.view_report")
    stranger, _ = _staff()

    listed = viewer.get(reverse(LIST_URL))
    blocked = [
        viewer.get(reverse("admin:reports_report_add")).status_code,
        viewer.post(
            reverse("admin:reports_report_delete", args=(old_open.pk,)),
            {"post": "yes"},
        ).status_code,
        _close(viewer, old_open, ReportResolution.ACTION_TAKEN).status_code,
        stranger.get(reverse(LIST_URL)).status_code,
    ]

    assert listed.status_code == 200
    rows = list(listed.context["cl"].result_list)
    assert [row.pk for row in rows] == [new_open.pk, old_open.pk, closed.pk]
    html = listed.content.decode()
    for text in (
        "Old suit",
        "Old note",
        reverse("admin:fursuits_fursuit_change", args=(old_open.fursuit_id,)),
        reverse(
            "admin:profiles_playerprofile_change", args=(new_open.player_profile_id,)
        ),
    ):
        assert text in html, text
    assert set(blocked) == {403}
    assert Report.objects.count() == 3
    assert Report.objects.get(pk=old_open.pk).status == ReportStatus.OPEN


def test_an_operator_closes_an_open_report_once() -> None:
    """AC23: close saves the operator and time, and a second close is rejected."""
    old_open, _, _ = _reports()
    operator, operator_user = _staff("reports.close_report")
    resolution = ReportResolution.ACTION_TAKEN

    first = _close(operator, old_open, resolution)
    second = _close(operator, old_open, ReportResolution.NO_ACTION)

    report = Report.objects.get(pk=old_open.pk)
    assert first.status_code == 302
    assert second.status_code in {200, 302, 403}
    assert (report.status, report.resolution, report.closed_by_id) == (
        ReportStatus.CLOSED,
        resolution,
        operator_user.pk,
    )
    assert report.closed_at is not None
    audit = (
        OperatorAction.CLOSE_REPORT,
        OperatorActorClass.OPERATOR,
        OperatorTargetType.REPORT,
    )
    assert sorted(_events(report)) == sorted(
        [
            (*audit, OperatorAuditOutcome.SUCCEEDED),
            (*audit, OperatorAuditOutcome.REJECTED),
        ]
    )


def test_staff_without_the_close_permission_is_denied_and_audited() -> None:
    """AC23: a viewer's close attempt records denied and changes nothing."""
    old_open, _, _ = _reports()
    viewer, _ = _staff("reports.view_report")

    response = _close(viewer, old_open, ReportResolution.ACTION_TAKEN)

    assert response.status_code == 403
    assert Report.objects.get(pk=old_open.pk).status == ReportStatus.OPEN
    assert [event[3] for event in _events(old_open)] == [OperatorAuditOutcome.DENIED]


def test_the_overview_counts_open_reports() -> None:
    """AC26: the open count, without the closed report."""
    _reports()
    viewer, _ = _staff("reports.view_report")

    response = viewer.get("/admin/")

    assert response.status_code == 200
    assert response.context["overview"].open_reports == 2
