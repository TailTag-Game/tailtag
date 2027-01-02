"""Stored player events for tests (#687)."""

from __future__ import annotations

from itertools import count
from typing import Any, Final

from conventions.models import Convention
from conventions.review_deadline import database_now
from fursuits.models import Fursuit
from player_events.models import (
    RESULT_KINDS,
    SUITER_KINDS,
    PlayerEvent,
    PlayerEventKind,
)

# One catch session has one event, so each stored event gets its own number.
_SESSION_NUMBERS: Final = count(1)


def create_event(
    kind: str,
    *,
    fursuit: Fursuit,
    convention: Convention,
    player_id: int | None = None,
    **values: Any,
) -> PlayerEvent:
    """Store one valid event of *kind*. ``values`` replace the defaults.

    The suit owner gets the event, unless the kind is a result for the catcher. The
    request number can be any number, because no foreign key points at a request.
    """
    # The database clock decides what is visible, and it can be a little behind.
    now = database_now()
    defaults: dict[str, Any] = {
        "recipient_id": player_id if kind in RESULT_KINDS else fursuit.owner_id,
        "catch_request_number": None if player_id is None else 1,
        "counted_declines": 0 if kind in SUITER_KINDS else None,
        "catch_session_number": (
            next(_SESSION_NUMBERS) if kind == PlayerEventKind.SESSION_ENDING else None
        ),
        "occurred_at": now,
        "visible_at": now,
    }
    return PlayerEvent.objects.create(
        kind=kind,
        player_id=player_id,
        fursuit=fursuit,
        convention=convention,
        **{**defaults, **values},
    )
