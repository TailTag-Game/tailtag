"""Create the event for a catch session that ends soon (#689 AC28).

Lock order: the contract order with shared locks, so the PlayerProfile, Convention,
Fursuit, and FursuitCatchSession rows, and then the new event. A new event needs its
profile, convention, and suit at the commit. Without these locks first, it can wait
for an account deletion that waits for the session.
"""

from __future__ import annotations

import datetime
from typing import Final

from django.db import Error, transaction
from django.db.models import Exists, OuterRef

from config.shared_lock import shared_lock
from conventions.catch_sessions import (
    get_effective_fursuit_catch_session_for_activation,
)
from conventions.models import Convention, FursuitActivation, FursuitCatchSession
from conventions.review_deadline import database_now, review_window_open
from fursuits.models import Fursuit
from player_events.models import PlayerEvent, PlayerEventKind
from player_events.services import record_session_event
from profiles.models import PlayerProfile

REMINDER_LEAD: Final = datetime.timedelta(minutes=30)
REMINDER_MIN_LEFT: Final = datetime.timedelta(minutes=10)


def create_session_events() -> None:
    """Create one event for each session that reached its last 30 minutes.

    Call it only while the operator switch is on (#689 AC28c). A failure of one
    session does not stop the others. The next call tries it again.
    """
    now = database_now()
    reminded = PlayerEvent.objects.filter(
        kind=PlayerEventKind.SESSION_ENDING, catch_session_number=OuterRef("pk")
    )
    due = (
        FursuitCatchSession.objects.filter(
            ended_at__isnull=True,
            expires_at__gte=now + REMINDER_MIN_LEFT,
            expires_at__lte=now + REMINDER_LEAD,
            activation__is_active=True,
            activation__convention__review_deadline_at__gt=now,
        )
        .exclude(Exists(reminded))
        .order_by("expires_at", "pk")
        .values_list("pk", flat=True)
    )
    failure: Error | None = None
    for session_id in list(due):
        try:
            _create_session_event(session_id)
        except Error as error:
            failure = error
    if failure is not None:
        raise failure


def _create_session_event(session_id: int) -> None:
    with transaction.atomic():
        found = (
            FursuitCatchSession.objects.filter(pk=session_id)
            .values_list(
                "activation_id",
                "activation__fursuit_id",
                "activation__fursuit__owner_id",
                "activation__convention_id",
            )
            .first()
        )
        if found is None:
            return
        activation_id, fursuit_id, owner_id, convention_id = found
        profile = shared_lock(PlayerProfile.objects.filter(pk=owner_id)).first()
        convention = shared_lock(Convention.objects.filter(pk=convention_id)).first()
        fursuit = shared_lock(Fursuit.objects.filter(pk=fursuit_id)).first()
        session = shared_lock(FursuitCatchSession.objects.filter(pk=session_id)).first()
        if profile is None or convention is None or fursuit is None or session is None:
            return
        # The locks stop every change that ends the session, so this answer is true
        # until the commit.
        activation = FursuitActivation.objects.select_related(
            "fursuit__owner", "convention"
        ).get(pk=activation_id)
        effective = get_effective_fursuit_catch_session_for_activation(activation)
        now = database_now()
        if (
            effective is None
            or effective.pk != session_id
            or not review_window_open(convention, now)
        ):
            return
        record_session_event(
            owner_id=owner_id,
            fursuit_id=fursuit_id,
            convention_id=convention_id,
            session_id=session_id,
            at=now,
        )
