"""Real PostgreSQL races for the shared locks of catch submissions (#662).

One transaction stays open on the test's own connection, and a worker runs the
other action. A worker that must not wait has a short lock timeout.
"""

from __future__ import annotations

import datetime
from collections.abc import Callable
from concurrent.futures import ThreadPoolExecutor
from typing import Any

import pytest
from django.db import OperationalError, connection, transaction
from django.db.models import QuerySet
from django.db.transaction import TransactionManagementError
from django.test.utils import CaptureQueriesContext
from django.utils import timezone

from accounts.deletion import delete_account
from accounts.models import User
from catches import request_actions
from catches.catch_requests import submit_catch_request
from catches.models import Catch, CatchBlock, CatchRequest, CatchRequestState
from catches.tag_preview import TagPreviewTargetUnavailableError
from config.shared_lock import shared_lock
from conventions import services as conventions
from conventions.catch_sessions import (
    set_fursuit_catch_session_state,
    terminate_session_as_operator,
)
from conventions.models import (
    Convention,
    ConventionEnrollment,
    ConventionStatus,
    FursuitActivation,
    FursuitCatchSession,
)
from fursuits.models import CatchApprovalMode, Fursuit, FursuitTag
from fursuits.services import set_fursuit_enabled
from fursuits.tags import replace_owner_tag, revoke_tag_as_operator
from profiles.models import PlayerProfile
from profiles.services import set_profile_enabled
from reports.models import Report, ReportReason, ReportTarget
from tests.account_deletion_test_support import FakeDeleter
from tests.authentication_support import force_authenticated_client
from tests.fursuit_activation_test_support import create_activation_row
from tests.fursuit_tag_test_support import (
    PreviewScenario,
    create_player,
    create_preview_scenario,
    create_suit,
)
from tests.lock_race_support import (
    RESULT_SECONDS,
    race,
    run_worker,
    start_blocked,
)
from tests.profile_test_support import RecordingStorage

type Action = Callable[[], Any]

_PENDING = CatchRequestState.PENDING
_INVALIDATED = CatchRequestState.INVALIDATED

pytestmark = pytest.mark.django_db(transaction=True)


@pytest.fixture(autouse=True)
def gate_on(settings: Any) -> None:
    settings.CATCH_REQUESTS_ENABLED = True


def _scenario(label: str) -> PreviewScenario:
    """A suit at a convention that runs now.

    An edit of a convention that ended closes its review window, and that would
    hide the reason that these tests need.
    """
    scenario = create_preview_scenario(label)
    today = timezone.now().date()
    day = datetime.timedelta(days=1)
    Convention.objects.filter(pk=scenario.convention.pk).update(
        start_date=today - day, end_date=today + day
    )
    return scenario


def _player(scenario: PreviewScenario, label: str, *, enrolled: bool = True) -> User:
    user, _ = create_player(label)
    if enrolled:
        ConventionEnrollment.objects.create(
            user=user, convention=scenario.convention, is_active=True
        )
    return user


def _submit(scenario: PreviewScenario, player: User | None = None) -> Action:
    user = scenario.catcher if player is None else player
    return lambda: submit_catch_request(user, payload=scenario.payload)


def _request_of_another_player(scenario: PreviewScenario) -> tuple[User, int]:
    player = _player(scenario, "shared_other")
    request = _submit(scenario, player)().request
    return player, request.pk


# --- Actions that run while a submission at the same convention is open ----------


def _another_submission(scenario: PreviewScenario) -> Action:
    return _submit(scenario, _player(scenario, "shared_second"))


def _another_automatic_catch(scenario: PreviewScenario) -> Action:
    Fursuit.objects.filter(pk=scenario.fursuit.pk).update(
        catch_approval_mode=CatchApprovalMode.AUTOMATIC
    )
    return _another_submission(scenario)


def _approve(scenario: PreviewScenario) -> Action:
    _, request_id = _request_of_another_player(scenario)
    return lambda: request_actions.approve(scenario.owner, request_id)


def _decline(scenario: PreviewScenario) -> Action:
    _, request_id = _request_of_another_player(scenario)
    return lambda: request_actions.decline(scenario.owner, request_id, block=False)


def _block(scenario: PreviewScenario) -> Action:
    _, request_id = _request_of_another_player(scenario)
    return lambda: request_actions.decline(scenario.owner, request_id, block=True)


def _undo(scenario: PreviewScenario) -> Action:
    _, request_id = _request_of_another_player(scenario)
    request_actions.decline(scenario.owner, request_id, block=False)
    return lambda: request_actions.undo_decline(scenario.owner, request_id)


def _restore(scenario: PreviewScenario) -> Action:
    _, request_id = _request_of_another_player(scenario)
    request_actions.decline(scenario.owner, request_id, block=True)
    return lambda: request_actions.restore(scenario.owner, request_id)


def _unblock(scenario: PreviewScenario) -> Action:
    _, request_id = _request_of_another_player(scenario)
    request_actions.decline(scenario.owner, request_id, block=True)
    return lambda: request_actions.unblock(scenario.owner, request_id)


def _withdraw(scenario: PreviewScenario) -> Action:
    player, request_id = _request_of_another_player(scenario)
    return lambda: request_actions.withdraw(player, request_id)


def _enroll(scenario: PreviewScenario) -> Action:
    player = _player(scenario, "shared_enroll", enrolled=False)
    return lambda: conventions.enroll_in_convention(
        player, convention_id=scenario.convention.pk, set_active=True
    )


def _select_convention(scenario: PreviewScenario) -> Action:
    player = _player(scenario, "shared_select", enrolled=False)
    ConventionEnrollment.objects.create(
        user=player, convention=scenario.convention, is_active=False
    )
    return lambda: conventions.set_active_convention(
        player, convention_id=scenario.convention.pk
    )


def _activate_suit(scenario: PreviewScenario) -> Action:
    owner = _player(scenario, "shared_activate")
    suit = create_suit(owner)
    return lambda: conventions.set_fursuit_activation_state(
        owner,
        convention_id=scenario.convention.pk,
        fursuit_id=suit.pk,
        is_active=True,
    )


def _start_session(scenario: PreviewScenario) -> Action:
    owner = _player(scenario, "shared_session")
    suit = create_suit(owner)
    create_activation_row(fursuit=suit, convention=scenario.convention, active=True)
    return lambda: set_fursuit_catch_session_state(
        owner,
        convention_id=scenario.convention.pk,
        fursuit_id=suit.pk,
        is_active=True,
    )


def _request_is(state: CatchRequestState, label: str = "shared_other") -> bool:
    return CatchRequest.objects.filter(
        player__clerk_user_id=f"tag_{label}", state=state
    ).exists()


def _is_blocked() -> bool:
    return CatchBlock.objects.exists()


def _has_catch(label: str) -> bool:
    return Catch.objects.filter(catcher_user__clerk_user_id=f"tag_{label}").exists()


def _selected(label: str) -> bool:
    return ConventionEnrollment.objects.filter(
        user__clerk_user_id=f"tag_{label}", is_active=True
    ).exists()


def _suit_is_active() -> bool:
    return FursuitActivation.objects.filter(
        fursuit__owner__clerk_user_id="tag_shared_activate", is_active=True
    ).exists()


def _session_is_live() -> bool:
    return FursuitCatchSession.objects.filter(
        activation__fursuit__owner__clerk_user_id="tag_shared_session",
        ended_at__isnull=True,
    ).exists()


_CONVENTION_READERS = {
    "enroll": (_enroll, lambda: _selected("shared_enroll")),
    "select-convention": (_select_convention, lambda: _selected("shared_select")),
    "activate-suit": (_activate_suit, _suit_is_active),
    "start-session": (_start_session, _session_is_live),
}

# Each action, and the check of the row that it writes.
_ROUTINE_ACTIONS = {
    "submit": (
        _another_submission,
        lambda: _request_is(_PENDING, "shared_second"),
    ),
    "submit-automatic": (
        _another_automatic_catch,
        lambda: _has_catch("shared_second"),
    ),
    "approve": (_approve, lambda: _has_catch("shared_other")),
    "decline": (_decline, lambda: _request_is(CatchRequestState.DECLINED)),
    "block": (_block, _is_blocked),
    "undo": (_undo, lambda: _request_is(_PENDING)),
    "restore": (_restore, lambda: _request_is(_PENDING)),
    "unblock": (_unblock, lambda: not _is_blocked()),
    "withdraw": (_withdraw, lambda: _request_is(CatchRequestState.WITHDRAWN)),
    **_CONVENTION_READERS,
}


@pytest.mark.parametrize(
    ("prepare", "is_done"), _ROUTINE_ACTIONS.values(), ids=_ROUTINE_ACTIONS.keys()
)
def test_a_routine_action_commits_while_a_submission_is_open(
    prepare: Callable[[PreviewScenario], Action], is_done: Callable[[], bool]
) -> None:
    """AC1, AC8, AC9: no action needs a stronger lock on a row that both share.

    The open submission holds every shared row. An action that takes a stronger
    lock on one of them, at any time, waits here and fails with a lock timeout.
    """
    scenario = _scenario("shared_open")
    action = prepare(scenario)
    assert not is_done()

    with ThreadPoolExecutor(max_workers=1) as pool, transaction.atomic():
        assert _submit(scenario)().created
        # The worker commits before this transaction ends, or it raises.
        pool.submit(run_worker, action, lock_timeout_ms=2_000).result(
            timeout=RESULT_SECONDS
        )
        assert is_done()

    assert CatchRequest.objects.filter(player=scenario.catcher).count() == 1


def test_a_submission_holds_each_row_that_its_checks_read() -> None:
    """AC2: some of these locks overlap for today's writers, but all must stay."""
    scenario = _scenario("shared_rows")
    rows: dict[str, QuerySet[Any]] = {
        "owner profile": PlayerProfile.objects.filter(pk=scenario.owner_profile.pk),
        "convention": Convention.objects.filter(pk=scenario.convention.pk),
        "owner enrollment": ConventionEnrollment.objects.filter(
            pk=scenario.owner_enrollment.pk
        ),
        "catcher enrollment": ConventionEnrollment.objects.filter(
            pk=scenario.catcher_enrollment.pk
        ),
        "suit": Fursuit.objects.filter(pk=scenario.fursuit.pk),
        "activation": FursuitActivation.objects.filter(pk=scenario.activation.pk),
        "tag": FursuitTag.objects.filter(fursuit=scenario.fursuit),
        "session": FursuitCatchSession.objects.filter(pk=scenario.session.pk),
    }

    def free_rows() -> list[str]:
        free: list[str] = []
        for name, row in rows.items():
            try:
                with transaction.atomic():
                    row.select_for_update(no_key=True, nowait=True).get()
            except OperationalError:
                continue
            free.append(name)
        return free

    with ThreadPoolExecutor(max_workers=1) as pool:
        assert pool.submit(run_worker, free_rows).result() == list(rows)
        with transaction.atomic():
            assert _submit(scenario)().created
            assert pool.submit(run_worker, free_rows).result() == []


def test_a_submission_locks_the_lower_profile_first() -> None:
    """AC6: it waits for the lower primary key and does not hold the higher one."""
    scenario = _scenario("shared_order")
    lower, higher = scenario.owner_profile.pk, scenario.catcher_profile.pk
    assert lower < higher

    with ThreadPoolExecutor(max_workers=1) as pool:
        with transaction.atomic():
            PlayerProfile.objects.select_for_update().get(pk=lower)
            waiting = start_blocked(pool, _submit(scenario))
            PlayerProfile.objects.select_for_update(nowait=True).get(pk=higher)
        assert waiting.result(timeout=RESULT_SECONDS).created


# --- Changes that a submission and a routine action must still wait for ----------


def _set_status(scenario: PreviewScenario, status: ConventionStatus) -> Any:
    convention = Convention.objects.get(pk=scenario.convention.pk)
    return conventions.set_convention_admin_state(
        convention_id=convention.pk,
        name=convention.name,
        status=status,
        start_date=convention.start_date,
        end_date=convention.end_date,
        time_zone=convention.time_zone,
    )


def _pause(scenario: PreviewScenario) -> Any:
    return _set_status(scenario, ConventionStatus.PAUSED)


def _cancel(scenario: PreviewScenario) -> Any:
    return _set_status(scenario, ConventionStatus.CANCELLED)


def _disable_owner(scenario: PreviewScenario) -> Any:
    return set_profile_enabled(profile_id=scenario.owner_profile.pk, is_enabled=False)


def _remove_enrollment(scenario: PreviewScenario) -> Any:
    return conventions.remove_convention_enrollment(
        enrollment_id=scenario.owner_enrollment.pk
    )


def _disable_suit(scenario: PreviewScenario) -> Any:
    return set_fursuit_enabled(fursuit_id=scenario.fursuit.pk, is_enabled=False)


def _operator_deactivates(scenario: PreviewScenario) -> Any:
    return conventions.deactivate_fursuit_activation_as_operator(
        activation_id=scenario.activation.pk
    )


def _owner_deactivates(scenario: PreviewScenario) -> Any:
    return conventions.set_fursuit_activation_state(
        scenario.owner,
        convention_id=scenario.convention.pk,
        fursuit_id=scenario.fursuit.pk,
        is_active=False,
    )


def _replace_tag(scenario: PreviewScenario) -> Any:
    version = Fursuit.objects.get(pk=scenario.fursuit.pk).tag_version
    return replace_owner_tag(
        scenario.owner, fursuit_id=scenario.fursuit.pk, expected_version=version
    )


def _revoke_tag(scenario: PreviewScenario) -> Any:
    tag = FursuitTag.objects.get(fursuit=scenario.fursuit, revoked_at__isnull=True)
    return revoke_tag_as_operator(tag.pk)


def _stop_session(scenario: PreviewScenario) -> Any:
    return set_fursuit_catch_session_state(
        scenario.owner,
        convention_id=scenario.convention.pk,
        fursuit_id=scenario.fursuit.pk,
        is_active=False,
    )


def _operator_ends_session(scenario: PreviewScenario) -> Any:
    return terminate_session_as_operator(scenario.session.pk)


def _delete_owner(scenario: PreviewScenario) -> Any:
    return delete_account(
        scenario.owner.clerk_user_id, storage=RecordingStorage(), deleter=FakeDeleter()
    )


_CHANGES = [
    pytest.param(_pause, _PENDING, id="pause"),
    pytest.param(_cancel, _INVALIDATED, id="cancel"),
    pytest.param(_disable_owner, _PENDING, id="disable-owner"),
    pytest.param(_remove_enrollment, _INVALIDATED, id="remove-enrollment"),
    pytest.param(_disable_suit, _PENDING, id="disable-suit"),
    pytest.param(_operator_deactivates, _INVALIDATED, id="operator-deactivates"),
    pytest.param(_owner_deactivates, _PENDING, id="owner-deactivates"),
    pytest.param(_replace_tag, _PENDING, id="replace-tag"),
    pytest.param(_revoke_tag, _PENDING, id="revoke-tag"),
    pytest.param(_stop_session, _PENDING, id="stop-session"),
    pytest.param(_operator_ends_session, _PENDING, id="operator-ends-session"),
]


def _refused(submission: Action) -> str:
    try:
        return f"accepted: {submission()!r}"
    except TagPreviewTargetUnavailableError:
        return "refused"


@pytest.mark.parametrize(
    ("change", "state"),
    [*_CHANGES, pytest.param(_delete_owner, None, id="delete-owner")],
)
def test_a_change_waits_for_an_open_submission(
    change: Callable[[PreviewScenario], Any], state: CatchRequestState | None
) -> None:
    """AC2, AC3, AC4: the change sees the request, and no later one gets through."""
    scenario = _scenario("shared_change")
    later = _submit(scenario, _player(scenario, "shared_later"))

    with ThreadPoolExecutor(max_workers=1) as pool:
        with transaction.atomic():
            assert _submit(scenario)().created
            waiting = start_blocked(pool, lambda: change(scenario))
        waiting.result(timeout=RESULT_SECONDS)

    states = [] if state is None else [state]
    assert list(CatchRequest.objects.values_list("state", flat=True)) == states
    assert _refused(later) == "refused"
    assert CatchRequest.objects.count() == len(states)


@pytest.mark.parametrize(("change", "_state"), _CHANGES)
def test_a_submission_waits_for_an_open_change(
    change: Callable[[PreviewScenario], Any], _state: CatchRequestState
) -> None:
    """AC2, AC3: the submission sees the committed change and creates nothing."""
    scenario = _scenario("shared_wait")

    with ThreadPoolExecutor(max_workers=1) as pool:
        with transaction.atomic():
            change(scenario)
            waiting = start_blocked(pool, lambda: _refused(_submit(scenario)))
        assert waiting.result(timeout=RESULT_SECONDS) == "refused"

    assert not CatchRequest.objects.exists()


def test_a_submission_waits_for_the_owner_to_be_deleted() -> None:
    """AC2, AC3: the deletion commits by itself, so a held activation stops it."""
    scenario = _scenario("shared_wait_deletion")

    _, submission = race(
        lambda: FursuitActivation.objects.select_for_update().get(
            pk=scenario.activation.pk
        ),
        lambda: _delete_owner(scenario),
        lambda: _refused(_submit(scenario)),
    )

    assert submission == "refused"
    assert not CatchRequest.objects.exists()


@pytest.mark.parametrize("change", [_pause, _disable_owner, _disable_suit])
def test_an_approval_waits_for_a_change_that_pauses_it(
    change: Callable[[PreviewScenario], Any],
) -> None:
    """AC7: the shared locks of approve still stop at each cause of a pause."""
    scenario = _scenario("shared_approval")
    request_id = _submit(scenario)().request.pk

    with ThreadPoolExecutor(max_workers=1) as pool:
        with transaction.atomic():
            change(scenario)
            waiting = start_blocked(
                pool, lambda: request_actions.approve(scenario.owner, request_id)
            )
        with pytest.raises(request_actions.ApprovalPausedError):
            waiting.result(timeout=RESULT_SECONDS)

    assert not Catch.objects.exists()


@pytest.mark.parametrize(
    "prepare",
    [prepare for prepare, _ in _CONVENTION_READERS.values()],
    ids=_CONVENTION_READERS.keys(),
)
@pytest.mark.parametrize("change", [_pause, _cancel])
def test_a_convention_reader_waits_for_a_pause_or_cancellation(
    prepare: Callable[[PreviewScenario], Action],
    change: Callable[[PreviewScenario], Any],
) -> None:
    """AC9: the shared lock still stops at an operator change, and then refuses."""
    scenario = _scenario("shared_reader")
    action = prepare(scenario)

    with ThreadPoolExecutor(max_workers=1) as pool:
        with transaction.atomic():
            change(scenario)
            waiting = start_blocked(pool, action)
        with pytest.raises(
            (
                conventions.ConventionNotEligibleForEnrollmentError,
                conventions.ConventionNotActiveError,
                conventions.FursuitActivationNotEligibleError,
            )
        ):
            waiting.result(timeout=RESULT_SECONDS)


# --- A report of the suit by the player who wants the catch (#664 review) --------


def _report(scenario: PreviewScenario) -> Action:
    def call() -> Any:
        client = force_authenticated_client(
            user=User.objects.get(pk=scenario.catcher.pk)
        )
        return client.post(
            "/api/reports/",
            {
                "target": "suit",
                "reason": "impersonation",
                "tag_payload": scenario.payload,
            },
            format="json",
        )

    return call


@pytest.mark.parametrize("approves", [False, True], ids=["submit", "approve"])
def test_a_report_of_the_suit_does_not_deadlock(*, approves: bool) -> None:
    """AC22: the report holds the User row, which the new row needs at commit."""
    scenario = _scenario("shared_report")
    if approves:
        request_id = _submit(scenario)().request.pk

        def action() -> Any:
            return request_actions.approve(scenario.owner, request_id)
    else:
        action = _submit(scenario)

    reported, _ = race(
        # An uncommitted open report for the same suit stops the new one right
        # before its insert, with the User row locked.
        lambda: Report.objects.create(
            reporter=scenario.catcher,
            target_type=ReportTarget.SUIT,
            fursuit=scenario.fursuit,
            reason=ReportReason.IMPERSONATION,
            snapshot="held",
            created_at=timezone.now(),
        ),
        _report(scenario),
        action,
    )

    assert reported.status_code == 201, reported.content
    assert Report.objects.count() == 1
    assert Catch.objects.count() == (1 if approves else 0)
    assert CatchRequest.objects.count() == 1


# --- The helper ------------------------------------------------------------------


def test_the_helper_locks_only_the_queryset_rows_for_share() -> None:
    """AC12: PostgreSQL gets FOR SHARE, and a value that looks like SQL stays one."""
    scenario = _scenario("shared_helper")
    rows = Fursuit.objects.select_related("owner").filter(name="FOR NO KEY UPDATE")
    Fursuit.objects.filter(pk=scenario.fursuit.pk).update(name="FOR NO KEY UPDATE")

    with transaction.atomic(), CaptureQueriesContext(connection) as queries:
        assert shared_lock(rows).order_by("pk").first() == scenario.fursuit

    (query,) = queries.captured_queries
    assert query["sql"].endswith('LIMIT 1 FOR SHARE OF "fursuits_fursuit"')
    # The name is a value, so the change of the lock clause must not touch it.
    assert query["sql"].count("FOR NO KEY UPDATE") == 1


def test_the_helper_needs_a_transaction() -> None:
    """AC12: a lock that ends with its own statement protects nothing."""
    with pytest.raises(TransactionManagementError):
        shared_lock(Convention.objects.all()).first()
