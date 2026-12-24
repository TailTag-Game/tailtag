"""Operator console catches, requests, audit log, and flags (#576 AC24 to AC39)."""

from __future__ import annotations

import datetime
import re
from pathlib import Path
from typing import Any
from unittest.mock import patch

import pytest
from django.db import connection
from django.test import Client
from django.test.utils import CaptureQueriesContext
from django.urls import reverse
from django.utils import timezone

from accounts.models import User
from catches.models import Catch, CatchBlock, CatchRequest
from conventions.models import Convention
from feature_flags.models import FeatureFlag
from operator_audit.admin_actions import run_sensitive_admin_attempt
from operator_audit.models import (
    OperatorAction,
    OperatorActorClass,
    OperatorAuditEvent,
    OperatorTargetType,
)
from operator_console.flags import FLAG_TEXTS
from tests.fursuit_tag_test_support import (
    PreviewScenario,
    create_convention,
    create_player,
    create_preview_scenario,
    create_suit,
)
from tests.operator_console_test_support import (
    audit_events,
    console_url,
    html_of,
    managed_client,
    messages_of,
    staff_client,
    superuser_client,
)

pytestmark = pytest.mark.django_db

CONSOLE = Path(__file__).resolve().parents[1] / "operator_console"
VIEW_CATCH = "catches.view_catch"
REMOVE_CATCH = "catches.delete_catch"
VIEW_REQUEST = "catches.view_catchrequest"
INVALIDATE = "catches.invalidate_catch_request"
VIEW_BLOCK = "catches.view_catchblock"
VIEW_AUDIT = "operator_audit.view_operatorauditevent"
VIEW_FLAG = "feature_flags.view_featureflag"
SET_FLAG = "feature_flags.set_feature_flag"
MISSING_ID = 987654321
_TIMES = {
    "pending": (),
    "approved": ("approved_at",),
    "declined": ("declined_at",),
    "withdrawn": ("withdrawn_at",),
    "invalidated": ("declined_at", "invalidated_at"),
}


@pytest.fixture(autouse=True)
def gate_on(settings: Any) -> None:
    settings.CATCH_REQUESTS_ENABLED = True


@pytest.fixture
def scenario() -> PreviewScenario:
    return create_preview_scenario("console_records")


def _catch(scenario: PreviewScenario, **changes: Any) -> Catch:
    fields: dict[str, Any] = {
        "catcher_user": scenario.catcher,
        "fursuit": scenario.fursuit,
        "convention": scenario.convention,
        "activation": scenario.activation,
        "catch_session": scenario.session,
        **changes,
    }
    return Catch.objects.create(**fields)


def _request(
    scenario: PreviewScenario, state: str = "pending", **changes: Any
) -> CatchRequest:
    now = timezone.now()
    fields: dict[str, Any] = {
        "player": scenario.catcher,
        "fursuit": scenario.fursuit,
        "convention": scenario.convention,
        "activation": scenario.activation,
        "catch_session": scenario.session,
        "state": state,
        "requested_at": now,
        **dict.fromkeys(_TIMES[state], now),
        **changes,
    }
    return CatchRequest.objects.create(**fields)


def _block(scenario: PreviewScenario, **changes: Any) -> CatchBlock:
    fields: dict[str, Any] = {
        "player": scenario.catcher,
        "fursuit": scenario.fursuit,
        "convention": scenario.convention,
        "created_at": timezone.now(),
        **changes,
    }
    return CatchBlock.objects.create(**fields)


def _flag(key: str = "passkeys_enabled") -> FeatureFlag:
    return FeatureFlag.objects.get(key=key)


def _pages(scenario: PreviewScenario) -> list[str]:
    catch, request = _catch(scenario), _request(scenario)
    _block(scenario)
    return [
        console_url("catches"),
        console_url("catch", catch.pk),
        console_url("catch_remove", catch.pk),
        console_url("requests"),
        console_url("request", request.pk),
        console_url("request_invalidate", request.pk),
        console_url("blocks"),
        console_url("audit"),
        console_url("flags"),
        console_url("flag_change", _flag().pk, "on"),
    ]


def _ids(client: Client, name: str, **query: str) -> list[int]:
    response = client.get(console_url(name), query)
    assert response.status_code == 200
    return [row.record.pk for row in response.context["rows"]]


# Access, secrets, and coverage


def test_pages_need_a_staff_session_and_the_page_permission(
    scenario: PreviewScenario,
) -> None:
    """AC3, AC29, AC36, AC39: also no Clerk ID, payload, or outside asset."""
    player = Client()
    player.force_login(User.objects.get(pk=scenario.owner.pk))
    staff, owner = staff_client(), superuser_client()

    for url in _pages(scenario):
        for visitor in (Client(), player):
            response = visitor.get(url)
            assert response.headers["Location"] == f"/admin/login/?next={url}"
        assert staff.get(url).status_code == 403, url
        page = owner.get(url)
        html = html_of(page)
        assert page.status_code == 200, url
        for private in (
            scenario.owner.clerk_user_id,
            scenario.catcher.clerk_user_id,
            scenario.payload,
            "console_owner",
        ):
            assert private not in html, url
        assets = re.findall(r'(?:src|<link[^>]*href)="([^"]+)"', html)
        assert all(asset.startswith("/static/") for asset in assets), url
    assert audit_events() == []


def test_every_area_and_every_sensitive_action_has_a_console_page() -> None:
    """AC5, AC30: a new action needs a control on a console page too (ADR 0016)."""
    navigation = superuser_client().get(reverse("admin:index")).context["navigation"]
    source = "".join(path.read_text() for path in CONSOLE.glob("*.py"))

    assert [item.url for item in navigation[1:]] == [
        console_url(name)
        for name in (
            "reports",
            "conventions",
            "players",
            "suits",
            "catches",
            "requests",
            "audit",
            "flags",
        )
    ]
    used = set(re.findall(r"action=OperatorAction\.([A-Z_]+)", source))
    assert used == set(OperatorAction.__members__)


def test_query_counts_do_not_grow_with_rows(scenario: PreviewScenario) -> None:
    """AC37: names add one query for each record type, not for each row."""
    _pages(scenario)
    client = managed_client()
    names = ("catches", "requests", "blocks", "audit", "flags")

    def counts() -> dict[str, int]:
        result: dict[str, int] = {}
        for name in names:
            with CaptureQueriesContext(connection) as queries:
                assert client.get(console_url(name)).status_code == 200
            result[name] = len(queries)
        return result

    OperatorAuditEvent.objects.create(**_audit_fields(scenario.owner))
    before = counts()
    for number in range(3):
        player, _ = create_player(f"console_records_{number}")
        other: dict[str, Any] = {
            "fursuit": create_suit(player),
            "convention": create_convention(f"console_records_{number}"),
        }
        _catch(scenario, catcher_user=player, **other)
        _request(scenario, player=player, **other)
        _block(scenario, player=player, **other)
        OperatorAuditEvent.objects.create(**_audit_fields(player))

    assert counts() == before


# Catches


def test_catches_are_listed_searched_and_filtered(scenario: PreviewScenario) -> None:
    """AC24, AC35, AC37."""
    other_player, _ = create_player("records_other")
    other_convention = create_convention("records_other")
    older = _catch(scenario, caught_at=timezone.now() - datetime.timedelta(hours=1))
    newer = _catch(scenario, catcher_user=other_player, convention=other_convention)
    client = managed_client()
    profile = scenario.catcher_profile

    assert _ids(client, "catches") == [newer.pk, older.pk]
    assert _ids(client, "catches", convention=str(other_convention.pk)) == [newer.pk]
    assert _ids(client, "catches", convention="unknown") == [newer.pk, older.pk]
    assert _ids(client, "catches", q=f"@{profile.handle}") == [older.pk]
    assert _ids(client, "catches", q=str(profile.display_name).upper()) == [older.pk]
    assert _ids(client, "catches", q=other_convention.name[4:]) == [newer.pk]
    assert _ids(client, "catches", q=str(scenario.fursuit.tailtag_id)) == [
        newer.pk,
        older.pk,
    ]
    assert older.pk in _ids(client, "catches", q=str(older.pk))
    assert older.pk in _ids(client, "catches", q=str(scenario.catcher.pk))
    assert _ids(client, "catches", q=scenario.catcher.clerk_user_id) == []
    assert _ids(client, "catches", q="@") == []
    assert _ids(client, "catches", q=str(MISSING_ID)) == []


def test_names_and_name_search_need_the_permission_of_their_area(
    scenario: PreviewScenario,
) -> None:
    """AC29: without it, the pages show IDs, and a search cannot probe a name."""
    catch = _catch(scenario)
    names = (
        str(scenario.catcher_profile.display_name),
        scenario.fursuit.name,
        scenario.convention.name,
    )
    bare, full = staff_client(VIEW_CATCH), managed_client()

    pages = [
        html_of(bare.get(url))
        for url in (console_url("catches"), console_url("catch", catch.pk))
    ]
    full_page = html_of(full.get(console_url("catch", catch.pk)))

    for html in pages:
        assert not any(name in html for name in names)
        assert f"TailTag user {scenario.catcher.pk}" in html
        assert f"Suit {scenario.fursuit.pk}" in html
        assert f"Convention {scenario.convention.pk}" in html
        assert "data-confirm" not in html
    assert " local</div>" in pages[1]
    assert all(name in full_page for name in names)
    for name in names:
        assert _ids(bare, "catches", q=name) == []
        assert _ids(full, "catches", q=name) == [catch.pk]


def test_removing_a_catch_is_confirmed_applied_and_audited(
    scenario: PreviewScenario,
) -> None:
    """AC24, AC30 to AC32, AC34."""
    catch = _catch(scenario)
    page, url = console_url("catch", catch.pk), console_url("catch_remove", catch.pk)
    operator, viewer = staff_client(REMOVE_CATCH), staff_client(VIEW_CATCH)

    detail = html_of(operator.get(page))
    confirmation = html_of(operator.get(url))
    denied = (viewer.get(url).status_code, viewer.post(url).status_code)
    still_there = Catch.objects.filter(pk=catch.pk).exists()
    removed = operator.post(url)
    repeated = operator.post(url)

    assert f'href="{url}" data-confirm' in detail
    assert "You cannot undo that." in confirmation
    assert denied == (403, 403)
    assert still_there
    assert not Catch.objects.exists()
    assert removed.headers["Location"] == console_url("catches")
    assert messages_of(removed)[-1] == f"Catch {catch.pk} is removed."
    assert "already gone. Nothing changed." in messages_of(repeated)[-1]
    row = (OperatorTargetType.CATCH, catch.pk)
    assert audit_events() == [
        (OperatorAction.REMOVE_CATCH, "unauthorized_actor", "denied", *row),
        (OperatorAction.REMOVE_CATCH, "operator", "succeeded", *row),
        (OperatorAction.REMOVE_CATCH, "operator", "rejected", *row),
    ]


def test_a_permission_lost_during_the_request_is_a_denial(
    scenario: PreviewScenario,
) -> None:
    """AC32: the coordinator decides, so the page never calls it a refusal."""
    catch = _catch(scenario)
    client = staff_client(REMOVE_CATCH)

    def lose_permission_first(request: Any, **fields: Any) -> Any:
        request.user.user_permissions.clear()
        return run_sensitive_admin_attempt(request, **fields)

    with patch(
        "operator_console.pages.run_sensitive_admin_attempt", lose_permission_first
    ):
        response = client.post(console_url("catch_remove", catch.pk))

    assert response.status_code == 403
    assert Catch.objects.filter(pk=catch.pk).exists()
    assert audit_events() == [
        (
            OperatorAction.REMOVE_CATCH,
            "unauthorized_actor",
            "denied",
            OperatorTargetType.CATCH,
            catch.pk,
        )
    ]


# Catch requests and blocks


def test_requests_filter_by_state_and_convention(scenario: PreviewScenario) -> None:
    """AC25."""
    now = timezone.now()
    other = create_convention("records_requests")
    declined = _request(
        scenario, "declined", requested_at=now - datetime.timedelta(hours=1)
    )
    pending = _request(scenario, requested_at=now)
    elsewhere = _request(
        scenario, convention=other, requested_at=now - datetime.timedelta(hours=2)
    )
    client = staff_client(VIEW_REQUEST)

    assert _ids(client, "requests") == [pending.pk, declined.pk, elsewhere.pk]
    assert _ids(client, "requests", state="pending") == [pending.pk, elsewhere.pk]
    assert _ids(client, "requests", convention=str(other.pk)) == [elsewhere.pk]
    assert _ids(client, "requests", state="declined", convention=str(other.pk)) == []
    assert _ids(client, "requests", q=str(scenario.catcher.pk), state="declined") == [
        declined.pk
    ]


@pytest.mark.parametrize(
    ("state", "window_open", "allowed"),
    [
        ("pending", True, True),
        ("declined", True, True),
        ("approved", True, False),
        ("withdrawn", True, False),
        ("invalidated", True, False),
        ("pending", False, False),
    ],
)
def test_only_an_open_request_can_be_invalidated(
    scenario: PreviewScenario, state: str, window_open: bool, allowed: bool
) -> None:
    """AC25, AC30, AC31, AC34: the control and the server agree."""
    if not window_open:
        Convention.objects.filter(pk=scenario.convention.pk).update(
            review_deadline_at=timezone.now() - datetime.timedelta(seconds=1)
        )
    request = _request(scenario, state)
    url = console_url("request_invalidate", request.pk)
    client = staff_client(INVALIDATE)

    page = html_of(client.get(console_url("request", request.pk)))
    confirmation = client.get(url)
    response = client.post(url)

    request.refresh_from_db()
    assert (f'href="{url}" data-confirm' in page) == allowed
    assert confirmation.status_code == 200
    assert response.headers["Location"] == console_url("request", request.pk)
    assert request.state == ("invalidated" if allowed else state)
    assert ("is invalidated" in messages_of(response)[-1]) == allowed
    assert ("Nothing changed." in messages_of(response)[-1]) != allowed
    assert audit_events() == [
        (
            OperatorAction.INVALIDATE_CATCH_REQUEST,
            "operator",
            "succeeded" if allowed else "rejected",
            OperatorTargetType.CATCH_REQUEST,
            request.pk,
        )
    ]


def test_a_request_viewer_reads_the_request_and_changes_nothing(
    scenario: PreviewScenario,
) -> None:
    """AC25, AC31, AC32, AC38."""
    at = datetime.datetime(2026, 7, 4, 16, 0, tzinfo=datetime.UTC)
    request = _request(
        scenario, "declined", requested_at=at, declined_at=at, decline_blocked=True
    )
    url = console_url("request_invalidate", request.pk)
    viewer = staff_client(VIEW_REQUEST)

    page = html_of(viewer.get(console_url("request", request.pk)))
    denied = (viewer.get(url).status_code, viewer.post(url).status_code)
    missing = staff_client(INVALIDATE).post(
        console_url("request_invalidate", MISSING_ID)
    )

    assert page.count("07-04-2026 16:00 UTC") == 2
    assert page.count("07-04-2026 12:00 local") == 2
    assert "<dt>Declined</dt>" in page and "<dt>Approved</dt>" not in page
    assert "<dt>Decline added a block</dt><dd>Yes</dd>" in page
    assert "data-confirm" not in page
    assert denied == (403, 403)
    assert missing.headers["Location"] == console_url("requests")
    assert "no longer exists" in messages_of(missing)[0]
    request.refresh_from_db()
    assert request.state == "declined"
    assert [event[2] for event in audit_events()] == ["denied", "rejected"]


def test_owner_blocks_are_a_read_only_list(scenario: PreviewScenario) -> None:
    """AC26."""
    block = _block(scenario)
    url = console_url("blocks")
    viewer = staff_client(VIEW_BLOCK)

    html = html_of(viewer.get(url))

    assert _ids(viewer, "blocks") == [block.pk]
    assert _ids(viewer, "blocks", q=str(MISSING_ID)) == []
    assert f"TailTag user {scenario.catcher.pk}" in html
    assert "data-confirm" not in html
    assert superuser_client().post(url).status_code == 405
    assert staff_client(VIEW_REQUEST).get(url).status_code == 403
    assert url not in html_of(staff_client(VIEW_REQUEST).get(console_url("requests")))
    assert url in html_of(managed_client().get(console_url("requests")))
    # With only the block permission, the navigation leads to the blocks.
    navigation = viewer.get(url).context["navigation"]
    assert [(item.label, item.url) for item in navigation[1:]] == [
        ("Catch requests", url)
    ]
    assert CatchBlock.objects.filter(pk=block.pk).exists()


# Audit log


def _audit_fields(actor: User, **changes: Any) -> dict[str, Any]:
    return {
        "action": OperatorAction.REMOVE_CATCH,
        "actor": actor,
        "actor_class": OperatorActorClass.OPERATOR,
        "affected_record_type": OperatorTargetType.CATCH,
        "affected_record_id": 4242,
        "outcome": "succeeded",
        **changes,
    }


def test_the_audit_log_keeps_the_fields_order_filters_and_redaction() -> None:
    """AC27: no search, export, record link, or change, for a superuser too."""
    actor, _ = create_player("records_actor")
    times = [
        datetime.datetime(2025, 6, 14, 23, 59, tzinfo=datetime.UTC),
        datetime.datetime(2025, 6, 15, 0, 0, tzinfo=datetime.UTC),
        datetime.datetime(2025, 6, 16, 12, 0, tzinfo=datetime.UTC),
    ]
    changes: list[dict[str, Any]] = [
        {"action": OperatorAction.CLOSE_REPORT},
        {"outcome": "rejected"},
        {
            "actor_class": OperatorActorClass.UNAUTHORIZED_ACTOR,
            "outcome": "denied",
        },
    ]
    rows: list[Any] = []
    for at, change in zip(times, changes, strict=True):
        row = OperatorAuditEvent.objects.create(**_audit_fields(actor, **change))
        OperatorAuditEvent.objects.filter(pk=row.pk).update(occurred_at=at)
        rows.append(row.pk)
    first, second, third = rows
    client = superuser_client()
    url = console_url("audit")

    def ids(**query: str) -> list[Any]:
        page = client.get(url, query).context["page"]
        return [row.pk for row in page.object_list]

    assert ids() == [third, second, first]
    assert ids(action="close_report") == [first]
    assert ids(outcome="rejected") == [second]
    assert ids(actor="unauthorized_actor") == [third]
    # Both dates count, and a day starts at midnight UTC.
    assert ids(**{"from": "06-15-2025"}) == [third, second]
    assert ids(to="06-15-2025") == [second, first]
    assert ids(**{"from": "2025-06-15", "to": "06-15-2025"}) == [second]
    assert ids(**{"from": "tomorrow"}) == [third, second, first]

    invalid = html_of(client.get(url, {"from": "tomorrow"}))
    html = html_of(client.get(url))
    table = html.split("<table")[1].split("</table>")[0]
    assert "Use MM-DD-YYYY." in invalid
    assert "06-15-2025 00:00 UTC" in table
    assert f"TailTag user {actor.pk}" in table and "ID 4242" in table
    assert actor.clerk_user_id not in html
    assert "<a " not in table
    assert 'type="search"' not in html and "xport" not in html
    assert client.post(url).status_code == 405
    assert staff_client().get(url).status_code == 403
    assert OperatorAuditEvent.objects.count() == 3


# Feature flags


def test_every_flag_has_a_description_and_nothing_adds_or_deletes_one() -> None:
    """AC28: the text comes with the migration that adds a flag."""
    keys = set(FeatureFlag.objects.values_list("key", flat=True))
    url = console_url("flags")
    viewer = staff_client(VIEW_FLAG)

    html = html_of(viewer.get(url))

    assert keys == set(FLAG_TEXTS)
    for key, text in FLAG_TEXTS.items():
        assert key in html and text.description in html
    assert "data-confirm" not in html
    assert superuser_client().post(url).status_code == 405
    assert not re.search(r"\b(Add|Delete|Rename)\b", html)


def test_a_flag_without_a_text_can_still_be_changed() -> None:
    """AC28: a missing text never blocks an operator."""
    flag = FeatureFlag.objects.create(key="brand_new")
    client = staff_client(SET_FLAG)
    url = console_url("flag_change", flag.pk, "on")

    assert "no description yet" in html_of(client.get(console_url("flags")))
    assert client.get(url).status_code == 200
    client.post(url)

    flag.refresh_from_db()
    assert flag.enabled is True


def test_a_flag_change_is_confirmed_applied_and_audited() -> None:
    """AC28, AC30 to AC32, AC34: both directions ask for confirmation."""
    flag = _flag("terms_required")
    on = console_url("flag_change", flag.pk, "on")
    off = console_url("flag_change", flag.pk, "off")
    client, viewer = staff_client(SET_FLAG), staff_client(VIEW_FLAG)

    def enabled() -> bool:
        flag.refresh_from_db()
        return flag.enabled

    page = html_of(client.get(console_url("flags")))
    confirmations = [html_of(client.get(url)) for url in (on, off)]
    denied = (viewer.get(on).status_code, viewer.post(on).status_code)
    before = enabled()
    turned_on = client.post(on)
    after_on = enabled()
    repeated = client.post(on)
    client.post(off)

    assert f'href="{on}" data-confirm' in page and off not in page
    for html, key in zip(confirmations, ("on", "off"), strict=True):
        assert f"Turn {key} terms_required?" in html
        assert getattr(FLAG_TEXTS["terms_required"], key)[0].split("'")[0] in html
    assert denied == (403, 403)
    assert (before, after_on, enabled()) == (False, True, False)
    assert turned_on.headers["Location"] == console_url("flags")
    assert "already on. Nothing changed." in messages_of(repeated)[-1]
    assert client.get(console_url("flag_change", flag.pk, "maybe")).status_code == 404
    row = (OperatorTargetType.FEATURE_FLAG, flag.pk)
    assert audit_events() == [
        (OperatorAction.SET_FEATURE_FLAG, "unauthorized_actor", "denied", *row),
        (OperatorAction.SET_FEATURE_FLAG, "operator", "succeeded", *row),
        (OperatorAction.SET_FEATURE_FLAG, "operator", "rejected", *row),
        (OperatorAction.SET_FEATURE_FLAG, "operator", "succeeded", *row),
    ]


def test_record_actions_need_a_csrf_token(scenario: PreviewScenario) -> None:
    """AC30."""
    catch, request = _catch(scenario), _request(scenario)
    client = Client(enforce_csrf_checks=True)
    client.force_login(
        User.objects.create_superuser("csrf_owner", password="pw-1-safe")
    )

    for url in (
        console_url("catch_remove", catch.pk),
        console_url("request_invalidate", request.pk),
        console_url("flag_change", _flag().pk, "on"),
    ):
        assert client.post(url).status_code == 403
    assert audit_events() == []
