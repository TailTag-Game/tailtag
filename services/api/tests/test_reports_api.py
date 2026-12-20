"""Player reports: the API, its limits, hiding, cleanup, and deletion (#567).

The criteria are AC12 to AC21 and AC28 to AC30 in .refinement/567.md.
"""

from __future__ import annotations

import datetime
from collections.abc import Iterator
from io import StringIO
from typing import Any

import pytest
import sentry_sdk
from django.core.management import CommandError, call_command
from django.test import Client
from django.utils import timezone

from accounts.deletion import delete_account
from catches.models import Catch, CleanupRun
from config import openapi_components
from fursuits.models import Fursuit
from profiles.models import PlayerProfile
from reports.models import (
    NOTE_MAX_LENGTH,
    PLAYER_REASONS,
    SUIT_REASONS,
    Report,
    ReportReason,
    ReportResolution,
    ReportStatus,
    ReportTarget,
)
from reports.services import REPORT_LIMIT, close_report_as_operator
from tests.account_deletion_test_support import FakeDeleter
from tests.authentication_support import create_test_user
from tests.fursuit_tag_test_support import (
    PreviewScenario,
    create_player,
    create_preview_scenario,
    create_suit,
    owner_client,
)
from tests.observability_test_support import (
    CapturingTransport,
    JsonLogCapture,
    capture_json_stdout,
    identity,
    recorded_outcomes,
    sentry_capturing,
)
from tests.profile_test_support import RecordingStorage

REPORTS_PATH = "/api/reports/"
REQUESTS_PATH = "/api/catches/requests/"
INCOMING_PATH = "/api/catches/incoming-requests/"
HISTORY_PATH = "/api/catches/"
SIGNAL = "tailtag.reports.created"
RECEIVED = {"status": "received"}

pytestmark = pytest.mark.django_db


@pytest.fixture(autouse=True)
def gate_on(settings: Any) -> None:
    settings.CATCH_REQUESTS_ENABLED = True


@pytest.fixture
def telemetry() -> Iterator[tuple[JsonLogCapture, CapturingTransport]]:
    with sentry_capturing(identity()) as transport, capture_json_stdout() as logs:
        yield logs, transport


# --- Helpers ------------------------------------------------------------------


def _report(scenario: PreviewScenario, *, as_owner: bool = False, **body: Any) -> Any:
    client = owner_client(scenario.owner) if as_owner else scenario.catcher_client()
    return client.post(REPORTS_PATH, body, content_type="application/json")


def _request_id(scenario: PreviewScenario) -> int:
    response = scenario.catcher_client().post(
        REQUESTS_PATH, {"payload": scenario.payload}, content_type="application/json"
    )
    assert response.status_code == 201, response.content
    return int(response.json()["request"]["id"])


def _catch(scenario: PreviewScenario) -> Catch:
    return Catch.objects.create(
        catcher_user=scenario.catcher,
        fursuit=scenario.fursuit,
        convention=scenario.convention,
        activation=scenario.activation,
        catch_session=scenario.session,
    )


def _closed(report: Report) -> None:
    operator = create_test_user()
    assert close_report_as_operator(
        report_id=report.pk, resolution=ReportResolution.NO_ACTION, operator=operator
    ).changed


# --- AC12 to AC16, AC20, AC21: each source stores one report ---------------------


@pytest.mark.parametrize(
    ("target", "source", "reason"),
    [
        ("suit", "tag_payload", "inappropriate_photo"),
        ("suit", "catch_request_id", "impersonation"),
        ("suit", "catch_id", "under_18"),
        ("player", "catch_request_id", "harassment"),
    ],
)
def test_each_source_stores_one_report_on_the_server_found_target(
    target: str,
    source: str,
    reason: str,
    telemetry: tuple[JsonLogCapture, CapturingTransport],
) -> None:
    """AC13, AC16, AC20, AC21: one row, the snapshot, and a private outcome."""
    scenario = create_preview_scenario(f"source_{target}_{source}")
    builders = {
        "tag_payload": lambda: scenario.payload,
        "catch_request_id": lambda: _request_id(scenario),
        "catch_id": lambda: _catch(scenario).pk,
    }
    note = "  SentinelNote  "
    as_owner = target == "player"

    response = _report(
        scenario,
        as_owner=as_owner,
        target=target,
        reason=reason,
        note=note,
        **{source: builders[source]()},
    )

    assert (response.status_code, response.json()) == (201, RECEIVED)
    report = Report.objects.get()
    expected_reporter = scenario.owner if as_owner else scenario.catcher
    assert report.reporter_id == expected_reporter.pk
    assert (report.target_type, report.reason, report.note) == (
        target,
        reason,
        "SentinelNote",
    )
    assert report.status == ReportStatus.OPEN
    if target == "suit":
        assert (report.fursuit_id, report.player_profile_id) == (
            scenario.fursuit.pk,
            None,
        )
        assert report.snapshot == scenario.fursuit.name
    else:
        profile = scenario.catcher_profile
        assert (report.fursuit_id, report.player_profile_id) == (None, profile.pk)
        assert report.snapshot == f"{profile.handle} ({profile.display_name})"
    logs, transport = telemetry
    assert (SIGNAL, "succeeded", reason) in recorded_outcomes(logs, transport)
    sentry_sdk.flush()
    emitted = logs.text + transport.serialized()
    for private in (
        "SentinelNote",
        scenario.fursuit.name,
        str(scenario.catcher_profile.handle),
        str(scenario.owner_profile.handle),
        report.snapshot,
    ):
        assert private not in emitted, private


def test_the_openapi_mirrors_match_the_model_values() -> None:
    """AC21: the schema components list the model's targets, reasons, and limit."""
    assert openapi_components.REPORT_TARGETS == tuple(ReportTarget.values)
    assert openapi_components.REPORT_REASONS == tuple(ReportReason.values)
    assert openapi_components.REPORT_NOTE_MAX_LENGTH == NOTE_MAX_LENGTH
    assert set(SUIT_REASONS) | set(PLAYER_REASONS) == set(ReportReason)


# --- AC13 to AC15: refused bodies and sources ------------------------------------


@pytest.mark.parametrize(
    "body",
    [
        {"target": "suit", "reason": "harassment", "catch_id": 1},
        {"target": "player", "reason": "inappropriate_photo", "catch_request_id": 1},
        {"target": "player", "reason": "other", "catch_id": 1},
        {"target": "suit", "reason": "other"},
        {"target": "suit", "reason": "other", "catch_id": 1, "catch_request_id": 1},
        {"target": "suit", "reason": "other", "catch_id": 1, "fursuit_id": 1},
        {"target": "suit", "reason": "other", "catch_id": 1, "note": "x" * 501},
        ["not", "an", "object"],
        "{",
    ],
)
def test_an_invalid_body_returns_400_and_saves_nothing(
    body: Any, telemetry: tuple[JsonLogCapture, CapturingTransport]
) -> None:
    """AC13, AC14, AC15: a wrong reason, source, field, or note is refused."""
    user, _ = create_player("invalid_body")

    response = owner_client(user).post(
        REPORTS_PATH, body, content_type="application/json"
    )

    assert response.status_code == 400
    assert response.json()["code"] == "invalid_report"
    assert not Report.objects.exists()
    logs, transport = telemetry
    assert recorded_outcomes(logs, transport) == [
        (SIGNAL, "rejected", "report_invalid")
    ]


def test_an_anonymous_caller_is_refused() -> None:
    """AC13: only a signed-in player can report."""
    response = Client().post(
        REPORTS_PATH,
        {"target": "suit", "reason": "other", "catch_id": 1},
        content_type="application/json",
    )

    assert response.status_code == 401
    assert not Report.objects.exists()


def test_a_note_of_exactly_the_limit_is_kept() -> None:
    """AC15: 500 characters is the limit, not one less."""
    scenario = create_preview_scenario("note_limit")

    response = _report(
        scenario,
        target="suit",
        reason="other",
        catch_id=_catch(scenario).pk,
        note="n" * NOTE_MAX_LENGTH,
    )

    assert response.status_code == 201
    assert len(Report.objects.get().note) == NOTE_MAX_LENGTH


def _foreign_request(scenario: PreviewScenario) -> dict[str, Any]:
    other = create_preview_scenario(f"{scenario.fursuit.pk}_other")
    return {"catch_request_id": _request_id(other)}


def _foreign_catch(scenario: PreviewScenario) -> dict[str, Any]:
    other = create_preview_scenario(f"{scenario.fursuit.pk}_other")
    return {"catch_id": _catch(other).pk}


def _disabled_tag(scenario: PreviewScenario) -> dict[str, Any]:
    Fursuit.objects.filter(pk=scenario.fursuit.pk).update(is_enabled=False)
    return {"tag_payload": scenario.payload}


def _closed_window(scenario: PreviewScenario) -> dict[str, Any]:
    request_id = _request_id(scenario)
    scenario.convention.review_deadline_at = timezone.now()
    scenario.convention.save(update_fields=["review_deadline_at"])
    return {"catch_request_id": request_id}


def _ineligible_caller(scenario: PreviewScenario) -> dict[str, Any]:
    request_id = _request_id(scenario)
    PlayerProfile.objects.filter(pk=scenario.catcher_profile.pk).update(
        is_enabled=False
    )
    return {"catch_request_id": request_id}


def _hidden_suit_in_history(scenario: PreviewScenario) -> dict[str, Any]:
    catch_id = _catch(scenario).pk
    PlayerProfile.objects.filter(pk=scenario.owner_profile.pk).update(is_enabled=False)
    return {"catch_id": catch_id}


def _hidden_player(scenario: PreviewScenario) -> dict[str, Any]:
    request_id = _request_id(scenario)
    PlayerProfile.objects.filter(pk=scenario.catcher_profile.pk).update(
        is_enabled=False
    )
    return {"catch_request_id": request_id}


@pytest.mark.parametrize(
    ("target", "source"),
    [
        ("suit", _foreign_request),
        ("suit", _foreign_catch),
        ("suit", _disabled_tag),
        ("suit", _closed_window),
        ("suit", _ineligible_caller),
        ("player", _foreign_request),
        ("suit", _hidden_suit_in_history),
        ("player", _hidden_player),
    ],
)
def test_a_failed_source_check_returns_404_and_saves_nothing(
    target: str, source: Any
) -> None:
    """AC13: the caller must hold the source, as on the screen it came from."""
    scenario = create_preview_scenario(f"failed_{target}_{source.__name__}")
    body = source(scenario)

    response = _report(
        scenario, as_owner=target == "player", target=target, reason="other", **body
    )

    assert response.status_code == 404
    assert response.json()["code"] == "report_target_unavailable"
    assert not Report.objects.exists()


@pytest.mark.parametrize(
    ("target", "source", "expected"),
    [
        ("suit", "tag_payload", 404),
        ("suit", "catch_request_id", 404),
        ("player", "catch_request_id", 404),
        ("suit", "catch_id", 201),
    ],
)
def test_the_request_gate_turns_off_the_request_sources_only(
    target: str, source: str, expected: int, settings: Any
) -> None:
    """AC13, G15: with the gate off, those screens are gone. History stays."""
    scenario = create_preview_scenario(f"gate_{target}_{source}")
    value = {
        "tag_payload": scenario.payload,
        "catch_request_id": _request_id(scenario),
        "catch_id": _catch(scenario).pk,
    }[source]
    settings.CATCH_REQUESTS_ENABLED = False

    response = _report(
        scenario,
        as_owner=target == "player",
        target=target,
        reason="other",
        **{source: value},
    )

    assert response.status_code == expected
    assert Report.objects.count() == (1 if expected == 201 else 0)


def test_a_player_cannot_report_their_own_suit(
    telemetry: tuple[JsonLogCapture, CapturingTransport],
) -> None:
    """AC17: the owner scanning their own tag gets 409 and nothing is saved."""
    scenario = create_preview_scenario("self_report")
    scenario.owner_enrollment.is_active = True
    scenario.owner_enrollment.save(update_fields=["is_active", "updated_at"])

    response = _report(
        scenario,
        as_owner=True,
        target="suit",
        reason="other",
        tag_payload=scenario.payload,
    )

    assert response.status_code == 409
    assert response.json()["code"] == "self_report_not_allowed"
    assert not Report.objects.exists()
    logs, transport = telemetry
    assert recorded_outcomes(logs, transport) == [(SIGNAL, "rejected", "self_report")]


# --- AC18, AC19: repeats and the limit -------------------------------------------


def test_a_repeat_counts_once_until_an_operator_closes_the_report(
    telemetry: tuple[JsonLogCapture, CapturingTransport],
) -> None:
    """AC18: 201, then 200 with no new row, then 201 after the close."""
    scenario = create_preview_scenario("repeat")
    body: dict[str, Any] = {
        "target": "suit",
        "reason": "other",
        "catch_id": _catch(scenario).pk,
    }

    first = _report(scenario, **body)
    repeat_body: dict[str, Any] = {**body, "reason": "impersonation"}
    repeat = _report(scenario, **repeat_body)
    count_while_open = Report.objects.count()
    _closed(Report.objects.get())
    after_close = _report(scenario, **body)

    assert [first.status_code, repeat.status_code, after_close.status_code] == [
        201,
        200,
        201,
    ]
    assert repeat.json() == RECEIVED
    assert count_while_open == 1
    assert Report.objects.count() == 2
    logs, transport = telemetry
    assert recorded_outcomes(logs, transport) == [
        (SIGNAL, "succeeded", "other"),
        (SIGNAL, "already_pending", "impersonation"),
        (SIGNAL, "succeeded", "other"),
    ]


def test_the_limit_refuses_a_new_report_but_not_a_repeat() -> None:
    """AC19: 20 new reports in 24 hours, then 429 with Retry-After."""
    scenario = create_preview_scenario("limit")
    other = create_preview_scenario("limit_other")
    operator = create_test_user()
    now = timezone.now()
    Report.objects.create(
        reporter=scenario.catcher,
        target_type=ReportTarget.SUIT,
        fursuit=scenario.fursuit,
        reason=ReportReason.OTHER,
        snapshot="open",
        created_at=now - datetime.timedelta(hours=1),
    )
    Report.objects.bulk_create(
        Report(
            reporter=scenario.catcher,
            target_type=ReportTarget.SUIT,
            fursuit=other.fursuit,
            reason=ReportReason.OTHER,
            snapshot="closed",
            created_at=now - datetime.timedelta(hours=2, minutes=index),
            status=ReportStatus.CLOSED,
            resolution=ReportResolution.NO_ACTION,
            closed_at=now,
            closed_by=operator,
        )
        for index in range(REPORT_LIMIT - 1)
    )
    # Outside the 24 hours: it does not count.
    Report.objects.create(
        reporter=scenario.catcher,
        target_type=ReportTarget.SUIT,
        fursuit=other.fursuit,
        reason=ReportReason.OTHER,
        snapshot="old",
        created_at=now - datetime.timedelta(hours=25),
        status=ReportStatus.CLOSED,
        resolution=ReportResolution.NO_ACTION,
        closed_at=now,
        closed_by=operator,
    )
    repeat = _report(
        scenario, target="suit", reason="other", tag_payload=scenario.payload
    )
    other_catch = Catch.objects.create(
        catcher_user=scenario.catcher,
        fursuit=other.fursuit,
        convention=other.convention,
        activation=other.activation,
        catch_session=other.session,
    )
    refused = _report(scenario, target="suit", reason="other", catch_id=other_catch.pk)

    assert repeat.status_code == 200
    assert refused.status_code == 429
    body = refused.json()
    assert body["code"] == "rate_limited"
    # The oldest counted report is 2 hours and 18 minutes old.
    expected = (24 * 60 - 138) * 60
    assert expected - 60 <= body["retry_after_seconds"] <= expected
    assert refused["Retry-After"] == str(body["retry_after_seconds"])
    assert Report.objects.count() == REPORT_LIMIT + 1


# --- AC28: unavailable suits and players -----------------------------------------


@pytest.mark.parametrize("disable", ["suit", "owner"])
def test_other_players_see_an_unavailable_suit_without_its_name_or_photo(
    disable: str,
) -> None:
    """AC28: catch history and sent requests hide a disabled suit."""
    scenario = create_preview_scenario(f"hidden_{disable}")
    _request_id(scenario)
    _catch(scenario)
    if disable == "suit":
        Fursuit.objects.filter(pk=scenario.fursuit.pk).update(is_enabled=False)
    else:
        PlayerProfile.objects.filter(pk=scenario.owner_profile.pk).update(
            is_enabled=False
        )
    client = scenario.catcher_client()

    history = client.get(HISTORY_PATH).json()["results"][0]["fursuit"]
    sent = client.get(REQUESTS_PATH).json()["results"][0]["fursuit"]

    assert history == {
        "id": scenario.fursuit.pk,
        "available": False,
        "name": None,
        "bio": None,
        "photo_url": None,
    }
    assert (sent["available"], sent["name"], sent["photo_url"]) == (False, None, None)


def test_the_owner_sees_an_unavailable_player_without_a_name() -> None:
    """AC28: the owner's review list hides a disabled player's handle and name."""
    scenario = create_preview_scenario("hidden_player")
    _request_id(scenario)
    PlayerProfile.objects.filter(pk=scenario.catcher_profile.pk).update(
        is_enabled=False
    )

    rows = owner_client(scenario.owner).get(INCOMING_PATH).json()["results"]

    assert rows[0]["player"] == {
        "available": False,
        "display_name": None,
        "handle": None,
    }
    assert rows[0]["fursuit"]["available"] is True


# --- AC29: retention -------------------------------------------------------------


def test_cleanup_deletes_closed_reports_after_30_days_and_keeps_the_rest() -> None:
    """AC29: the daily job removes old closed reports and counts them."""
    scenario = create_preview_scenario("retention")
    operator = create_test_user()
    now = timezone.now()

    def make(*, closed_days_ago: int | None) -> Report:
        closed = closed_days_ago is not None
        return Report.objects.create(
            reporter=create_test_user(),
            target_type=ReportTarget.SUIT,
            fursuit=scenario.fursuit,
            reason=ReportReason.OTHER,
            snapshot="retention",
            created_at=now - datetime.timedelta(days=40),
            status=ReportStatus.CLOSED if closed else ReportStatus.OPEN,
            resolution=ReportResolution.NO_ACTION if closed else None,
            closed_at=(
                now - datetime.timedelta(days=closed_days_ago) if closed else None
            ),
            closed_by=operator if closed else None,
        )

    old = make(closed_days_ago=31)
    recent = make(closed_days_ago=29)
    still_open = make(closed_days_ago=None)

    call_command("cleanup_catch_requests", stdout=StringIO())

    remaining = set(Report.objects.values_list("pk", flat=True))
    assert old.pk not in remaining
    assert {recent.pk, still_open.pk} <= remaining
    assert CleanupRun.objects.get().deleted_reports == 1


def test_a_report_cleanup_failure_fails_the_run(monkeypatch: Any) -> None:
    """AC29: the run record says failed, the job exits 1, and nothing is lost."""

    def fail() -> int:
        raise RuntimeError("synthetic report cleanup failure")

    monkeypatch.setattr("catches.request_cleanup.delete_expired_reports", fail)

    with pytest.raises(CommandError):
        call_command("cleanup_catch_requests", stdout=StringIO())

    run = CleanupRun.objects.get()
    assert (run.outcome, run.deleted_reports) == ("failed", 0)


# --- AC30: account deletion ------------------------------------------------------


@pytest.mark.django_db(transaction=True)
def test_account_deletion_removes_reports_by_and_about_the_player() -> None:
    """AC30: reports made, reports on the profile, and reports on the suits go."""
    deleted, deleted_profile = create_player("deleted_reporter")
    other, other_profile = create_player("other_reporter")
    deleted_suit = create_suit(deleted)
    other_suit = create_suit(other)
    now = timezone.now()

    def make(reporter: Any, *, suit: Fursuit | None = None, profile: Any = None) -> int:
        return Report.objects.create(
            reporter=reporter,
            target_type=ReportTarget.SUIT if suit else ReportTarget.PLAYER,
            fursuit=suit,
            player_profile=profile,
            reason=ReportReason.OTHER,
            snapshot="deletion",
            created_at=now,
        ).pk

    made = make(deleted, suit=other_suit)
    about_suit = make(other, suit=deleted_suit)
    about_profile = make(other, profile=deleted_profile)
    kept = make(other, profile=other_profile)

    delete_account(
        deleted.clerk_user_id, storage=RecordingStorage(), deleter=FakeDeleter()
    )

    remaining = set(Report.objects.values_list("pk", flat=True))
    assert remaining == {kept}
    assert not {made, about_suit, about_profile} & remaining
