"""Operator console shell and convention pages (#576 AC3 to AC17, AC29 to AC39).

The criteria live in the #576 refinement. The Django admin pages keep their
own tests, because they stay as a fallback.
"""

from __future__ import annotations

import datetime
import json
import re
from pathlib import Path
from typing import Any, Protocol, cast
from unittest.mock import patch

import pytest
from django.contrib.admin.models import LogEntry
from django.contrib.auth.models import Permission
from django.contrib.messages import get_messages
from django.db import connection
from django.http import HttpResponse
from django.test import Client
from django.test.utils import CaptureQueriesContext
from django.urls import reverse
from django.utils import timezone

from accounts.management.commands.bootstrap_staging_operator import (
    EXPECTED_PERMISSION_NAMES,
)
from accounts.models import User
from conventions.models import (
    Convention,
    ConventionEnrollment,
    ConventionStatus,
    FursuitActivation,
)
from conventions.review_deadline import apply_review_schedule
from operator_audit import services as audit_services
from operator_audit.models import (
    OperatorAction,
    OperatorActorClass,
    OperatorAuditEvent,
    OperatorAuditOutcome,
    OperatorTargetType,
)
from operator_console.conventions import ConventionPages
from tests.fursuit_activation_test_support import create_activation_row
from tests.fursuit_tag_test_support import (
    PreviewScenario,
    create_convention,
    create_player,
    create_preview_scenario,
    create_suit,
)

pytestmark = pytest.mark.django_db

REPOSITORY_ROOT = Path(__file__).resolve().parents[3]
STATIC = REPOSITORY_ROOT / "services/api/operator_console/static/operator_console"
VIEW = "conventions.view_convention"
CHANGE = "conventions.change_convention"
ADD = "conventions.add_convention"
CONTROL = "conventions.set_convention_playability"
REMOVE = "conventions.remove_convention_enrollment"
DEACTIVATE = "conventions.deactivate_fursuit_activation"
HISTORY = "operator_audit.view_operatorauditevent"
MISSING_ID = 987654321
FUTURE = datetime.date(2036, 6, 5)


@pytest.fixture(autouse=True)
def gate_on(settings: Any) -> None:
    settings.CATCH_REQUESTS_ENABLED = True


class _PermissionManager(Protocol):
    def add(self, *permissions: Permission) -> None: ...


class _UserWithPermissions(Protocol):
    user_permissions: _PermissionManager


def _staff(*permissions: str) -> Client:
    user, _ = create_player(f"console_staff_{User.objects.count()}")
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
    client = Client()
    client.force_login(User.objects.get(pk=user.pk))
    return client


def _managed() -> Client:
    return _staff(*sorted(EXPECTED_PERMISSION_NAMES))


def _superuser() -> Client:
    client = Client()
    client.force_login(
        User.objects.create_superuser("console_owner", password="safe-local-pw-1")
    )
    return client


def _convention(
    status: str = ConventionStatus.ACTIVE,
    *,
    name: str = "Frostfur Weekend",
    time_zone: str | None = "America/Chicago",
    end_date: datetime.date = FUTURE,
) -> Convention:
    convention = Convention(
        name=name, status=status, start_date=end_date - datetime.timedelta(days=3)
    )
    apply_review_schedule(convention, end_date=end_date, time_zone=time_zone)
    convention.save()
    return convention


def _url(name: str, *args: object) -> str:
    return reverse(f"admin:console_{name}", args=args)


def _status_url(convention: Convention, status: str) -> str:
    return _url("convention_status", convention.pk, status)


def _html(response: Any) -> str:
    return cast(HttpResponse, response).content.decode()


def _messages(response: Any) -> list[str]:
    return [str(message) for message in get_messages(response.wsgi_request)]


def _events() -> list[tuple[str, str, str, str, int]]:
    return list(
        OperatorAuditEvent.objects.order_by("occurred_at", "id").values_list(
            "action",
            "actor_class",
            "outcome",
            "affected_record_type",
            "affected_record_id",
        )
    )


def _status_event(
    convention_id: int,
    outcome: str,
    actor: str = OperatorActorClass.OPERATOR,
) -> tuple[str, str, str, str, int]:
    return (
        OperatorAction.SET_CONVENTION_PLAYABILITY,
        actor,
        outcome,
        OperatorTargetType.CONVENTION,
        convention_id,
    )


def _details(convention: Convention, **changes: str) -> dict[str, str]:
    return {
        "name": convention.name,
        "start_date": convention.start_date.strftime("%m-%d-%Y"),
        "end_date": convention.end_date.strftime("%m-%d-%Y"),
        "time_zone": convention.time_zone or "",
        **changes,
    }


def _console_urls(scenario: PreviewScenario) -> list[str]:
    convention = scenario.convention
    return [
        _url("conventions"),
        _url("convention_add"),
        _url("convention", convention.pk),
        _url("convention_edit", convention.pk),
        _status_url(convention, "paused"),
        _url("enrollments", convention.pk),
        _url("enrollment_remove", convention.pk, scenario.catcher_enrollment.pk),
        _url("activations", convention.pk),
        _url("activation_deactivate", convention.pk, scenario.activation.pk),
    ]


# Shell


def test_console_pages_need_a_staff_session_and_the_page_permission() -> None:
    """AC3, AC29: no page or confirmation opens without its permission."""
    scenario = create_preview_scenario("console_access")
    player = Client()
    player.force_login(User.objects.get(pk=scenario.owner.pk))
    staff = _staff()
    records = reverse("admin:records")

    for url in (reverse("admin:index"), records, *_console_urls(scenario)):
        for visitor in (Client(), player):
            response = visitor.get(url)
            assert (response.status_code, response.headers["Location"]) == (
                302,
                f"/admin/login/?next={url}",
            )
    for url in _console_urls(scenario):
        assert staff.get(url).status_code == 403, url
    assert not OperatorAuditEvent.objects.exists()


@pytest.mark.parametrize(
    ("permissions", "areas"),
    [
        ((), ["Overview"]),
        ((VIEW, "reports.close_report"), ["Overview", "Reports", "Conventions"]),
        (
            tuple(sorted(EXPECTED_PERMISSION_NAMES)),
            [
                "Overview",
                "Reports",
                "Conventions",
                "Players",
                "Suits",
                "Catches",
                "Catch requests",
                "Audit log",
                "Feature flags",
            ],
        ),
    ],
)
def test_navigation_links_only_the_areas_that_the_user_can_view(
    permissions: tuple[str, ...], areas: list[str]
) -> None:
    """AC5, AC6: every link opens, and All records is always there."""
    client = _staff(*permissions)

    page = client.get(reverse("admin:index"))

    navigation = page.context["navigation"]
    assert [item.label for item in navigation] == areas
    assert all(client.get(item.url).status_code == 200 for item in navigation)
    assert reverse("admin:records") in _html(page)


def test_all_records_shows_the_django_admin_app_list() -> None:
    """AC6, AC7: every registered record type stays reachable."""
    html = _html(_superuser().get(reverse("admin:records")))

    assert "app-conventions module" in html
    for name in ("accounts_user", "conventions_convention", "fursuits_fursuittag"):
        assert reverse(f"admin:{name}_changelist") in html


@pytest.mark.parametrize(
    ("query", "location"),
    [
        ({"q": "A" * 43, "status": "active"}, "?status=active"),
        ({"q": f"https://tailtag.app/t#{'b' * 43}"}, ""),
        ({"other": f"tailtag:catch:v1:{'c' * 43}"}, ""),
        ({"d" * 43: "1", "q": "frost"}, "?q=frost"),
    ],
)
def test_a_query_with_a_token_shape_redirects_without_it(
    query: dict[str, str], location: str
) -> None:
    """AC36: also before sign-in, so the login address never holds the value."""
    for client in (_superuser(), Client()):
        for name in ("admin:console_conventions", "admin:index", "admin:records"):
            url = reverse(name)
            response = client.get(url, query)

            assert response.status_code == 302
            assert response.headers["Location"] == f"{url}{location}"


def test_console_colors_match_the_design_tokens() -> None:
    """AC39: the stylesheet uses token values, and only the badge has others."""
    css = (STATIC / "console.css").read_text()
    light, dark = css.split("@media (prefers-color-scheme: dark)", 1)
    dark = dark.split("*, *::before", 1)[0]

    for block, file in ((light, "tokens.json"), (dark, "tokens.dark.json")):
        color = json.loads((REPOSITORY_ROOT / "docs/design" / file).read_text())[
            "color"
        ]
        tokens = {
            re.sub("([A-Z])", lambda match: f"-{match[1].lower()}", name): value[
                "$value"
            ]["hex"]
            for group in ("scheme", "status")
            for name, value in color[group].items()
            if not name.startswith("$")
        }
        variables = dict(re.findall(r"--([a-z-]+): (#[0-9a-f]{6});", block))
        assert len(variables) > 20
        assert variables == {name: tokens[name] for name in variables}

    rules = css.split("*, *::before", 1)[1]
    assert set(re.findall(r"#[0-9a-f]{3,8}\b", rules)) == {
        "#1d4ed8",
        "#b45309",
        "#4b5563",
        "#ffffff",
    }


def test_console_pages_load_first_party_assets_and_hold_no_clerk_id() -> None:
    """AC36, AC39."""
    scenario = create_preview_scenario("console_assets")
    client = _superuser()

    for url in (reverse("admin:index"), *_console_urls(scenario)):
        html = _html(client.get(url))
        assets = re.findall(r'(?:src|<link[^>]*href)="([^"]+)"', html)
        assert assets and all(asset.startswith("/static/") for asset in assets), url
        for private in (
            scenario.owner.clerk_user_id,
            scenario.catcher.clerk_user_id,
            scenario.payload,
            "console_owner",
        ):
            assert private not in html, url


# List


def test_the_list_filters_searches_and_sorts() -> None:
    """AC10, AC35, AC37."""
    older = _convention(name="Harbor Howl", end_date=datetime.date(2030, 1, 5))
    newer = _convention(ConventionStatus.DRAFT, name="Pinecone PAWS", time_zone=None)
    client = _staff(VIEW)

    def names(**query: str) -> list[str]:
        response = client.get(_url("conventions"), query)
        assert response.status_code == 200
        return [row.name for row in response.context["page"].object_list]

    assert names() == [newer.name, older.name]
    assert names(status="draft") == [newer.name]
    assert names(status="unknown") == [newer.name, older.name]
    assert names(q="paws") == [newer.name]
    assert names(q=str(older.pk)) == [older.name]
    assert names(q="paws", status="active") == []
    assert names(q="\x00") == [newer.name, older.name]
    html = _html(client.get(_url("conventions")))
    assert "Refresh" in html
    assert "01-02-2030 to " in html and "01-05-2030" in html
    assert "Not set" in html
    assert "As of " in html


def test_lists_show_fifty_rows_and_keep_the_filters_between_pages() -> None:
    """AC37."""
    for number in range(51):
        _convention(ConventionStatus.DRAFT, name=f"Fluff {number}")
    client = _staff(VIEW)

    first = client.get(_url("conventions"), {"q": "fluff", "status": "draft"})
    second = client.get(
        _url("conventions"), {"q": "fluff", "status": "draft", "page": "2"}
    )

    assert len(first.context["page"].object_list) == 50
    assert len(second.context["page"].object_list) == 1
    assert "?q=fluff&amp;status=draft&amp;page=2" in _html(first)


def test_query_counts_do_not_grow_with_rows() -> None:
    """AC37: names and links add no query for each row."""
    scenario = create_preview_scenario("console_queries")
    convention = scenario.convention
    client = _managed()
    urls = [
        reverse("admin:index"),
        _url("conventions"),
        _url("convention", convention.pk),
        _url("enrollments", convention.pk),
        _url("activations", convention.pk),
    ]

    def counts() -> list[int]:
        result: list[int] = []
        for url in urls:
            with CaptureQueriesContext(
                connection,
            ) as queries:
                assert client.get(url).status_code == 200
            result.append(len(queries))
        return result

    before = counts()
    for number in range(4):
        create_convention(f"console_queries_{number}")
        player, _ = create_player(f"console_queries_{number}")
        ConventionEnrollment.objects.create(user=player, convention=convention)
        create_activation_row(
            fursuit=create_suit(player), convention=convention, active=True
        )

    assert counts() == before


# Detail


def test_the_detail_page_shows_the_convention_and_its_participants() -> None:
    """AC11, AC12, AC38."""
    scenario = create_preview_scenario("console_detail")
    convention = scenario.convention
    Convention.objects.filter(pk=convention.pk).update(
        review_deadline_at=datetime.datetime(2036, 6, 8, 4, 0, tzinfo=datetime.UTC)
    )

    response = _managed().get(_url("convention", convention.pk))
    html = _html(response)

    assert "07-02-2026 to 07-05-2026" in html
    assert "America/New_York" in html
    # The scenario convention ended in July 2026.
    assert response.context["blockers"] == [
        "End date has passed in the convention's time zone"
    ]
    assert "06-08-2036 04:00 UTC" in html
    assert "06-08-2036 00:00 local" in html
    assert response.context["review_open"] is True
    assert response.context["enrollment_count"] == 2
    assert response.context["active_count"] == 1
    assert str(scenario.catcher_profile.display_name) in html
    assert f"@{scenario.catcher_profile.handle}" in html
    assert scenario.fursuit.name in html
    assert (
        _url("enrollment_remove", convention.pk, scenario.catcher_enrollment.pk) in html
    )
    assert _url("activation_deactivate", convention.pk, scenario.activation.pk) in html


def test_the_detail_page_hides_what_the_user_cannot_view_or_do() -> None:
    """AC29, AC33: names, sections, controls, and history need their permission."""
    scenario = create_preview_scenario("console_hidden")
    convention = scenario.convention
    url = _url("convention", convention.pk)

    bare = _html(_staff(VIEW).get(url))
    viewer = _html(
        _staff(
            VIEW,
            "conventions.view_conventionenrollment",
            "conventions.view_fursuitactivation",
        ).get(url)
    )

    for text in ("Enrollments", "Suit activations", "Change status", "Audit history"):
        assert text not in bare
    assert f"TailTag user {scenario.catcher.pk}" in viewer
    assert f"Suit {scenario.fursuit.pk}" in viewer
    for private in (
        scenario.catcher_profile.display_name,
        scenario.catcher_profile.handle,
        scenario.fursuit.name,
        "data-confirm",
        "Edit details",
    ):
        assert str(private) not in viewer


def test_the_managed_staging_operator_cannot_create_or_edit() -> None:
    """AC13, AC17: the controls are hidden, and the server refuses the request."""
    convention = _convention()
    client = _managed()
    add, edit = _url("convention_add"), _url("convention_edit", convention.pk)

    listing = _html(client.get(_url("conventions")))
    detail = _html(client.get(_url("convention", convention.pk)))

    assert add not in listing
    assert edit not in detail
    assert _status_url(convention, "paused") in detail
    assert "Delete" not in detail
    for url in (add, edit):
        assert client.get(url).status_code == 403
        changed = _details(convention, name="Renamed")
        assert client.post(url, changed).status_code == 403
    convention.refresh_from_db()
    assert (convention.name, Convention.objects.count()) == ("Frostfur Weekend", 1)


def test_the_history_panel_shows_only_this_record_newest_first() -> None:
    """AC33."""
    convention = _convention()
    actor, _ = create_player("console_history_actor")
    now = timezone.now()
    for index, (record_type, record_id) in enumerate(
        [
            *[(OperatorTargetType.CONVENTION, convention.pk)] * 11,
            (OperatorTargetType.CONVENTION, convention.pk + 1),
            (OperatorTargetType.FURSUIT, convention.pk),
        ]
    ):
        event = OperatorAuditEvent.objects.create(
            action=OperatorAction.SET_CONVENTION_PLAYABILITY,
            actor=actor,
            actor_class=OperatorActorClass.OPERATOR,
            affected_record_type=record_type,
            affected_record_id=record_id,
            outcome=OperatorAuditOutcome.SUCCEEDED,
        )
        OperatorAuditEvent.objects.filter(pk=event.pk).update(
            occurred_at=now + datetime.timedelta(minutes=index)
        )

    response = _staff(VIEW, HISTORY).get(_url("convention", convention.pk))

    history = response.context["history"]
    assert [event.occurred_at for event in history] == [
        now + datetime.timedelta(minutes=index) for index in range(10, 0, -1)
    ]
    assert f"TailTag user {actor.pk}, Operator" in _html(response)
    assert actor.clerk_user_id not in _html(response)


# Forms


def test_a_new_convention_is_always_a_draft_with_a_log_entry() -> None:
    """AC14, AC16: a submitted status is ignored."""
    client = _staff(VIEW, ADD)
    details = {
        "name": "Pinecone Paws",
        "start_date": "06-02-2036",
        "end_date": "2036-06-05",
        "time_zone": "America/Denver",
    }

    invalid = client.post(_url("convention_add"), {**details, "end_date": "06-01-2036"})
    response = client.post(_url("convention_add"), {**details, "status": "active"})

    assert invalid.status_code == 200
    assert "End date must be on or after start date." in _html(invalid)
    convention = Convention.objects.get()
    assert response.headers["Location"] == _url("convention", convention.pk)
    assert (convention.status, convention.end_date) == ("draft", FUTURE)
    # The deadline is the third local midnight after the end date.
    assert convention.review_deadline_at == datetime.datetime(
        2036, 6, 8, 6, 0, tzinfo=datetime.UTC
    )
    entry = LogEntry.objects.get()
    assert entry.is_addition()
    assert entry.get_edited_object() == convention
    assert not OperatorAuditEvent.objects.exists()


def test_an_edit_saves_the_details_and_never_the_status() -> None:
    """AC14, AC16: the edit keeps the status and logs once, with no audit row."""
    convention = _convention()
    client = _staff(CHANGE)
    url = _url("convention_edit", convention.pk)

    page = _html(client.get(url))
    unchanged = client.post(url, _details(convention))
    no_zone = client.post(url, _details(convention, time_zone=""))
    saved = client.post(
        url, _details(convention, name="Frostfur Week", status="cancelled")
    )

    convention.refresh_from_db()
    assert 'value="06-05-2036"' in page
    assert _messages(unchanged) == ["Nothing changed."]
    assert no_zone.status_code == 200
    assert "A set time zone cannot be removed." in _html(no_zone)
    assert saved.headers["Location"] == _url("convention", convention.pk)
    assert (convention.name, convention.status, convention.time_zone) == (
        "Frostfur Week",
        "active",
        "America/Chicago",
    )
    assert LogEntry.objects.get().get_change_message() == "Changed Name."
    assert not OperatorAuditEvent.objects.exists()


# Status changes


@pytest.mark.parametrize(
    ("current", "status"),
    [
        ("draft", "active"),
        ("active", "paused"),
        ("active", "completed"),
        ("active", "cancelled"),
        ("paused", "cancelled"),
        ("cancelled", "active"),
    ],
)
def test_a_playability_change_is_confirmed_applied_and_audited_once(
    current: str, status: str
) -> None:
    """AC15, AC16, AC30, AC34: the operator needs only the playability permission."""
    convention = _convention(current)
    client = _staff(CONTROL)
    url = _status_url(convention, status)

    detail = _html(client.get(_url("convention", convention.pk)))
    confirmation = _html(client.get(url))
    convention.refresh_from_db()
    before = convention.status
    response = client.post(url, {"from": current})

    convention.refresh_from_db()
    assert url in detail
    assert f'name="from" value="{current}"' in confirmation
    assert ("Every live catch session" in confirmation) == (current == "active")
    assert before == current
    assert response.headers["Location"] == _url("convention", convention.pk)
    assert convention.status == status
    assert _events() == [_status_event(convention.pk, "succeeded")]
    assert LogEntry.objects.get().get_change_message() == "Changed Status."


@pytest.mark.parametrize(
    ("current", "seen", "status", "time_zone", "end_date", "reason"),
    [
        ("draft", "draft", "active", None, FUTURE, "Time zone not set"),
        (
            "completed",
            "completed",
            "active",
            "America/Chicago",
            datetime.date(2026, 7, 5),
            "End date has passed",
        ),
        # A second operator paused it, or the first click already worked.
        ("paused", "active", "paused", "America/Chicago", FUTURE, "is Paused now"),
        ("active", "paused", "cancelled", "America/Chicago", FUTURE, "is Active now"),
        ("active", "", "paused", "America/Chicago", FUTURE, "is Active now"),
    ],
)
def test_a_refused_status_change_returns_to_the_page_with_the_reason(
    current: str,
    seen: str,
    status: str,
    time_zone: str | None,
    end_date: datetime.date,
    reason: str,
) -> None:
    """AC14, AC31: nothing changes, and one rejected row records the attempt."""
    convention = _convention(current, time_zone=time_zone, end_date=end_date)
    client = _staff(CONTROL)

    response = client.post(_status_url(convention, status), {"from": seen})
    page = _html(client.get(response.headers["Location"]))

    convention.refresh_from_db()
    assert response.headers["Location"] == _url("convention", convention.pk)
    assert 'role="alert"' in page
    assert reason in page
    assert convention.status == current
    assert _events() == [_status_event(convention.pk, "rejected")]
    assert not LogEntry.objects.exists()


@pytest.mark.parametrize("seen", ["active", "paused"])
def test_a_status_change_without_the_permission_is_denied_and_audited(
    seen: str,
) -> None:
    """AC32: a forged ``from`` value cannot turn it into an ordinary edit."""
    convention = _convention()
    client = _staff(CHANGE)
    url = _status_url(convention, "completed")

    page = client.get(url)
    response = client.post(url, {"from": seen})

    convention.refresh_from_db()
    assert (page.status_code, response.status_code) == (403, 403)
    assert convention.status == "active"
    assert _events() == [
        _status_event(
            convention.pk, "denied", actor=OperatorActorClass.UNAUTHORIZED_ACTOR
        )
    ]


def test_paused_to_completed_is_an_ordinary_edit() -> None:
    """AC16, AC29: it needs change_convention and writes no audit row."""
    convention = _convention("paused")
    url = _status_url(convention, "completed")
    control, editor = _staff(CONTROL), _staff(CHANGE)

    refused = control.post(url, {"from": "paused"})
    stale = editor.post(url, {"from": "draft"})
    convention.refresh_from_db()
    before = convention.status
    done = editor.post(url, {"from": "paused"})

    convention.refresh_from_db()
    assert refused.status_code == 403
    assert "is Paused now" in _messages(stale)[0]
    assert before == "paused"
    assert _messages(done)[-1] == "Frostfur Weekend is now Completed."
    assert convention.status == "completed"
    assert LogEntry.objects.count() == 1
    assert not OperatorAuditEvent.objects.exists()


def test_a_status_change_on_a_missing_or_impossible_record() -> None:
    """AC30, AC31: a missing record is audited, and an invalid request is not."""
    client = _staff(CONTROL)
    convention = _convention()

    missing = client.post(
        _url("convention_status", MISSING_ID, "paused"), {"from": "active"}
    )
    invalid = [
        client.post(_url("convention_status", 2**63, "paused"), {"from": "active"}),
        client.post(_status_url(convention, "draft"), {"from": "active"}),
        client.get(_url("convention_status", MISSING_ID, "paused")),
    ]

    assert missing.headers["Location"] == _url("conventions")
    assert "no longer exists" in _messages(missing)[0]
    assert [response.status_code for response in invalid] == [404, 404, 404]
    assert _events() == [_status_event(MISSING_ID, "rejected")]


def test_a_change_between_the_check_and_the_lock_keeps_the_permission_rule() -> None:
    """AC29: a race cannot turn an ordinary change into a playability change.

    The operator holds only the playability permission. Another operator pauses
    the convention after the first read, so Paused to Completed would need
    ``change_convention``.
    """
    convention = _convention()
    apply_change = ConventionPages._set_status  # pyright: ignore[reportPrivateUsage]

    def pause_first(self: ConventionPages, *args: Any) -> Any:
        Convention.objects.filter(pk=convention.pk).update(status="paused")
        return apply_change(self, *args)

    with patch.object(ConventionPages, "_set_status", pause_first):
        response = _staff(CONTROL).post(
            _status_url(convention, "completed"), {"from": "paused"}
        )

    convention.refresh_from_db()
    assert "Nothing changed." in _messages(response)[0]
    # The refused attempt rolls back everything inside its transaction.
    assert convention.status != "completed"
    assert _events() == [_status_event(convention.pk, "rejected")]


def test_an_unexpected_error_rolls_back_and_records_failed() -> None:
    """AC30, AC40: no log entry or success message survives a failed attempt."""
    convention = _convention()
    client = _staff(CONTROL)
    client.raise_request_exception = False
    write = audit_services._write_audit_event  # pyright: ignore[reportPrivateUsage]

    def fail_on_success(**fields: Any) -> OperatorAuditEvent:
        if fields["outcome"] == OperatorAuditOutcome.SUCCEEDED:
            raise RuntimeError("audit write failed")
        return write(**fields)

    with patch.object(audit_services, "_write_audit_event", fail_on_success):
        response = client.post(_status_url(convention, "paused"), {"from": "active"})
    page = _html(client.get(_url("convention", convention.pk)))

    convention.refresh_from_db()
    assert response.status_code == 500
    assert convention.status == "active"
    assert "is now Paused" not in page
    assert _events() == [_status_event(convention.pk, "failed")]
    assert not LogEntry.objects.exists()


def test_an_action_never_returns_to_a_page_that_the_user_cannot_open() -> None:
    """AC31: the result shows on the overview without the convention permission."""
    scenario = create_preview_scenario("console_return")
    creator, remover = _staff(ADD), _staff(REMOVE)

    created = creator.post(
        _url("convention_add"),
        {"name": "New", "start_date": "06-02-2036", "end_date": "06-05-2036"},
    )
    removed = remover.post(
        _url(
            "enrollment_remove", scenario.convention.pk, scenario.catcher_enrollment.pk
        )
    )

    for client, response in ((creator, created), (remover, removed)):
        assert response.headers["Location"] == reverse("admin:index")
        assert 'role="status"' in _html(client.get(reverse("admin:index")))


def test_console_actions_need_a_csrf_token() -> None:
    """AC30."""
    convention = _convention()
    client = Client(enforce_csrf_checks=True)
    client.force_login(
        User.objects.create_superuser("csrf_owner", password="pw-1-safe")
    )

    response = client.post(_status_url(convention, "paused"), {"from": "active"})

    convention.refresh_from_db()
    assert response.status_code == 403
    assert convention.status == "active"
    assert not OperatorAuditEvent.objects.exists()


# Enrollments and activations


@pytest.mark.parametrize("kind", ["enrollment", "activation"])
def test_removing_a_participant_is_confirmed_applied_and_audited(kind: str) -> None:
    """AC12, AC30 to AC32, AC34: succeeded, repeated, wrong convention, and denied."""
    scenario = create_preview_scenario("console_remove")
    other = create_convention("console_remove_other")
    if kind == "enrollment":
        record_id, permission = scenario.owner_enrollment.pk, REMOVE
        name, view = "enrollment_remove", "conventions.view_conventionenrollment"
        action = OperatorAction.REMOVE_CONVENTION_ENROLLMENT
        target = OperatorTargetType.CONVENTION_ENROLLMENT
    else:
        record_id, permission = scenario.activation.pk, DEACTIVATE
        name, view = "activation_deactivate", "conventions.view_fursuitactivation"
        action = OperatorAction.DEACTIVATE_FURSUIT_ACTIVATION
        target = OperatorTargetType.FURSUIT_ACTIVATION
    url = _url(name, scenario.convention.pk, record_id)
    operator = _staff(VIEW, permission)

    def present() -> bool:
        if kind == "enrollment":
            return ConventionEnrollment.objects.filter(pk=record_id).exists()
        return FursuitActivation.objects.get(pk=record_id).is_active

    confirmation = operator.get(url)
    denied = _staff(VIEW, view).post(url)
    wrong = operator.post(_url(name, other.pk, record_id))
    still_present = present()
    removed = operator.post(url)
    repeated = operator.post(url)

    assert confirmation.status_code == 200
    assert re.search(r"catch sessions? .* ends? now", _html(confirmation))
    assert denied.status_code == 403
    assert "Nothing changed." in _messages(wrong)[0]
    assert still_present
    assert removed.headers["Location"] == _url("convention", scenario.convention.pk)
    assert not present()
    assert "Nothing changed." in _messages(repeated)[-1]
    scenario.session.refresh_from_db()
    assert scenario.session.ended_at is not None
    row = (target, record_id)
    assert _events() == [
        (action, "unauthorized_actor", "denied", *row),
        (action, "operator", "rejected", *row),
        (action, "operator", "succeeded", *row),
        (action, "operator", "rejected", *row),
    ]
