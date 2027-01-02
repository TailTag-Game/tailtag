"""Real PostgreSQL races for the event writes (#687 AC3, AC10, AC10a).

An uncommitted event with the same key stops an action right before its own event
write, with every other lock of the action in place.
"""

from __future__ import annotations

from collections.abc import Callable
from concurrent.futures import ThreadPoolExecutor
from typing import Any

import pytest
from django.db import transaction

from accounts.deletion import AccountDeletion, AccountDeletionResult, delete_account
from accounts.models import User
from catches import request_actions
from catches.catch_requests import submit_catch_request
from catches.models import Catch, CatchRequest
from catches.request_cleanup import run_cleanup
from catches.services import remove_catch_as_operator
from conventions.models import Convention, FursuitActivation
from conventions.review_deadline import database_now
from player_events.models import PlayerEvent, PlayerEventKind
from player_events.services import mark_events_read
from profiles.models import PlayerProfile
from reports.models import Report
from tests.account_deletion_test_support import FakeDeleter
from tests.authentication_support import force_authenticated_client
from tests.fursuit_activation_test_support import create_activation_row
from tests.fursuit_catch_session_test_support import create_catch_session
from tests.fursuit_tag_test_support import (
    PreviewScenario,
    create_preview_scenario,
    create_suit,
    read_payload,
)
from tests.lock_race_support import RESULT_SECONDS, race, start_blocked
from tests.player_event_test_support import create_event
from tests.profile_test_support import RecordingStorage

type Action = Callable[[], Any]

_DELETED = AccountDeletion(AccountDeletionResult.DELETED)

pytestmark = pytest.mark.django_db(transaction=True)


@pytest.fixture(autouse=True)
def gate_on(settings: Any) -> None:
    settings.CATCH_REQUESTS_ENABLED = True


def _post(user: User, path: str, body: object) -> Action:
    def call() -> Any:
        client = force_authenticated_client(user=User.objects.get(pk=user.pk))
        return client.post(path, body, format="json")

    return call


def _submit(scenario: PreviewScenario) -> Action:
    return _post(
        scenario.catcher, "/api/catches/requests/", {"payload": scenario.payload}
    )


def _pending_request(scenario: PreviewScenario) -> int:
    request = submit_catch_request(scenario.catcher, payload=scenario.payload).request
    assert request is not None
    return request.pk


def _delete(user: User) -> Action:
    return lambda: delete_account(
        user.clerk_user_id, storage=RecordingStorage(), deleter=FakeDeleter()
    )


def _same_key(
    scenario: PreviewScenario, kind: PlayerEventKind, number: int = 0
) -> Action:
    """Store an event that makes the next event write of the same key wait."""
    return lambda: create_event(
        kind,
        fursuit=scenario.fursuit,
        convention=scenario.convention,
        player_id=scenario.catcher.pk,
        catch_request_number=number,
    )


def test_two_submissions_at_the_same_moment_create_one_event() -> None:
    """AC3: the second one finds the request of the first."""
    scenario = create_preview_scenario("event_race_submit")

    first, second = race(
        lambda: PlayerProfile.objects.select_for_update().get(pk=scenario.catcher.pk),
        _submit(scenario),
        _submit(scenario),
    )

    assert [first.status_code, second.status_code] == [201, 200]
    assert (
        PlayerEvent.objects.get().catch_request_number == CatchRequest.objects.get().pk
    )


@pytest.mark.parametrize("deleted", ["owner", "catcher"])
@pytest.mark.parametrize("deletion_first", [False, True])
@pytest.mark.parametrize("action", ["submit", "approve", "decline"])
def test_an_event_write_and_an_account_deletion_never_deadlock(
    action: str, deleted: str, *, deletion_first: bool
) -> None:
    """AC9, AC10: the first in the queue wins, and no event of the account stays."""
    scenario = create_preview_scenario("event_race_delete")
    if action == "submit":
        number, kind = 0, PlayerEventKind.CATCH_REQUESTED
        racing, succeeds = _submit(scenario), 201
    else:
        number = _pending_request(scenario)
        kind = (
            PlayerEventKind.CATCH_APPROVED
            if action == "approve"
            else PlayerEventKind.CATCH_DECLINED
        )
        body = {"block": False} if action == "decline" else {}
        path = f"/api/catches/incoming-requests/{number}/{action}/"
        racing, succeeds = _post(scenario.owner, path, body), 200
    user = scenario.owner if deleted == "owner" else scenario.catcher
    delete = _delete(user)

    if not deletion_first:
        response, deletion = race(_same_key(scenario, kind, number), racing, delete)
        assert response.status_code == succeeds, response.content
    else:
        # The deletion holds the profile and waits here, before it deletes a row.
        hold = (
            FursuitActivation.objects.filter(pk=scenario.activation.pk)
            if deleted == "owner"
            else PlayerProfile.objects.filter(pk=scenario.catcher.pk)
        )
        deletion, response = race(
            lambda: hold.select_for_update().get(), delete, racing
        )
        assert response.status_code in (403, 404), response.content

    assert deletion == _DELETED
    assert not User.objects.filter(pk=user.pk).exists()
    assert not PlayerEvent.objects.exists()


@pytest.mark.parametrize("deletion_first", [False, True])
def test_an_operator_removal_and_an_account_deletion_never_deadlock(
    *, deletion_first: bool
) -> None:
    """AC7, AC9: both lock the catch before its event."""
    scenario = create_preview_scenario("event_race_removal")
    request_actions.approve(scenario.owner, _pending_request(scenario))
    catch_id = Catch.objects.get().pk
    delete = _delete(scenario.catcher)

    def remove() -> bool:
        try:
            return remove_catch_as_operator(catch_id=catch_id).changed
        except Catch.DoesNotExist:
            return False

    def hold() -> object:
        # Both actions wait here, with the catch locked by the first one.
        return list(PlayerEvent.objects.select_for_update().order_by("pk"))

    if deletion_first:
        deletion, removed = race(hold, delete, remove)
    else:
        removed, deletion = race(hold, remove, delete)

    assert deletion == _DELETED
    assert removed is not deletion_first
    assert not PlayerEvent.objects.exists()


def test_an_owner_can_report_a_player_who_submits() -> None:
    """AC10a, E1: the report holds the owner's User row and needs the player's profile.

    The submission holds that profile. With a foreign key from the event to the
    owner's User row, each one waits for the other at its commit.
    """
    scenario = create_preview_scenario("event_race_report")
    second_suit = create_suit(scenario.owner)
    create_catch_session(
        activation=create_activation_row(
            fursuit=second_suit, convention=scenario.convention, active=True
        )
    )
    reported_request = submit_catch_request(
        scenario.catcher, payload=read_payload(scenario.owner, second_suit)
    ).request
    assert reported_request is not None

    submitted, reported = race(
        _same_key(scenario, PlayerEventKind.CATCH_REQUESTED),
        _submit(scenario),
        _post(
            scenario.owner,
            "/api/reports/",
            {
                "target": "player",
                "reason": "harassment",
                "catch_request_id": reported_request.pk,
            },
        ),
    )

    assert submitted.status_code == 201, submitted.content
    assert reported.status_code == 201, reported.content
    assert (Report.objects.count(), PlayerEvent.objects.count()) == (1, 2)


@pytest.mark.parametrize("action", ["mark-read", "delete-account", "cleanup"])
def test_an_action_on_many_events_locks_them_in_primary_key_order(action: str) -> None:
    """AC10: two actions that share events cannot deadlock."""
    scenario = create_preview_scenario("event_order")
    first, second = (
        create_event(
            PlayerEventKind.CATCH_DECLINED,
            fursuit=scenario.fursuit,
            convention=scenario.convention,
            player_id=scenario.catcher.pk,
            catch_request_number=number,
        ).pk
        for number in (1, 2)
    )
    # A changed row moves behind the other one, so a scan finds them in reverse.
    PlayerEvent.objects.filter(pk=first).update(catch_request_number=3)
    if action == "cleanup":
        Convention.objects.filter(pk=scenario.convention.pk).update(
            review_deadline_at=database_now()
        )
    actions: dict[str, Action] = {
        "mark-read": lambda: mark_events_read(
            scenario.catcher, PlayerEventKind.CATCH_DECLINED
        ),
        "delete-account": _delete(scenario.catcher),
        "cleanup": run_cleanup,
    }

    with ThreadPoolExecutor(max_workers=1) as pool:
        with transaction.atomic():
            PlayerEvent.objects.select_for_update().get(pk=first)
            waiting = start_blocked(pool, actions[action])
            # Still free, so the action waits for the first event before this one.
            PlayerEvent.objects.select_for_update(nowait=True).get(pk=second)
        waiting.result(timeout=RESULT_SECONDS)

    assert not PlayerEvent.objects.filter(is_read=False).exists()
