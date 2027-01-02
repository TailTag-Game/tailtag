"""Player events for catches, and their read marks (#687).

The criteria are in the refinement of #687. They keep the numbers of #575.
"""

from __future__ import annotations

import datetime
from collections.abc import Callable
from typing import Any

import pytest
import yaml
from django.db import IntegrityError, connection, transaction
from django.db.models import F
from django.test import Client
from django.test.utils import CaptureQueriesContext
from django.utils import timezone

from accounts.models import User
from catches import catch_requests, request_actions
from catches.catch_requests import submit_catch_request
from catches.models import Catch, CatchRequest, CatchRequestState
from catches.request_invalidation import invalidate_request_as_operator
from catches.request_protections import SubmissionRefusedError
from catches.services import confirm_catch, remove_catch_as_operator
from catches.tag_preview import TagPreviewTargetUnavailableError
from config import openapi_components
from conventions.models import Convention
from conventions.review_deadline import database_now
from fursuits.models import Fursuit
from player_events.models import PlayerEvent, PlayerEventKind
from player_events.services import visible_events
from profiles.models import PlayerProfile
from tests.catch_test_support import create_catch_confirmation_scenario
from tests.fursuit_activation_test_support import create_activation_row
from tests.fursuit_catch_session_test_support import create_catch_session
from tests.fursuit_tag_test_support import (
    PreviewScenario,
    create_player,
    create_preview_scenario,
    create_suit,
    owner_client,
    read_payload,
)
from tests.player_event_test_support import create_event

READ_PATH = "/api/events/read/"
TEN_SECONDS = datetime.timedelta(seconds=10)
REQUESTED = PlayerEventKind.CATCH_REQUESTED
AUTOMATIC = PlayerEventKind.CATCH_AUTOMATIC
APPROVED = PlayerEventKind.CATCH_APPROVED
DECLINED = PlayerEventKind.CATCH_DECLINED
SESSION = PlayerEventKind.SESSION_ENDING

pytestmark = pytest.mark.django_db


@pytest.fixture(autouse=True)
def gate_on(settings: Any) -> None:
    settings.CATCH_REQUESTS_ENABLED = True


# --- Helpers ------------------------------------------------------------------


def _scenario(label: str, mode: str = "manual") -> PreviewScenario:
    scenario = create_preview_scenario(f"events_{label}_{mode}")
    Fursuit.objects.filter(pk=scenario.fursuit.pk).update(catch_approval_mode=mode)
    return scenario


def _submit(scenario: PreviewScenario) -> int:
    """Submit one new request after every cooldown, and return its number."""
    _pass_cooldowns()
    result = submit_catch_request(scenario.catcher, payload=scenario.payload)
    assert result.created
    assert result.request is not None
    return result.request.pk


def _pass_cooldowns() -> None:
    long = datetime.timedelta(minutes=11)
    CatchRequest.objects.update(
        requested_at=F("requested_at") - long, declined_at=F("declined_at") - long
    )


def _decline(
    scenario: PreviewScenario, request_id: int, *, block: bool = False
) -> None:
    request_actions.decline(scenario.owner, request_id, block=block)


def _events() -> list[tuple[str, int, int | None, int | None]]:
    """Each event as kind, recipient, request number, and counted declines."""
    return list(
        PlayerEvent.objects.order_by("pk").values_list(
            "kind", "recipient_id", "catch_request_number", "counted_declines"
        )
    )


def _event(
    scenario: PreviewScenario, kind: str, *, number: int = 1, **values: Any
) -> PlayerEvent:
    """Store one visible event directly."""
    session = kind == SESSION.value
    a_minute_ago = timezone.now() - datetime.timedelta(minutes=1)
    defaults: dict[str, Any] = {
        "fursuit": scenario.fursuit,
        "convention": scenario.convention,
        "player_id": None if session else scenario.catcher.pk,
        "catch_request_number": None if session else number,
        "occurred_at": a_minute_ago,
        "visible_at": a_minute_ago,
    }
    return create_event(kind, **{**defaults, **values})


# --- Suiter events ----------------------------------------------------------------


@pytest.mark.parametrize(
    ("mode", "kind"), [("manual", REQUESTED), ("automatic", AUTOMATIC)]
)
def test_a_submission_stores_one_event_for_the_suiter(mode: str, kind: str) -> None:
    """AC1, AC2, AC5: an automatic approval creates no event for the catcher."""
    scenario = _scenario("submit", mode)

    request_id = _submit(scenario)
    repeat = submit_catch_request(scenario.catcher, payload=scenario.payload)

    assert not repeat.created
    event = PlayerEvent.objects.get()
    requested_at = CatchRequest.objects.get(pk=request_id).requested_at
    assert (event.kind, event.recipient_id, event.player_id) == (
        kind,
        scenario.owner.pk,
        scenario.catcher.pk,
    )
    assert (event.fursuit_id, event.convention_id) == (
        scenario.fursuit.pk,
        scenario.convention.pk,
    )
    assert (event.catch_request_number, event.counted_declines) == (request_id, 0)
    assert event.occurred_at == event.visible_at == requested_at
    assert event.is_read is False


@pytest.mark.parametrize("mode", ["manual", "automatic"])
def test_the_event_adds_one_statement_to_a_submission(mode: str) -> None:
    """AC11: the cooldown check already reads the number of counted declines."""
    scenario = _scenario("statements", mode)

    with CaptureQueriesContext(connection) as queries:
        submit_catch_request(scenario.catcher, payload=scenario.payload)

    (statement,) = [
        query["sql"]
        for query in queries.captured_queries
        if PlayerEvent._meta.db_table in query["sql"]
    ]
    assert statement.startswith("INSERT")


def _after_withdrawal(scenario: PreviewScenario, request_id: int) -> None:
    request_actions.withdraw(scenario.catcher, request_id)


def _after_invalidation(scenario: PreviewScenario, request_id: int) -> None:
    assert invalidate_request_as_operator(request_id=request_id).changed


def _after_undone_decline(scenario: PreviewScenario, request_id: int) -> None:
    _decline(scenario, request_id)
    request_actions.undo_decline(scenario.owner, request_id)
    request_actions.withdraw(scenario.catcher, request_id)


def _after_restored_decline(scenario: PreviewScenario, request_id: int) -> None:
    _decline(scenario, request_id, block=True)
    request_actions.restore(scenario.owner, request_id)
    request_actions.unblock(scenario.owner, request_id)
    request_actions.withdraw(scenario.catcher, request_id)


@pytest.mark.parametrize("second_mode", ["manual", "automatic"])
@pytest.mark.parametrize(
    "end_first_request",
    [
        _after_withdrawal,
        _after_invalidation,
        _after_undone_decline,
        _after_restored_decline,
    ],
)
def test_a_new_request_without_a_counted_decline_changes_no_event(
    end_first_request: Callable[[PreviewScenario, int], None], second_mode: str
) -> None:
    """AC2a, AC3, AC4, permanent rule 6: the first event stays as it was."""
    scenario = _scenario(end_first_request.__name__, "manual")
    first = _submit(scenario)
    before = list(PlayerEvent.objects.values())
    assert [event["catch_request_number"] for event in before] == [first]
    end_first_request(scenario, first)
    Fursuit.objects.filter(pk=scenario.fursuit.pk).update(
        catch_approval_mode=second_mode
    )

    second = _submit(scenario)

    assert second != first
    assert list(PlayerEvent.objects.values()) == before


def test_each_counted_decline_allows_one_more_event() -> None:
    """AC4: a later undo takes the allowance back."""
    scenario = _scenario("declines")
    owner = scenario.owner.pk
    first = _submit(scenario)
    _decline(scenario, first)
    second = _submit(scenario)
    suiter_events = [(REQUESTED, owner, first, 0), (REQUESTED, owner, second, 1)]
    assert [event for event in _events() if event[1] == owner] == suiter_events

    _decline(scenario, second)
    request_actions.undo_decline(scenario.owner, second)
    request_actions.withdraw(scenario.catcher, second)
    _submit(scenario)

    assert [event for event in _events() if event[1] == owner] == suiter_events


def _blocked(scenario: PreviewScenario, request_id: int) -> None:
    _decline(scenario, request_id, block=True)
    _pass_cooldowns()


def _cooling_down(scenario: PreviewScenario, request_id: int) -> None:
    _decline(scenario, request_id)


@pytest.mark.parametrize(
    ("refuse", "error"),
    [
        (_blocked, TagPreviewTargetUnavailableError),
        (_cooling_down, SubmissionRefusedError),
    ],
)
def test_a_refusal_after_a_decline_creates_no_suiter_event(
    refuse: Callable[[PreviewScenario, int], None], error: type[Exception]
) -> None:
    """AC3: test_catch_request_api.py covers every other refusal."""
    scenario = _scenario(refuse.__name__)
    refuse(scenario, _submit(scenario))
    before = _events()

    with pytest.raises(error):
        submit_catch_request(scenario.catcher, payload=scenario.payload)

    assert _events() == before


def test_the_player_limit_creates_no_event(settings: Any) -> None:
    """AC3: the second suit meets a full window, and its key is still free."""
    settings.CATCH_REQUEST_LIMIT_COUNT = 1
    scenario = _scenario("limit")
    second_suit = create_suit(scenario.owner)
    create_catch_session(
        activation=create_activation_row(
            fursuit=second_suit, convention=scenario.convention, active=True
        )
    )
    second_payload = read_payload(scenario.owner, second_suit)
    submit_catch_request(scenario.catcher, payload=scenario.payload)
    before = _events()

    with pytest.raises(SubmissionRefusedError) as refused:
        submit_catch_request(scenario.catcher, payload=second_payload)

    assert refused.value.code == "rate_limited"
    assert _events() == before


def test_a_failed_submission_keeps_neither_the_event_nor_the_catch(
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    """AC2, AC3: the event shares the transaction of the submission."""
    scenario = _scenario("failure", "automatic")
    write = catch_requests.record_suiter_event

    def write_then_fail(*args: Any, **kwargs: Any) -> None:
        write(*args, **kwargs)
        assert PlayerEvent.objects.count() == 1
        raise RuntimeError("forced failure")

    monkeypatch.setattr(catch_requests, "record_suiter_event", write_then_fail)

    with pytest.raises(RuntimeError, match="forced failure"):
        submit_catch_request(scenario.catcher, payload=scenario.payload)

    assert not PlayerEvent.objects.exists()
    assert not CatchRequest.objects.exists()
    assert not Catch.objects.exists()


def test_the_database_allows_one_suiter_event_for_each_key() -> None:
    """AC2, permanent rule 6: manual and automatic catches share the key."""
    scenario = _scenario("constraint")
    _event(scenario, REQUESTED, number=1)
    _event(scenario, REQUESTED, number=2, counted_declines=1)

    with (
        pytest.raises(IntegrityError, match="player_events_one_suiter_event"),
        transaction.atomic(),
    ):
        _event(scenario, AUTOMATIC, number=3)


# --- Result events ----------------------------------------------------------------


def test_an_approval_stores_one_event_for_the_catcher() -> None:
    """AC5: a repeated approval creates none."""
    scenario = _scenario("approve")
    request_id = _submit(scenario)

    request_actions.approve(scenario.owner, request_id)
    request_actions.approve(scenario.owner, request_id)

    event = PlayerEvent.objects.get(kind=APPROVED)
    approved_at = CatchRequest.objects.get(pk=request_id).approved_at
    assert event.recipient_id == event.player_id == scenario.catcher.pk
    assert (event.catch_request_number, event.counted_declines) == (request_id, None)
    assert event.occurred_at == event.visible_at == approved_at
    assert PlayerEvent.objects.count() == 2


@pytest.mark.parametrize("block", [False, True], ids=["plain", "block"])
def test_a_decline_event_appears_after_ten_seconds(*, block: bool) -> None:
    """AC6: a repeat, and a block that comes later, change nothing."""
    scenario = _scenario("decline")
    request_id = _submit(scenario)

    _decline(scenario, request_id, block=block)
    event = PlayerEvent.objects.get(kind=DECLINED)
    before = list(PlayerEvent.objects.values())
    _decline(scenario, request_id, block=True)

    declined_at = CatchRequest.objects.get(pk=request_id).declined_at
    assert declined_at is not None
    assert event.recipient_id == event.player_id == scenario.catcher.pk
    assert event.catch_request_number == request_id
    assert event.occurred_at == declined_at
    assert event.visible_at == declined_at + TEN_SECONDS
    assert list(PlayerEvent.objects.values()) == before


@pytest.mark.parametrize(
    "reopen", [request_actions.undo_decline, request_actions.restore]
)
def test_undo_and_restore_delete_the_decline_event(
    reopen: Callable[[User, int], object],
) -> None:
    """AC6: a later decline of the same request gets a fresh event."""
    scenario = _scenario(reopen.__name__)
    request_id = _submit(scenario)
    _decline(scenario, request_id)
    PlayerEvent.objects.filter(kind=DECLINED).update(is_read=True)

    reopen(scenario.owner, request_id)

    assert [event[0] for event in _events()] == [REQUESTED]
    _decline(scenario, request_id)
    assert PlayerEvent.objects.get(kind=DECLINED).is_read is False


def test_a_leftover_decline_event_never_stops_a_later_decline() -> None:
    """An older API image undoes a decline and leaves its event in place."""
    scenario = _scenario("leftover")
    request_id = _submit(scenario)
    _event(scenario, DECLINED, number=request_id, is_read=True)

    _decline(scenario, request_id)

    event = PlayerEvent.objects.get(kind=DECLINED)
    assert event.occurred_at == CatchRequest.objects.get(pk=request_id).declined_at
    assert event.visible_at == event.occurred_at + TEN_SECONDS
    assert event.is_read is False


@pytest.mark.parametrize("mode", ["manual", "automatic"])
def test_an_operator_removal_deletes_only_the_approval_event(mode: str) -> None:
    """AC7: a later catch of the same trio gets a new approval event only."""
    scenario = _scenario("removal", mode)
    other = _scenario("removal_other")
    for each in (scenario, other):
        request_id = _submit(each)
        if each is other or mode == "manual":
            request_actions.approve(each.owner, request_id)
    kept = [
        event for event in _events() if event[:2] != (APPROVED, scenario.catcher.pk)
    ]

    remove_catch_as_operator(
        catch_id=Catch.objects.get(catcher_user=scenario.catcher).pk
    )

    assert _events() == kept
    Fursuit.objects.filter(pk=scenario.fursuit.pk).update(catch_approval_mode="manual")
    again = _submit(scenario)
    request_actions.approve(scenario.owner, again)
    assert _events() == [*kept, (APPROVED, scenario.catcher.pk, again, None)]


def test_an_operator_invalidation_keeps_the_decline_event() -> None:
    """AC7: an operator action creates no event, and only undo and restore delete one."""
    scenario = _scenario("invalidation")
    request_id = _submit(scenario)
    _decline(scenario, request_id)
    before = list(PlayerEvent.objects.values())

    assert invalidate_request_as_operator(request_id=request_id).changed

    assert list(PlayerEvent.objects.values()) == before


def test_the_old_catch_path_creates_no_event(settings: Any) -> None:
    """AC12a: the path runs only while the gate is off."""
    settings.CATCH_REQUESTS_ENABLED = False
    scenario = create_catch_confirmation_scenario()

    confirm_catch(scenario.catcher_user, payload=scenario.payload)

    assert Catch.objects.count() == 1
    assert not PlayerEvent.objects.exists()


# --- The visibility rule -----------------------------------------------------------


def test_the_visibility_rule_has_exact_limits() -> None:
    """AC8a: from visible_at, and until the review deadline of the convention."""
    scenario = _scenario("limits")
    now = database_now()
    moment = datetime.timedelta(microseconds=1)
    event = _event(scenario, APPROVED, visible_at=now)

    def visible(at: datetime.datetime, deadline: datetime.datetime | None) -> bool:
        Convention.objects.filter(pk=scenario.convention.pk).update(
            review_deadline_at=deadline,
            time_zone=None if deadline is None else "America/New_York",
        )
        return visible_events(now=at).filter(pk=event.pk).exists()

    later = now + datetime.timedelta(days=1)
    assert visible(now - moment, later) is False
    assert visible(now, later) is True
    assert visible(later - moment, later) is True
    assert visible(later, later) is False
    assert visible(now, None) is False


def _reopen_on_an_older_image(scenario: PreviewScenario, request_id: int) -> None:
    """An API image from before #687 clears the decline and leaves its event."""
    CatchRequest.objects.filter(pk=request_id).update(
        state=CatchRequestState.PENDING, declined_at=None
    )


def _reopen_and_approve(scenario: PreviewScenario, request_id: int) -> None:
    _reopen_on_an_older_image(scenario, request_id)
    request_actions.approve(scenario.owner, request_id)


def _reopen_and_withdraw(scenario: PreviewScenario, request_id: int) -> None:
    _reopen_on_an_older_image(scenario, request_id)
    request_actions.withdraw(scenario.catcher, request_id)


@pytest.mark.parametrize(
    ("change", "visible"),
    [
        (_reopen_on_an_older_image, False),
        (_reopen_and_approve, False),
        (_reopen_and_withdraw, False),
        (_after_invalidation, True),
    ],
)
def test_a_decline_event_is_visible_only_while_its_decline_counts(
    change: Callable[[PreviewScenario, int], None], *, visible: bool
) -> None:
    """AC6, AC7, AC8a: a leftover event of an undone decline stays hidden."""
    scenario = _scenario("counted_decline")
    request_id = _submit(scenario)
    _decline(scenario, request_id)
    PlayerEvent.objects.filter(kind=DECLINED).update(visible_at=F("occurred_at"))
    decline_events = visible_events(now=database_now()).filter(kind=DECLINED)
    assert decline_events.exists()

    change(scenario, request_id)

    assert PlayerEvent.objects.filter(kind=DECLINED).exists()
    assert decline_events.exists() is visible


# --- The read endpoint --------------------------------------------------------------


def _read(user: User, body: object) -> Any:
    return owner_client(user).post(READ_PATH, body, content_type="application/json")


def _unread() -> set[int]:
    return set(PlayerEvent.objects.filter(is_read=False).values_list("pk", flat=True))


@pytest.mark.parametrize("gate", [True, False], ids=["gate-on", "gate-off"])
def test_read_marks_only_the_callers_visible_events_of_one_kind(
    settings: Any, *, gate: bool
) -> None:
    """AC18, AC18a: an event that is not visible yet stays unread."""
    scenario = _scenario("read")
    closed = _scenario("read_closed")
    settings.CATCH_REQUESTS_ENABLED = gate
    Convention.objects.filter(pk=closed.convention.pk).update(
        review_deadline_at=timezone.now()
    )
    stranger, _ = create_player("events_read_stranger")
    marked = {
        _event(scenario, APPROVED, number=1).pk,
        _event(scenario, APPROVED, number=2).pk,
    }
    unmarked = {
        _event(
            scenario,
            APPROVED,
            number=3,
            visible_at=timezone.now() + datetime.timedelta(seconds=9),
        ).pk,
        _event(scenario, REQUESTED, recipient_id=scenario.catcher.pk).pk,
        _event(scenario, APPROVED, number=4, recipient_id=stranger.pk).pk,
        _event(closed, APPROVED, number=5, recipient_id=scenario.catcher.pk).pk,
    }

    first = _read(scenario.catcher, {"kind": "catch_approved"})
    after_first = _unread()
    repeat = _read(scenario.catcher, {"kind": "catch_approved"})

    assert (first.status_code, first.content) == (204, b"")
    assert repeat.status_code == 204
    assert after_first == _unread() == unmarked
    assert PlayerEvent.objects.filter(pk__in=marked, is_read=True).count() == 2


@pytest.mark.parametrize("kind", PlayerEventKind.values)
def test_read_accepts_each_kind(kind: str) -> None:
    """AC18."""
    scenario = _scenario("read_kind")
    if kind == DECLINED.value:
        # Only a decline that counts has a visible event.
        _decline(scenario, _submit(scenario))
        PlayerEvent.objects.filter(kind=REQUESTED).delete()
        PlayerEvent.objects.update(visible_at=F("occurred_at"))
        event = PlayerEvent.objects.get()
    else:
        event = _event(scenario, kind)

    response = _read(User.objects.get(pk=event.recipient_id), {"kind": kind})

    assert response.status_code == 204, response.content
    assert not _unread()


@pytest.mark.parametrize(
    "body",
    [
        {},
        {"kind": "catch_expired"},
        {"kind": None},
        {"kind": ["catch_approved"]},
        {"kind": "catch_approved", "recipient": 1},
        ["catch_approved"],
        "{",
    ],
)
def test_read_refuses_an_invalid_body(body: object) -> None:
    """AC18a, permanent rule 1: no body names a recipient."""
    scenario = _scenario("read_invalid")
    event = _event(scenario, APPROVED)

    response = _read(scenario.catcher, body)

    assert response.status_code == 400
    assert response.json() == {
        "code": "invalid_request",
        "detail": "The request body is invalid.",
    }
    assert _unread() == {event.pk}


def test_read_refuses_a_body_that_is_not_json() -> None:
    """AC18a."""
    scenario = _scenario("read_form")

    response = owner_client(scenario.catcher).post(
        READ_PATH, "kind=catch_approved", content_type="text/plain"
    )

    assert response.status_code == 400
    assert response.json()["code"] == "invalid_request"


@pytest.mark.parametrize(
    "profile",
    [
        {"is_enabled": False},
        {"handle": None, "display_name": None, "onboarding_completed_at": None},
    ],
    ids=["disabled", "incomplete"],
)
def test_read_needs_a_signed_in_player_with_an_enabled_completed_profile(
    profile: dict[str, object],
) -> None:
    """AC18a."""
    scenario = _scenario("read_access")
    event = _event(scenario, APPROVED)
    body = {"kind": "catch_approved"}

    anonymous = Client().post(READ_PATH, body, content_type="application/json")
    PlayerProfile.objects.filter(pk=scenario.catcher.pk).update(**profile)
    refused = _read(scenario.catcher, body)

    assert anonymous.status_code == 401
    assert refused.status_code == 403
    assert _unread() == {event.pk}


def test_the_schema_lists_the_stored_kinds() -> None:
    """AC12b: the closed list in the schema equals the stored kinds."""
    assert openapi_components.PLAYER_EVENT_KINDS == tuple(PlayerEventKind.values)
    schema = yaml.safe_load(Client().get("/api/schema/").content)
    operation = schema["paths"][READ_PATH]["post"]
    assert set(schema["paths"][READ_PATH]) == {"post"}
    assert operation["requestBody"]["required"] is True
    assert set(operation["responses"]) == {"204", "400", "401", "403"}


def test_events_of_other_suits_do_not_share_a_key() -> None:
    """AC2: the key names the suit, so a second suit gets its own event."""
    scenario = _scenario("suits")
    second_suit = create_suit(scenario.owner)
    _event(scenario, REQUESTED, number=1)
    _event(scenario, REQUESTED, number=2, fursuit=second_suit)

    assert PlayerEvent.objects.count() == 2
