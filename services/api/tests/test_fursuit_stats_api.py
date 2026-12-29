"""#647: the owner reads how often players caught each suit."""

from __future__ import annotations

import datetime
from typing import Any

import pytest

from accounts.models import User
from conventions.models import (
    Convention,
    ConventionStatus,
    FursuitActivation,
    FursuitCatchSessionEndReason,
)
from fursuits.models import Fursuit
from tests.authentication_support import (
    create_test_user,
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
