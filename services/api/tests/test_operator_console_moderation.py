"""Operator console reports, players, and suits (#576 AC18 to AC23, AC29 to AC39)."""

from __future__ import annotations

import datetime
import re
from typing import Any
from unittest.mock import patch

import pytest
from django.db import connection
from django.test import Client
from django.test.utils import CaptureQueriesContext
from django.urls import reverse
from django.utils import timezone

from accounts.models import User
from conventions.models import (
    ConventionEnrollment,
    FursuitCatchCredential,
    FursuitCatchSession,
)
from fursuits.models import Fursuit, FursuitTag
from operator_audit.models import OperatorAction, OperatorTargetType
from profiles.models import PlayerProfile
from reports.models import Report
from tests.catch_credential_test_support import TOKEN_A, create_credential
from tests.fursuit_catch_session_test_support import create_catch_session
from tests.fursuit_tag_test_support import (
    PreviewScenario,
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

VIEW_REPORT = "reports.view_report"
CLOSE_REPORT = "reports.close_report"
VIEW_PLAYER = "profiles.view_playerprofile"
SET_PLAYER = "profiles.set_profile_enabled"
VIEW_SUIT = "fursuits.view_fursuit"
SET_SUIT = "fursuits.set_fursuit_enabled"
MISSING_ID = 987654321
AVATAR_KEY = "images/fedcba9876543210fedcba9876543210.png"
PHOTO_URL = "https://media.example.test/suit.png?signature=abc"


@pytest.fixture(autouse=True)
def gate_on(settings: Any) -> None:
    settings.CATCH_REQUESTS_ENABLED = True


@pytest.fixture
def scenario() -> PreviewScenario:
    """A live suit with a tag, a session, and a credential."""
    result = create_preview_scenario("console_moderation")
    create_credential(activation=result.activation)
    PlayerProfile.objects.filter(pk=result.owner.pk).update(avatar_key=AVATAR_KEY)
    return result


def _suit_report(scenario: PreviewScenario, **changes: Any) -> Report:
    fields: dict[str, Any] = {
        "reporter": scenario.catcher,
        "target_type": "suit",
        "fursuit": scenario.fursuit,
        "reason": "inappropriate_photo",
        "note": "Look at <b>this</b>",
        "snapshot": "Name back then",
        "bio_snapshot": "Bio back then",
        "created_at": timezone.now(),
        **changes,
    }
    return Report.objects.create(**fields)


def _player_report(scenario: PreviewScenario, **changes: Any) -> Report:
    fields: dict[str, Any] = {
        "reporter": scenario.owner,
        "target_type": "player",
        "player_profile": scenario.catcher_profile,
        "reason": "harassment",
        "snapshot": "Player back then",
        "created_at": timezone.now(),
        **changes,
    }
    return Report.objects.create(**fields)


def _records(scenario: PreviewScenario) -> dict[str, int]:
    return {
        "tags": FursuitTag.objects.get(fursuit=scenario.fursuit).pk,
        "sessions": scenario.session.pk,
        "credentials": FursuitCatchCredential.objects.get(
            activation=scenario.activation
        ).pk,
    }


def _pages(scenario: PreviewScenario, report: Report) -> list[str]:
    suit = scenario.fursuit.pk
    return [
        console_url("reports"),
        console_url("report", report.pk),
        console_url("players"),
        console_url("player", scenario.owner.pk),
        console_url("player_disable", scenario.owner.pk),
        console_url("suits"),
        console_url("suit", suit),
        console_url("suit_disable", suit),
        *(console_url("suit_records", suit, kind) for kind in _records(scenario)),
        *(
            console_url("suit_record_end", suit, kind, record_id)
            for kind, record_id in _records(scenario).items()
        ),
    ]


def _post_only(scenario: PreviewScenario, report: Report) -> list[str]:
    return [
        console_url("report_close", report.pk),
        console_url("player_enable", scenario.owner.pk),
        console_url("suit_enable", scenario.fursuit.pk),
    ]


# Access and secrets


def test_pages_need_a_staff_session_and_the_page_permission(
    scenario: PreviewScenario,
) -> None:
    """AC3, AC29, AC34: one-step actions answer no GET."""
    report = _suit_report(scenario)
    player = Client()
    player.force_login(User.objects.get(pk=scenario.owner.pk))
    staff, owner = staff_client(), superuser_client()

    for url in (*_pages(scenario, report), *_post_only(scenario, report)):
        for visitor in (Client(), player):
            response = visitor.get(url)
            assert response.headers["Location"] == f"/admin/login/?next={url}"
    for url in _pages(scenario, report):
        assert staff.get(url).status_code == 403, url
        assert owner.get(url).status_code == 200, url
    for url in _post_only(scenario, report):
        assert owner.get(url).status_code == 405, url
    assert audit_events() == []


def test_no_page_shows_a_secret_a_clerk_id_or_a_profile_photo(
    scenario: PreviewScenario,
) -> None:
    """AC23, AC36, AC39: the suit photo is the only outside address."""
    report = _suit_report(scenario)
    tag = FursuitTag.objects.get(fursuit=scenario.fursuit)
    client = superuser_client()

    with patch("operator_console.suits.read_image_url", return_value=PHOTO_URL):
        pages = {
            url: html_of(client.get(url))
            for url in [
                *_pages(scenario, report),
                console_url("report", _player_report(scenario).pk),
            ]
        }

    with_photo = {url for url, html in pages.items() if "<img" in html}
    assert with_photo == {
        console_url("suit", scenario.fursuit.pk),
        console_url("report", report.pk),
    }
    for url, html in pages.items():
        for private in (
            tag.token,
            TOKEN_A,
            scenario.owner.clerk_user_id,
            scenario.catcher.clerk_user_id,
            AVATAR_KEY,
            scenario.fursuit.photo_key,
        ):
            assert private not in html, url
        assets = re.findall(r'(?:src|<link[^>]*href)="([^"]+)"', html)
        outside = [asset for asset in assets if not asset.startswith("/static/")]
        assert outside == ([PHOTO_URL] if url in with_photo else []), url
    assert "Has one" in pages[console_url("player", scenario.owner.pk)]


def test_other_pages_link_to_the_new_pages(scenario: PreviewScenario) -> None:
    """AC5, AC9: the overview, the navigation, and the convention page."""
    client = superuser_client()

    overview = client.get(reverse("admin:index"))
    convention = html_of(client.get(console_url("convention", scenario.convention.pk)))

    links = {item.label: item.url for item in overview.context["navigation"]}
    assert (links["Reports"], links["Players"], links["Suits"]) == (
        console_url("reports"),
        console_url("players"),
        console_url("suits"),
    )
    assert f'href="{console_url("reports")}">Review reports' in html_of(overview)
    assert console_url("player", scenario.catcher.pk) in convention
    assert console_url("suit", scenario.fursuit.pk) in convention


def test_query_counts_do_not_grow_with_rows(scenario: PreviewScenario) -> None:
    """AC37."""
    report = _suit_report(scenario)
    client = managed_client()
    urls = [
        *_pages(scenario, report)[:4],
        *_pages(scenario, report)[5:7],
        *_pages(scenario, report)[8:11],
    ]

    def counts() -> dict[str, int]:
        result: dict[str, int] = {}
        for url in urls:
            with CaptureQueriesContext(connection) as queries:
                assert client.get(url).status_code == 200
            result[url] = len(queries)
        return result

    before = counts()
    now = timezone.now()
    for number in range(3):
        player, _ = create_player(f"console_moderation_{number}")
        create_suit(player)
        _suit_report(scenario, reporter=player)
        ended: dict[str, Any] = {"revoked_at": now, "revocation_reason": "operator"}
        FursuitTag.objects.create(
            fursuit=scenario.fursuit,
            token=str(number) * 43,
            created_version=9 + number,
            **ended,
        )
        create_credential(
            activation=scenario.activation, token=chr(97 + number) * 43, **ended
        )
        create_catch_session(
            activation=scenario.activation,
            started_at=now - datetime.timedelta(hours=1),
            ended_at=now,
            end_reason="owner",
        )

    assert counts() == before


# Lists


def test_the_report_list_puts_open_reports_first_and_filters(
    scenario: PreviewScenario,
) -> None:
    """AC18."""
    now = timezone.now()
    old = _suit_report(scenario, created_at=now - datetime.timedelta(hours=2))
    new = _player_report(scenario, created_at=now - datetime.timedelta(hours=1))
    closed = _suit_report(
        scenario,
        reason="other",
        status="closed",
        resolution="no_action",
        closed_at=now,
        closed_by=scenario.owner,
    )
    client = staff_client(VIEW_REPORT)

    def ids(**query: str) -> list[int]:
        response = client.get(console_url("reports"), query)
        return [row.pk for row in response.context["page"].object_list]

    assert ids() == [new.pk, old.pk, closed.pk]
    assert ids(status="open") == [new.pk, old.pk]
    assert ids(status="closed", target="suit") == [closed.pk]
    assert ids(target="player") == [new.pk]
    assert ids(reason="inappropriate_photo") == [old.pk]
    assert ids(status="unknown", reason="unknown") == [new.pk, old.pk, closed.pk]
    html = html_of(client.get(console_url("reports")))
    assert "Look at &lt;b&gt;this&lt;/b&gt;" in html
    assert f"@{scenario.catcher_profile.handle}" in html


def test_players_are_found_by_a_part_of_a_name_or_an_exact_id() -> None:
    """AC20, AC35."""
    fox, _ = create_player("fox")
    wolf, _ = create_player("wolf", enabled=False)
    PlayerProfile.objects.filter(pk=fox.pk).update(
        handle="ashfox", display_name="Ember"
    )
    PlayerProfile.objects.filter(pk=wolf.pk).update(
        handle="greywolf", display_name="Grey"
    )
    client = staff_client(VIEW_PLAYER)

    def ids(**query: str) -> set[int]:
        response = client.get(console_url("players"), query)
        rows = [row.pk for row in response.context["page"].object_list]
        assert rows == sorted(rows, reverse=True)
        return set(rows) & {fox.pk, wolf.pk}

    assert ids() == {fox.pk, wolf.pk}
    assert ids(q="SHFO") == {fox.pk}
    assert ids(q="@ashfox") == {fox.pk}
    assert ids(q="grey") == {wolf.pk}
    assert ids(q="@") == set()
    assert ids(q=str(fox.pk)) == {fox.pk}
    assert ids(q=fox.clerk_user_id) == set()
    assert ids(state="disabled") == {wolf.pk}
    assert ids(state="enabled", q="grey") == set()


def test_suits_are_found_by_a_part_of_the_name_or_an_exact_id() -> None:
    """AC21, AC35."""
    owner, _ = create_player("suits")
    # The IDs differ, so each ID search proves its own column.
    create_suit(owner)
    marzipan, volt = create_suit(owner), create_suit(owner, enabled=False)
    Fursuit.objects.filter(pk=marzipan.pk).update(name="Marzipan")
    Fursuit.objects.filter(pk=volt.pk).update(name="Volt")
    client = staff_client(VIEW_SUIT)

    def names(**query: str) -> list[str]:
        response = client.get(console_url("suits"), query)
        return [row.name for row in response.context["page"].object_list]

    assert names()[:2] == ["Volt", "Marzipan"]
    assert names(q="zipa") == ["Marzipan"]
    assert names(q=str(marzipan.tailtag_id)) == ["Marzipan"]
    assert "Volt" in names(q=str(volt.pk))
    assert set(names(q=str(owner.pk))) >= {"Volt", "Marzipan"}
    assert names(state="disabled") == ["Volt"]


# Reports


def test_a_report_page_shows_the_snapshot_and_the_target_now(
    scenario: PreviewScenario,
) -> None:
    """AC19, AC22."""
    Fursuit.objects.filter(pk=scenario.fursuit.pk).update(name="New", bio="New bio")
    report = _suit_report(scenario)
    client = managed_client()

    with patch("operator_console.suits.read_image_url", return_value=PHOTO_URL) as read:
        html = html_of(client.get(console_url("report", report.pk)))
        client.get(console_url("report", report.pk))

    for text in ("Name back then", "Bio back then", "New bio", "Current photo"):
        assert text in html
    assert "Look at &lt;b&gt;this&lt;/b&gt;" in html
    assert PHOTO_URL in html
    assert read.call_count == 2
    disable = console_url("suit_disable", scenario.fursuit.pk)
    assert f'href="{disable}?report={report.pk}" data-confirm' in html
    assert f'action="{console_url("report_close", report.pk)}"' in html


def test_a_report_viewer_sees_no_target_details_or_controls(
    scenario: PreviewScenario,
) -> None:
    """AC29: the target needs its own view permission."""
    Fursuit.objects.filter(pk=scenario.fursuit.pk).update(name="New", bio="New bio")
    client = staff_client(VIEW_REPORT)

    suit = client.get(console_url("report", _suit_report(scenario).pk))
    player = client.get(console_url("report", _player_report(scenario).pk))

    for response in (suit, player):
        html = html_of(response)
        assert response.status_code == 200
        for hidden in ("Act on this report", "Audit history", "<img", " now</h2>"):
            assert hidden not in html
    assert "New bio" not in html_of(suit)
    assert str(scenario.catcher_profile.display_name) not in html_of(player)


@pytest.mark.parametrize("kind", ["suit", "player"])
def test_disable_and_close_are_two_audited_steps_on_one_page(
    scenario: PreviewScenario, kind: str
) -> None:
    """AC19, AC30, AC34: the disable step returns to the report."""
    if kind == "suit":
        report, record_id = _suit_report(scenario), scenario.fursuit.pk
        action = OperatorAction.SET_FURSUIT_ENABLED
        target = OperatorTargetType.FURSUIT
    else:
        report, record_id = _player_report(scenario), scenario.catcher.pk
        action = OperatorAction.SET_PROFILE_ENABLED
        target = OperatorTargetType.PLAYER_PROFILE
    client = managed_client()
    page = console_url("report", report.pk)
    url = console_url(f"{kind}_disable", record_id)

    confirmation = html_of(client.get(url, {"report": str(report.pk)}))
    disabled = client.post(url, {"report": str(report.pk)})
    report.refresh_from_db()
    status_after_disable = report.status
    after = html_of(client.get(page))
    closed = client.post(
        console_url("report_close", report.pk), {"resolution": "action_taken"}
    )

    report.refresh_from_db()
    assert f'name="report" value="{report.pk}"' in confirmation
    assert f'href="{page}" data-cancel' in confirmation
    assert disabled.headers["Location"] == closed.headers["Location"] == page
    assert status_after_disable == "open"
    assert "Disabled" in after and url not in after
    assert (report.status, report.resolution) == ("closed", "action_taken")
    assert report.closed_by is not None
    final = html_of(client.get(page))
    assert "Action taken" in final
    assert console_url("report_close", report.pk) not in final
    assert audit_events() == [
        (action, "operator", "succeeded", target, record_id),
        (
            OperatorAction.CLOSE_REPORT,
            "operator",
            "succeeded",
            OperatorTargetType.REPORT,
            report.pk,
        ),
    ]


@pytest.mark.parametrize("origin", ["other", "missing", "text", "hidden"])
def test_a_wrong_report_origin_returns_to_the_record(
    scenario: PreviewScenario, origin: str
) -> None:
    """AC31: the origin must be a report about this record that the user can view."""
    url = console_url("suit_disable", scenario.fursuit.pk)
    values = {
        "other": str(_player_report(scenario).pk),
        "missing": str(MISSING_ID),
        "text": "https://example.test/",
        "hidden": str(_suit_report(scenario).pk),
    }
    permissions = () if origin == "hidden" else (VIEW_REPORT,)

    response = staff_client(SET_SUIT, *permissions).post(
        url, {"report": values[origin]}
    )

    assert response.headers["Location"] == console_url("suit", scenario.fursuit.pk)


def test_refused_and_denied_report_closes(scenario: PreviewScenario) -> None:
    """AC30 to AC32."""
    report = _suit_report(scenario)
    url = console_url("report_close", report.pk)
    client, viewer = staff_client(CLOSE_REPORT), staff_client(VIEW_REPORT)

    denied = viewer.post(url, {"resolution": "no_action"})
    unknown = client.post(url, {"resolution": "deleted"})
    report.refresh_from_db()
    still_open = report.status
    closed = client.post(url, {"resolution": "no_action"})
    repeated = client.post(url, {"resolution": "action_taken"})
    missing = client.post(
        console_url("report_close", MISSING_ID), {"resolution": "no_action"}
    )

    report.refresh_from_db()
    assert denied.status_code == 403
    assert "Choose how to close" in messages_of(unknown)[-1]
    assert still_open == "open"
    assert messages_of(closed)[-1] == "The report is closed."
    assert "already closed" in messages_of(repeated)[-1]
    assert report.resolution == "no_action"
    assert missing.headers["Location"] == console_url("reports")
    assert [(event[2], event[4]) for event in audit_events()] == [
        ("denied", report.pk),
        ("rejected", report.pk),
        ("succeeded", report.pk),
        ("rejected", report.pk),
        ("rejected", MISSING_ID),
    ]


# Players and suits


@pytest.mark.parametrize("kind", ["player", "suit"])
def test_a_record_turns_off_with_a_confirmation_and_on_without_one(
    scenario: PreviewScenario, kind: str
) -> None:
    """AC20, AC21, AC30 to AC32, AC34."""
    if kind == "player":
        record_id, view, change = scenario.owner.pk, VIEW_PLAYER, SET_PLAYER
        record: PlayerProfile | Fursuit = scenario.owner_profile
        action = OperatorAction.SET_PROFILE_ENABLED
        target = OperatorTargetType.PLAYER_PROFILE
    else:
        record_id, view, change = scenario.fursuit.pk, VIEW_SUIT, SET_SUIT
        record = scenario.fursuit
        action = OperatorAction.SET_FURSUIT_ENABLED
        target = OperatorTargetType.FURSUIT
    page = console_url(kind, record_id)
    disable = console_url(f"{kind}_disable", record_id)
    enable = console_url(f"{kind}_enable", record_id)
    operator, viewer = staff_client(change), staff_client(view)

    def enabled() -> bool:
        record.refresh_from_db()
        return record.is_enabled

    viewer_page = html_of(viewer.get(page))
    denied = [viewer.post(url).status_code for url in (disable, enable)]
    confirmation = html_of(operator.get(disable))
    before = enabled()
    off = operator.post(disable)
    after_off = enabled()
    repeated = operator.post(disable)
    disabled_page = html_of(operator.get(page))
    on = operator.post(enable)
    missing = operator.post(console_url(f"{kind}_disable", MISSING_ID))

    assert "Change state" not in viewer_page
    assert denied == [403, 403]
    assert "end now, and" in confirmation and "catch codes" in confirmation
    assert (before, after_off, enabled()) == (True, False, True)
    assert off.headers["Location"] == on.headers["Location"] == page
    assert "is already disabled. Nothing changed." in messages_of(repeated)[-1]
    assert f'action="{enable}"' in disabled_page and disable not in disabled_page
    assert missing.headers["Location"] == console_url(f"{kind}s")
    assert "no longer exists" in messages_of(missing)[-1]
    scenario.session.refresh_from_db()
    assert scenario.session.ended_at is not None
    assert audit_events() == [
        (action, "unauthorized_actor", "denied", target, record_id),
        (action, "unauthorized_actor", "denied", target, record_id),
        (action, "operator", "succeeded", target, record_id),
        (action, "operator", "rejected", target, record_id),
        (action, "operator", "succeeded", target, record_id),
        (action, "operator", "rejected", target, MISSING_ID),
    ]


@pytest.mark.parametrize(
    ("kind", "permission", "action", "target"),
    [
        (
            "tags",
            "fursuits.revoke_fursuit_tag",
            OperatorAction.REVOKE_FURSUIT_TAG,
            OperatorTargetType.FURSUIT_TAG,
        ),
        (
            "sessions",
            "conventions.terminate_catch_session",
            OperatorAction.TERMINATE_CATCH_SESSION,
            OperatorTargetType.FURSUIT_CATCH_SESSION,
        ),
        (
            "credentials",
            "conventions.revoke_catch_credential",
            OperatorAction.REVOKE_CATCH_CREDENTIAL,
            OperatorTargetType.FURSUIT_CATCH_CREDENTIAL,
        ),
    ],
)
def test_ending_a_tag_session_or_credential(
    scenario: PreviewScenario,
    kind: str,
    permission: str,
    action: OperatorAction,
    target: OperatorTargetType,
) -> None:
    """AC21, AC30 to AC32, AC34: denied, wrong suit, succeeded, and repeated."""
    suit = scenario.fursuit.pk
    other = create_suit(scenario.catcher).pk
    record_id = _records(scenario)[kind]
    url = console_url("suit_record_end", suit, kind, record_id)
    operator, viewer = staff_client(VIEW_SUIT, permission), staff_client(VIEW_SUIT)

    def is_current() -> bool:
        if kind == "tags":
            return FursuitTag.objects.get(pk=record_id).revoked_at is None
        if kind == "sessions":
            return FursuitCatchSession.objects.get(pk=record_id).ended_at is None
        return FursuitCatchCredential.objects.get(pk=record_id).revoked_at is None

    page = html_of(operator.get(console_url("suit", suit)))
    confirmation = operator.get(url)
    denied = (viewer.get(url).status_code, viewer.post(url).status_code)
    wrong = operator.post(console_url("suit_record_end", other, kind, record_id))
    still_current = is_current()
    ended = operator.post(url)
    repeated = operator.post(url)

    assert f'href="{url}" data-confirm' in page
    assert confirmation.status_code == 200
    assert denied == (403, 403)
    assert "Nothing changed." in messages_of(wrong)[0]
    assert still_current
    assert ended.headers["Location"] == console_url("suit", suit)
    assert not is_current()
    assert "Nothing changed." in messages_of(repeated)[-1]
    assert url not in html_of(operator.get(console_url("suit", suit)))
    row = (target, record_id)
    assert audit_events() == [
        (action, "unauthorized_actor", "denied", *row),
        (action, "operator", "rejected", *row),
        (action, "operator", "succeeded", *row),
        (action, "operator", "rejected", *row),
    ]


def test_the_suit_page_shows_current_records_first_and_hides_other_areas(
    scenario: PreviewScenario,
) -> None:
    """AC21, AC29, AC38: each table and each convention name has its permission."""
    ended_at = timezone.now() + datetime.timedelta(minutes=5)
    for number in range(5):
        create_catch_session(
            activation=scenario.activation,
            ended_at=ended_at + datetime.timedelta(minutes=number),
            end_reason="operator",
        )
    url = console_url("suit", scenario.fursuit.pk)
    every = console_url("suit_records", scenario.fursuit.pk, "sessions")

    response = managed_client().get(url)
    limited = html_of(
        staff_client(VIEW_SUIT, "conventions.view_fursuitcatchsession").get(url)
    )
    bare_client = staff_client(VIEW_SUIT)
    bare = html_of(bare_client.get(url))

    tables = {table.kind.title: table for table in response.context["tables"]}
    assert list(tables) == ["Tags", "Catch sessions", "Catch credentials"]
    # A viewer without the action permission gets no control.
    assert "data-confirm" in html_of(response) and "data-confirm" not in limited
    sessions = tables["Catch sessions"]
    assert (sessions.count, len(sessions.rows)) == (6, 5)
    assert [row.state for row in sessions.rows] == ["Live", *["Ended"] * 4]
    assert sessions.rows[0].name == scenario.convention.name
    html = html_of(response)
    assert every in html
    assert " local</div>" in html
    assert "Catch sessions" in limited and "Tags" not in limited
    assert scenario.convention.name not in limited
    assert f"Convention {scenario.convention.pk}" in limited
    assert "Catch sessions" not in bare
    assert bare_client.get(every).status_code == 403
    full = managed_client().get(every)
    assert len(full.context["table"].rows) == 6
    unknown = console_url("suit_records", scenario.fursuit.pk, "photos")
    assert managed_client().get(unknown).status_code == 404


def test_the_suit_page_loads_when_the_photo_link_fails(
    scenario: PreviewScenario, caplog: pytest.LogCaptureFixture
) -> None:
    """AC22."""
    client = managed_client()

    with patch(
        "operator_console.suits.read_image_url",
        side_effect=OSError(scenario.fursuit.photo_key),
    ):
        pages = [
            client.get(console_url("suit", scenario.fursuit.pk)),
            client.get(console_url("report", _suit_report(scenario).pk)),
        ]

    for response in pages:
        assert response.status_code == 200
        assert "The photo cannot load now." in html_of(response)
        assert scenario.fursuit.photo_key not in caplog.text
        assert "Suit photo link is unavailable." in caplog.text
        assert "Disable suit" in html_of(response)


def test_an_open_session_shows_when_it_expires(scenario: PreviewScenario) -> None:
    """AC21: an expired session is not live, but an operator can still end it."""
    url = console_url("suit", scenario.fursuit.pk)
    client = managed_client()
    past = datetime.datetime(2026, 7, 2, 14, 0, tzinfo=datetime.UTC)

    live = html_of(client.get(url))
    FursuitCatchSession.objects.filter(pk=scenario.session.pk).update(
        started_at=past - datetime.timedelta(hours=12), expires_at=past
    )
    expired = html_of(client.get(url))

    assert "Expires " in live
    assert 'Expired <span class="nowrap">07-02-2026 14:00 UTC' in expired
    assert "07-02-2026 10:00 local" in expired
    assert "End session" in expired


def test_the_suit_page_says_when_the_owner_is_disabled(
    scenario: PreviewScenario,
) -> None:
    """AC29: the owner state belongs to the player pages."""
    url = console_url("suit", scenario.fursuit.pk)
    clients = (managed_client(), staff_client(VIEW_SUIT))
    enabled = [html_of(client.get(url)) for client in clients]
    PlayerProfile.objects.filter(pk=scenario.owner.pk).update(is_enabled=False)

    disabled = [html_of(client.get(url)) for client in clients]

    assert ["Owner disabled" in html for html in (*enabled, *disabled)] == [
        False,
        False,
        True,
        False,
    ]


def test_a_player_without_a_name_still_has_a_page() -> None:
    """AC20: an account that stopped before onboarding."""
    player, _ = create_player("unfinished")
    PlayerProfile.objects.filter(pk=player.pk).update(
        handle=None, display_name=None, onboarding_completed_at=None
    )
    convention_client = managed_client()

    html = html_of(convention_client.get(console_url("player", player.pk)))

    assert f"TailTag user {player.pk}</h1>" in html
    assert "Not complete" in html
    assert not ConventionEnrollment.objects.filter(user=player).exists()


def test_moderation_actions_need_a_csrf_token(scenario: PreviewScenario) -> None:
    """AC30."""
    report = _suit_report(scenario)
    client = Client(enforce_csrf_checks=True)
    client.force_login(
        User.objects.create_superuser("csrf_owner", password="pw-1-safe")
    )

    for url in (
        console_url("report_close", report.pk),
        console_url("suit_disable", scenario.fursuit.pk),
        console_url("player_enable", scenario.owner.pk),
    ):
        assert client.post(url, {"resolution": "no_action"}).status_code == 403
    assert audit_events() == []
