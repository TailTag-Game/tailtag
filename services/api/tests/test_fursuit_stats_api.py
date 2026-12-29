"""#647: the owner reads how often players caught each suit."""

from __future__ import annotations

import datetime
from typing import Any

import pytest
from django.core.files.storage import InMemoryStorage
from django.db import connection
from django.test import Client, override_settings
from django.test.utils import CaptureQueriesContext

from accounts.deletion import delete_account
from accounts.models import User
from catches.models import CatchRequest, CatchRequestState
from catches.services import remove_catch_as_operator
from conventions.models import (
    Convention,
    ConventionStatus,
    FursuitActivation,
    FursuitCatchSessionEndReason,
)
from fursuits.models import Fursuit
from profiles.models import PlayerProfile
from tests.account_deletion_test_support import FakeDeleter
from tests.authentication_support import (
    TEST_CLERK_CONFIGURATION,
    create_test_user,
    fake_clerk_session_verification,
    force_authenticated_client,
)
from tests.catch_test_support import CatchScenario, create_catch
from tests.fursuit_activation_test_support import create_activation_row
from tests.fursuit_catch_session_test_support import create_catch_session
from tests.fursuit_test_support import create_eligible_user, create_fursuit_record

STATS_PATH = "/api/fursuits/stats/"
FIRST_START = datetime.datetime(2026, 7, 2, 9, 30, tzinfo=datetime.UTC)

pytestmark = pytest.mark.django_db


# --- Helpers ------------------------------------------------------------------


def _convention(name: str, *, status: str = ConventionStatus.ACTIVE) -> Convention:
    return Convention.objects.create(
        name=name,
        status=status,
        start_date=datetime.date(2026, 7, 2),
        end_date=datetime.date(2026, 7, 5),
    )


def _activation(suit: Fursuit, convention: Convention) -> FursuitActivation:
    return create_activation_row(fursuit=suit, convention=convention, active=True)


def _session(
    activation: FursuitActivation,
    *,
    day: int,
    end_reason: str | None = FursuitCatchSessionEndReason.OWNER,
) -> Any:
    """Start a session *day* days after the first one. None leaves it live."""
    start = FIRST_START + datetime.timedelta(days=day)
    return create_catch_session(
        activation=activation,
        started_at=start,
        ended_at=None if end_reason is None else start + datetime.timedelta(hours=1),
        end_reason=end_reason,
    )


def _catch(catcher: User, session: Any) -> Any:
    activation = session.activation
    return create_catch(
        scenario=CatchScenario(
            catcher_user=catcher,
            fursuit=activation.fursuit,
            convention=activation.convention,
            activation=activation,
            catch_session=session,
        )
    )


def _stats(owner: User) -> Any:
    response = force_authenticated_client(user=owner).get(STATS_PATH)
    assert response.status_code == 200
    return response.json()


def _row(
    suit: Fursuit, *, catches: int = 0, sessions: int = 0, last: str | None = None
) -> dict[str, object]:
    return {
        "fursuit_id": suit.pk,
        "catch_count": catches,
        "session_count": sessions,
        "last_session_started_at": last,
    }


# --- Numbers ------------------------------------------------------------------


def test_each_suit_has_its_numbers_over_all_conventions_in_id_order() -> None:
    """AC1 to AC3, AC5, AC6: exact rows, also for a closed convention.

    Two catches and three sessions on one suit also prove that the two counts
    do not multiply each other.
    """
    owner = create_eligible_user()
    first = create_fursuit_record(owner=owner, name="First")
    second = create_fursuit_record(owner=owner, name="Second")
    catcher = create_test_user()
    closed = _activation(first, _convention("Closed"))
    current = _activation(first, _convention("Current"))
    old_session = _session(closed, day=0)
    _session(closed, day=1, end_reason=FursuitCatchSessionEndReason.EXPIRED)
    live_session = _session(current, day=30, end_reason=None)
    _catch(catcher, old_session)
    _catch(catcher, live_session)
    second_session = _session(_activation(second, current.convention), day=2)
    _catch(catcher, second_session)
    Convention.objects.filter(pk=closed.convention_id).update(
        status=ConventionStatus.COMPLETED
    )

    assert _stats(owner) == [
        _row(first, catches=2, sessions=3, last="2026-08-01T09:30:00Z"),
        _row(second, catches=1, sessions=1, last="2026-07-04T09:30:00Z"),
    ]


def test_a_player_gets_only_the_rows_of_their_own_suits() -> None:
    """AC8, AC10: two owners, and only the four approved fields."""
    owner, other = create_eligible_user(), create_eligible_user()
    own_suit = create_fursuit_record(owner=owner)
    other_suit = create_fursuit_record(owner=other)
    convention = _convention("Shared")
    # Each owner caught the suit of the other owner.
    _catch(other, _session(_activation(own_suit, convention), day=0))
    other_session = _session(_activation(other_suit, convention), day=1)
    _catch(owner, other_session)
    _catch(create_test_user(), other_session)

    assert _stats(owner) == [
        _row(own_suit, catches=1, sessions=1, last="2026-07-02T09:30:00Z")
    ]
    assert _stats(other) == [
        _row(other_suit, catches=2, sessions=1, last="2026-07-03T09:30:00Z")
    ]


def test_a_suit_with_no_activity_and_a_disabled_suit_have_a_row() -> None:
    """AC7: two zeros and null. A player with no suits gets an empty list."""
    owner = create_eligible_user()
    unused = create_fursuit_record(owner=owner)
    disabled = create_fursuit_record(owner=owner)
    _catch(
        create_test_user(), _session(_activation(disabled, _convention("Past")), day=0)
    )
    Fursuit.objects.filter(pk=disabled.pk).update(is_enabled=False)

    assert _stats(owner) == [
        _row(unused),
        _row(disabled, catches=1, sessions=1, last="2026-07-02T09:30:00Z"),
    ]
    assert _stats(create_eligible_user()) == []


def test_requests_that_are_not_catches_do_not_count() -> None:
    """AC3: a pending request and a declined request add nothing."""
    owner = create_eligible_user()
    suit = create_fursuit_record(owner=owner)
    session = _session(_activation(suit, _convention("Requests")), day=0)
    for state, declined_at in (
        (CatchRequestState.PENDING, None),
        (CatchRequestState.DECLINED, FIRST_START),
    ):
        CatchRequest.objects.create(
            player=create_test_user(),
            fursuit=suit,
            convention=session.activation.convention,
            activation=session.activation,
            catch_session=session,
            state=state,
            requested_at=FIRST_START,
            declined_at=declined_at,
        )

    assert _stats(owner) == [_row(suit, sessions=1, last="2026-07-02T09:30:00Z")]


def test_the_count_goes_down_when_a_catch_goes_away() -> None:
    """AC4: an operator removes one catch, and one catcher deletes their account."""
    owner, leaver = create_eligible_user(), create_eligible_user()
    suit = create_fursuit_record(owner=owner)
    session = _session(_activation(suit, _convention("Removals")), day=0)
    removed = _catch(create_test_user(), session)
    _catch(leaver, session)
    _catch(create_test_user(), session)

    def count() -> int:
        return _stats(owner)[0]["catch_count"]

    assert count() == 3
    remove_catch_as_operator(catch_id=removed.pk)
    assert count() == 2
    delete_account(
        leaver.clerk_user_id, storage=InMemoryStorage(), deleter=FakeDeleter()
    )
    assert count() == 1


def test_a_session_counts_for_any_end_reason() -> None:
    """AC5: each end reason and one live session."""
    owner = create_eligible_user()
    suit = create_fursuit_record(owner=owner)
    activation = _activation(suit, _convention("Reasons"))
    reasons = [*FursuitCatchSessionEndReason.values, None]
    for day, reason in enumerate(reasons):
        _session(activation, day=day, end_reason=reason)

    assert _stats(owner)[0]["session_count"] == len(reasons)


# --- Access -------------------------------------------------------------------


@override_settings(CLERK_AUTHENTICATION=TEST_CLERK_CONFIGURATION)
def test_the_request_needs_a_sign_in_and_is_read_only() -> None:
    """AC9: 401 with no sign-in, as for GET /api/fursuits/."""
    response = Client().get(STATS_PATH)

    assert response.status_code == 401
    assert response["WWW-Authenticate"] == "Bearer"
    signed_in = force_authenticated_client(user=create_eligible_user())
    for method in (signed_in.post, signed_in.patch, signed_in.delete):
        assert method(STATS_PATH).status_code == 405


@pytest.mark.parametrize("profile_state", ("missing", "disabled"))
def test_an_owner_reads_the_numbers_in_the_same_profile_states_as_the_list(
    profile_state: str,
) -> None:
    """AC9: a suit list that opens also gets its numbers."""
    owner = create_eligible_user()
    suit = create_fursuit_record(owner=owner)
    profiles = PlayerProfile.objects.filter(user=owner)
    if profile_state == "missing":
        profiles.delete()
    else:
        profiles.update(is_enabled=False)

    listed = force_authenticated_client(user=owner).get("/api/fursuits/")
    assert listed.status_code == 200
    assert _stats(owner) == [_row(suit)]


# --- Cost ---------------------------------------------------------------------


def test_one_suit_and_many_suits_run_the_same_two_statements(
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    """AC11: one statement for the sign-in, one for the numbers (#499)."""
    owner = create_eligible_user()
    convention = _convention("Cost")
    catchers = [create_test_user(), create_test_user()]

    def add_suit() -> None:
        session = _session(
            _activation(create_fursuit_record(owner=owner), convention), day=0
        )
        for catcher in catchers:
            _catch(catcher, session)

    def statements() -> list[str]:
        with CaptureQueriesContext(connection) as queries:
            response = client.get(STATS_PATH)
        assert response.status_code == 200
        return [query["sql"] for query in queries.captured_queries]

    fake_clerk_session_verification(monkeypatch, subject=owner.clerk_user_id)
    client = Client(HTTP_AUTHORIZATION="Bearer synthetic")
    add_suit()
    for_one = statements()
    for _ in range(7):
        add_suit()
    for_many = statements()

    assert len(for_one) == 2, for_one
    assert len(for_many) == 2, for_many
