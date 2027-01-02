"""Real PostgreSQL races of the notification worker (#689)."""

from __future__ import annotations

import datetime
from collections.abc import Callable
from concurrent.futures import ThreadPoolExecutor
from threading import Event, current_thread, main_thread
from typing import Any

import pytest
from django.db import transaction

from accounts.deletion import AccountDeletion, AccountDeletionResult, delete_account
from accounts.models import User
from conventions.catch_sessions import set_fursuit_catch_session_state
from conventions.models import Convention, FursuitActivation, FursuitCatchSession
from fursuits.models import Fursuit
from notifications import claims as claims_module
from notifications.claims import Claim, claim_alerts, finish_alert
from notifications.reminders import create_session_events
from notifications.senders import SendOutcome, SendResult
from player_events.models import PlayerEvent
from player_events.services import mark_events_read
from profiles.models import PlayerProfile
from tests.account_deletion_test_support import FakeDeleter
from tests.fursuit_tag_test_support import PreviewScenario, create_preview_scenario
from tests.lock_race_support import (
    RESULT_SECONDS,
    held,
    race,
    run_worker,
    start_blocked,
)
from tests.notification_test_support import create_phone
from tests.notification_worker_test_support import (
    AUTOMATIC,
    REQUESTED,
    SESSION,
    add_event,
    claim,
    end_session_in,
    results,
    turn_switch,
)
from tests.profile_test_support import RecordingStorage

ACCEPTED = SendResult(SendOutcome.ACCEPTED)
_DELETED = AccountDeletion(AccountDeletionResult.DELETED)

pytestmark = pytest.mark.django_db(transaction=True)


@pytest.fixture(autouse=True)
def gate_on(settings: Any) -> None:
    settings.CATCH_REQUESTS_ENABLED = True


@pytest.fixture
def scenario() -> PreviewScenario:
    found = create_preview_scenario("worker_race")
    create_phone(found.owner)
    end_session_in(found, datetime.timedelta(minutes=29))
    turn_switch(on=True, ago=datetime.timedelta(hours=1))
    return found


def _delete(user: User) -> Callable[[], Any]:
    return lambda: delete_account(
        user.clerk_user_id, storage=RecordingStorage(), deleter=FakeDeleter()
    )


def _in_thread(action: Callable[[], Any]) -> Any:
    with ThreadPoolExecutor(max_workers=1) as pool:
        return pool.submit(run_worker, action).result(timeout=RESULT_SECONDS)


def _finish(claims: list[Claim]) -> None:
    for item in claims:
        finish_alert(item, [(phone, ACCEPTED) for phone in item.phones])


def test_two_workers_send_one_alert_to_one_player(scenario: PreviewScenario) -> None:
    """AC24b, AC29: each worker could take its own kind without the status lock."""
    claim()  # The status row exists, as it does after the first run.
    add_event(scenario, REQUESTED)
    add_event(scenario, AUTOMATIC)

    with transaction.atomic():
        first = claim_alerts(free_sends=20)
        during = _in_thread(claim)
    after = _in_thread(claim)

    assert len(first) == 1
    assert during == after == []
    assert results() == ["claimed", None]


def test_a_worker_that_read_before_the_other_one_claimed_sends_nothing_more(
    scenario: PreviewScenario, monkeypatch: pytest.MonkeyPatch
) -> None:
    """AC24b: the slow worker found the player due before the other round began.

    Row locks on events alone do not stop it, because the two kinds are two rows.
    """
    claim()
    add_event(scenario, REQUESTED)
    add_event(scenario, AUTOMATIC)
    plan = claims_module._plan  # pyright: ignore[reportPrivateUsage]
    found_due, other_done = Event(), Event()

    def slow_plan(*args: Any, **values: Any) -> Any:
        if current_thread() is not main_thread():
            found_due.set()
            assert other_done.wait(RESULT_SECONDS)
        return plan(*args, **values)

    monkeypatch.setattr(claims_module, "_plan", slow_plan)
    with ThreadPoolExecutor(max_workers=1) as pool:
        slow = pool.submit(run_worker, claim)
        assert found_due.wait(RESULT_SECONDS)
        fast = claim()
        other_done.set()
        both = fast + slow.result(timeout=RESULT_SECONDS)

    assert len(both) == 1


def test_the_first_two_rounds_create_one_status_row(scenario: PreviewScenario) -> None:
    """W3: the second worker waits for the row that the first one creates."""
    add_event(scenario, REQUESTED)

    with ThreadPoolExecutor(max_workers=1) as pool:
        with transaction.atomic():
            first = claim_alerts(free_sends=20)
            second = start_blocked(pool, claim)
        assert second.result(timeout=RESULT_SECONDS) == []

    assert len(first) == 1


def test_a_claim_never_waits_for_an_event_that_another_action_holds(
    scenario: PreviewScenario,
) -> None:
    """The next round takes the event."""
    event = add_event(scenario, REQUESTED)

    with held(lambda: PlayerEvent.objects.select_for_update().get(pk=event.pk)):
        assert _in_thread(claim) == []

    assert len(claim()) == 1


def test_a_claim_never_waits_for_a_submission(scenario: PreviewScenario) -> None:
    """A submission locks both profiles, the convention, and the suit."""
    add_event(scenario, REQUESTED)

    def hold() -> object:
        return [
            list(model.objects.select_for_update().order_by("pk"))
            for model in (PlayerProfile, Convention, Fursuit, FursuitActivation)
        ]

    with held(hold):
        assert len(_in_thread(claim)) == 1


@pytest.mark.parametrize("other", ["read", "delete"])
def test_a_result_and_another_action_on_the_same_events_never_deadlock(
    scenario: PreviewScenario, other: str
) -> None:
    """Both lock events in primary key order."""
    events = [add_event(scenario, REQUESTED) for _ in range(3)]
    claims = claim()
    action = (
        _delete(scenario.owner)
        if other == "delete"
        else lambda: mark_events_read(scenario.owner, REQUESTED)
    )

    _, outcome = race(
        lambda: PlayerEvent.objects.select_for_update().get(pk=events[1].pk),
        lambda: _finish(claims),
        action,
    )

    if other == "delete":
        assert outcome == _DELETED
        assert not PlayerEvent.objects.exists()
    else:
        assert results() == ["sent"] * 3
        assert not PlayerEvent.objects.filter(is_read=False).exists()


@pytest.mark.parametrize("deletion_first", [False, True])
def test_a_session_event_and_an_account_deletion_never_deadlock(
    scenario: PreviewScenario, *, deletion_first: bool
) -> None:
    """AC28a: no event of the deleted account stays."""
    session = scenario.session
    hold: Callable[[], object] = (
        (lambda: PlayerProfile.objects.select_for_update().get(pk=scenario.owner.pk))
        if deletion_first
        # The worker holds the profile, the convention, and the suit, and waits here.
        else (
            lambda: FursuitCatchSession.objects.select_for_update().get(pk=session.pk)
        )
    )
    actions = [create_session_events, _delete(scenario.owner)]
    if deletion_first:
        actions.reverse()

    outcomes = race(hold, *actions)

    assert _DELETED in outcomes
    assert not PlayerEvent.objects.exists()
    assert not User.objects.filter(pk=scenario.owner.pk).exists()


@pytest.mark.parametrize("stop_first", [False, True])
def test_a_session_event_and_a_stop_of_the_session_never_deadlock(
    scenario: PreviewScenario, *, stop_first: bool
) -> None:
    """AC28a: a stop first means no event, and a stop later means no alert."""

    def stop() -> object:
        return set_fursuit_catch_session_state(
            scenario.owner,
            convention_id=scenario.convention.pk,
            fursuit_id=scenario.fursuit.pk,
            is_active=False,
        )

    session = scenario.session
    hold: Callable[[], object] = (
        (lambda: Fursuit.objects.select_for_update().get(pk=scenario.fursuit.pk))
        if stop_first
        else (
            lambda: FursuitCatchSession.objects.select_for_update().get(pk=session.pk)
        )
    )
    actions: list[Callable[[], Any]] = [create_session_events, stop]
    if stop_first:
        actions.reverse()

    race(hold, *actions)

    session.refresh_from_db()
    assert session.ended_at is not None
    assert PlayerEvent.objects.filter(kind=SESSION).exists() is not stop_first
    assert claim() == []


def test_two_workers_create_one_session_event(scenario: PreviewScenario) -> None:
    """AC28a: the database constraint decides, and no worker fails."""
    with ThreadPoolExecutor(max_workers=1) as pool:
        with transaction.atomic():
            create_session_events()
            second = start_blocked(pool, create_session_events)
        second.result(timeout=RESULT_SECONDS)

    assert PlayerEvent.objects.filter(kind=SESSION).count() == 1
