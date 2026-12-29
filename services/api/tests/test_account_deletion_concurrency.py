"""Real PostgreSQL races between account deletion and other player actions (#663).

A held row queues the two workers. pg_blocking_pids proves the queue, so no sleep
picks a winner. The harness follows test_catch_request_concurrency.py.
"""

from __future__ import annotations

from collections.abc import Callable, Generator
from concurrent.futures import Future, ThreadPoolExecutor
from contextlib import contextmanager
from queue import Empty, Queue
from time import monotonic, sleep
from typing import Any

import pytest
from django.db import close_old_connections, connection, transaction
from django.utils import timezone

from accounts.deletion import AccountDeletion, AccountDeletionResult, delete_account
from accounts.models import User
from catches.models import CatchBlock, CatchRequest
from conventions.models import FursuitActivation
from fursuits.models import Fursuit
from profiles.models import PlayerProfile
from reports.models import Report, ReportReason, ReportTarget
from tests.account_deletion_test_support import FakeDeleter
from tests.authentication_support import create_test_user, force_authenticated_client
from tests.fursuit_tag_test_support import (
    PreviewScenario,
    create_convention,
    create_preview_scenario,
)
from tests.profile_test_support import RecordingStorage, image_upload

_WAIT_SECONDS = 5.0
_RESULT_SECONDS = 25.0
_DELETED = AccountDeletion(AccountDeletionResult.DELETED)

pytestmark = pytest.mark.django_db(transaction=True)


@pytest.fixture(autouse=True)
def gate_on(settings: Any) -> None:
    settings.CATCH_REQUESTS_ENABLED = True


def _worker(action: Callable[[], Any], pids: Queue[int]) -> Any:
    close_old_connections()
    try:
        with connection.cursor() as cursor:
            cursor.execute("SELECT set_config('statement_timeout', '20000ms', false)")
            cursor.execute("SELECT pg_backend_pid()")
            row = cursor.fetchone()
        assert row is not None
        pids.put(int(row[0]))
        return action()
    finally:
        connection.close()


def _start_blocked(pool: ThreadPoolExecutor, action: Callable[[], Any]) -> Future[Any]:
    """Start *action* and return after PostgreSQL shows that it waits for a lock."""
    pids: Queue[int] = Queue()
    future = pool.submit(_worker, action, pids)
    pid: int | None = None
    deadline = monotonic() + _WAIT_SECONDS
    while monotonic() < deadline:
        if future.done():
            pytest.fail(f"worker finished before lock evidence: {future.result()!r}")
        if pid is None:
            try:
                pid = pids.get_nowait()
            except Empty:
                pass
        else:
            with connection.cursor() as cursor:
                cursor.execute("SELECT cardinality(pg_blocking_pids(%s))", [pid])
                row = cursor.fetchone()
            assert row is not None
            if row[0]:
                return future
        sleep(0.01)
    pytest.fail("worker did not wait for a lock")


def _race(
    hold: Callable[[], object],
    first: Callable[[], Any],
    second: Callable[[], Any],
) -> tuple[Any, Any]:
    """Queue *first*, then *second*, behind the rows that *hold* takes."""
    with ThreadPoolExecutor(max_workers=2) as pool:
        with _held(hold):
            one = _start_blocked(pool, first)
            two = _start_blocked(pool, second)
        return one.result(timeout=_RESULT_SECONDS), two.result(timeout=_RESULT_SECONDS)


@contextmanager
def _held(hold: Callable[[], object]) -> Generator[None]:
    with transaction.atomic():
        hold()
        yield
        transaction.set_rollback(True)


def _delete(user: User) -> Callable[[], AccountDeletion]:
    return lambda: delete_account(
        user.clerk_user_id, storage=RecordingStorage(), deleter=FakeDeleter()
    )


def _post(user: User, path: str, body: object, **kwargs: Any) -> Callable[[], Any]:
    def call() -> Any:
        client = force_authenticated_client(user=User.objects.get(pk=user.pk))
        return client.post(path, body, **kwargs)

    return call


def _pending_request(scenario: PreviewScenario) -> int:
    response = _submit(scenario)()
    assert response.status_code == 201, response.content
    return int(response.json()["request"]["id"])


def _submit(scenario: PreviewScenario) -> Callable[[], Any]:
    return _post(
        scenario.catcher,
        "/api/catches/requests/",
        {"payload": scenario.payload},
        format="json",
    )


def _approve(scenario: PreviewScenario) -> Callable[[], Any]:
    path = f"/api/catches/incoming-requests/{_pending_request(scenario)}/approve/"
    return _post(scenario.owner, path, {}, format="json")


def _decline_and_block(scenario: PreviewScenario) -> Callable[[], Any]:
    path = f"/api/catches/incoming-requests/{_pending_request(scenario)}/decline/"
    return _post(scenario.owner, path, {"block": True}, format="json")


def _enroll(scenario: PreviewScenario) -> Callable[[], Any]:
    convention = create_convention("deletion_race_enroll")
    return _post(
        scenario.catcher,
        "/api/conventions/enrollments/",
        {"convention_id": convention.pk},
        format="json",
    )


def _create_suit(scenario: PreviewScenario) -> Callable[[], Any]:
    return _post(
        scenario.catcher,
        "/api/fursuits/",
        {"name": "Racing Suit", "photo": image_upload()},
        format="multipart",
    )


_CATCHER_ACTIONS = [
    pytest.param(_submit, 201, 403, id="submit"),
    pytest.param(_approve, 200, 404, id="approve"),
    pytest.param(_decline_and_block, 200, 404, id="decline-and-block"),
    pytest.param(_enroll, 201, 403, id="enroll"),
    pytest.param(_create_suit, 201, 403, id="create-suit"),
]


@pytest.mark.parametrize(("action", "succeeds", "refused"), _CATCHER_ACTIONS)
@pytest.mark.parametrize("deletion_first", [False, True])
def test_a_catcher_deletion_and_a_racing_action_never_deadlock(
    action: Callable[[PreviewScenario], Callable[[], Any]],
    succeeds: int,
    refused: int,
    *,
    deletion_first: bool,
) -> None:
    """AC1, AC5: the first in the queue wins, and the other one follows it.

    Each action locks the catcher's profile, and its new row needs the catcher's
    User row at commit. A deletion that locks the User first closes that cycle.
    """
    scenario = create_preview_scenario("deletion_race")
    racing = action(scenario)
    delete = _delete(scenario.catcher)

    def hold() -> object:
        return PlayerProfile.objects.select_for_update().get(
            pk=scenario.catcher_profile.pk
        )

    if deletion_first:
        deleted, response = _race(hold, delete, racing)
    else:
        response, deleted = _race(hold, racing, delete)

    assert deleted == _DELETED
    assert response.status_code == (refused if deletion_first else succeeds), (
        response.content
    )
    # Foreign keys prove that no row of the account is left.
    assert not User.objects.filter(pk=scenario.catcher.pk).exists()


def test_a_deletion_waits_for_the_profile_before_it_locks_the_user() -> None:
    """AC2: a deletion that waits for the profile holds no User lock."""
    scenario = create_preview_scenario("deletion_lock_order")

    with ThreadPoolExecutor(max_workers=1) as pool:
        with transaction.atomic():
            PlayerProfile.objects.select_for_update().get(
                pk=scenario.catcher_profile.pk
            )
            deletion = _start_blocked(pool, _delete(scenario.catcher))
            User.objects.select_for_update(nowait=True).get(pk=scenario.catcher.pk)
        assert deletion.result(timeout=_RESULT_SECONDS) == _DELETED


@pytest.mark.parametrize("deletion_first", [False, True])
def test_an_owner_deletion_and_a_racing_block_never_deadlock(
    *, deletion_first: bool
) -> None:
    """AC1, AC4, AC5: the new block needs the suit row that the deletion holds."""
    scenario = create_preview_scenario("deletion_race_block")
    block = _decline_and_block(scenario)
    delete = _delete(scenario.owner)

    def hold() -> object:
        if deletion_first:
            # The deletion waits here with the profile, user, and suit locked.
            return FursuitActivation.objects.select_for_update().get(
                pk=scenario.activation.pk
            )
        # An uncommitted block for the same trio stops decline right before its
        # insert, with the request locked. The rollback lets it continue.
        return CatchBlock.objects.create(
            player=scenario.catcher,
            fursuit=scenario.fursuit,
            convention=scenario.convention,
            created_at=timezone.now(),
        )

    if deletion_first:
        deleted, response = _race(hold, delete, block)
    else:
        response, deleted = _race(hold, block, delete)

    assert deleted == _DELETED
    assert response.status_code == (404 if deletion_first else 200), response.content
    assert not User.objects.filter(pk=scenario.owner.pk).exists()
    assert not CatchRequest.objects.exists()
    assert not CatchBlock.objects.exists()


def test_a_decline_without_a_block_also_waits_for_the_suit() -> None:
    """AC4: both kinds of decline lock the suit before the request."""
    scenario = create_preview_scenario("decline_suit_lock")
    request_id = _pending_request(scenario)
    decline = _post(
        scenario.owner,
        f"/api/catches/incoming-requests/{request_id}/decline/",
        {"block": False},
        format="json",
    )

    with ThreadPoolExecutor(max_workers=1) as pool:
        with transaction.atomic():
            Fursuit.objects.select_for_update().get(pk=scenario.fursuit.pk)
            waiting = _start_blocked(pool, decline)
            # The request is still free, so decline waits for the suit first.
            CatchRequest.objects.select_for_update(nowait=True).get(pk=request_id)
        assert waiting.result(timeout=_RESULT_SECONDS).status_code == 200


def test_a_block_and_the_players_report_of_the_suit_never_deadlock() -> None:
    """The suit lock of decline must not stop a report that names the suit.

    The report holds the player's User row, which the new block needs at commit.
    The report needs the suit row at commit, so decline cannot lock it fully.
    """
    scenario = create_preview_scenario("report_race_block")
    request_id = _pending_request(scenario)
    report = _post(
        scenario.catcher,
        "/api/reports/",
        {"target": "suit", "reason": "impersonation", "catch_request_id": request_id},
        format="json",
    )
    decline = _post(
        scenario.owner,
        f"/api/catches/incoming-requests/{request_id}/decline/",
        {"block": True},
        format="json",
    )

    def hold() -> object:
        # An uncommitted open report for the same suit stops the new one right
        # before its insert, with the User row locked.
        return Report.objects.create(
            reporter=scenario.catcher,
            target_type=ReportTarget.SUIT,
            fursuit=scenario.fursuit,
            reason=ReportReason.IMPERSONATION,
            snapshot="held",
            created_at=timezone.now(),
        )

    reported, declined = _race(hold, report, decline)

    assert reported.status_code == 201, reported.content
    assert declined.status_code == 200, declined.content
    assert (Report.objects.count(), CatchBlock.objects.count()) == (1, 1)


def test_a_profile_that_appears_during_a_deletion_is_deleted_with_its_photo() -> None:
    """AC3: the account had no profile when the deletion looked for one."""
    user = create_test_user(clerk_user_id="user_late_profile")
    key = "images/eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee.png"
    storage = RecordingStorage()

    with ThreadPoolExecutor(max_workers=1) as pool:
        with transaction.atomic():
            User.objects.select_for_update().get(pk=user.pk)
            PlayerProfile.objects.create(user=user, avatar_key=key)
            deletion = _start_blocked(
                pool,
                lambda: delete_account(
                    user.clerk_user_id, storage=storage, deleter=FakeDeleter()
                ),
            )
        assert deletion.result(timeout=_RESULT_SECONDS) == _DELETED

    assert not PlayerProfile.objects.exists()
    assert ("delete", key) in storage.events
