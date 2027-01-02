"""Write, read, and delete player events (#687).

The catch request contract, section "Player events", is the source of truth. Each
write runs in the transaction of the catch change, after that change, because an
event comes last in the lock order.

An action that changes many events locks them in primary key order first. Two such
actions can share events, for example a read mark and the account deletion of a suit
owner, and then they cannot deadlock.
"""

from __future__ import annotations

import datetime
from typing import Final

from django.db import transaction
from django.db.models import Exists, OuterRef, Q, QuerySet

from accounts.models import User
from catches.models import CatchRequest
from conventions.review_deadline import database_now
from player_events.models import PlayerEvent, PlayerEventKind

# The daily cleanup runs once a day, so a session event stays 30 days at most.
SESSION_EVENT_AGE: Final = datetime.timedelta(days=29)


def record_suiter_event(
    request: CatchRequest, *, owner_id: int, counted_declines: int, automatic: bool
) -> None:
    """Store the suit owner's event for a new request, unless its key exists.

    The key is the trio and the number of counted declines (permanent rule 6 of
    #575). A conflict keeps the first event as it was (#687 E2).
    """
    PlayerEvent.objects.bulk_create(
        [
            PlayerEvent(
                recipient_id=owner_id,
                kind=(
                    PlayerEventKind.CATCH_AUTOMATIC
                    if automatic
                    else PlayerEventKind.CATCH_REQUESTED
                ),
                player_id=request.player_id,
                fursuit_id=request.fursuit_id,
                convention_id=request.convention_id,
                catch_request_number=request.pk,
                counted_declines=counted_declines,
                occurred_at=request.requested_at,
                visible_at=request.requested_at,
            )
        ],
        ignore_conflicts=True,
    )


def record_approval_event(request: CatchRequest, *, at: datetime.datetime) -> None:
    """Store the catcher's event for an approval by the owner."""
    _record_result(request, PlayerEventKind.CATCH_APPROVED, at=at, visible_at=at)


def record_decline_event(
    request: CatchRequest, *, at: datetime.datetime, visible_at: datetime.datetime
) -> None:
    """Store the catcher's event for a decline. It stays hidden until *visible_at*."""
    _record_result(
        request, PlayerEventKind.CATCH_DECLINED, at=at, visible_at=visible_at
    )


def record_session_event(
    *,
    owner_id: int,
    fursuit_id: int,
    convention_id: int,
    session_id: int,
    at: datetime.datetime,
) -> None:
    """Store the suit owner's reminder for one catch session, unless it exists."""
    PlayerEvent.objects.bulk_create(
        [
            PlayerEvent(
                recipient_id=owner_id,
                kind=PlayerEventKind.SESSION_ENDING,
                fursuit_id=fursuit_id,
                convention_id=convention_id,
                catch_session_number=session_id,
                occurred_at=at,
                visible_at=at,
            )
        ],
        ignore_conflicts=True,
    )


def _record_result(
    request: CatchRequest,
    kind: PlayerEventKind,
    *,
    at: datetime.datetime,
    visible_at: datetime.datetime,
) -> None:
    # An older API image undoes a decline without this table, so its event can
    # still be here. The new event replaces it.
    PlayerEvent.objects.bulk_create(
        [
            PlayerEvent(
                recipient_id=request.player_id,
                kind=kind,
                player_id=request.player_id,
                fursuit_id=request.fursuit_id,
                convention_id=request.convention_id,
                catch_request_number=request.pk,
                occurred_at=at,
                visible_at=visible_at,
            )
        ],
        update_conflicts=True,
        unique_fields=["catch_request_number", "kind"],
        update_fields=["occurred_at", "visible_at", "is_read"],
    )


def remove_decline_event(request: CatchRequest) -> None:
    """Delete the event of a decline that undo or restore removed."""
    PlayerEvent.objects.filter(
        catch_request_number=request.pk, kind=PlayerEventKind.CATCH_DECLINED
    ).delete()


def remove_approval_event(
    *, player_id: int, fursuit_id: int, convention_id: int
) -> None:
    """Delete the approval event of a catch that an operator removed."""
    PlayerEvent.objects.filter(
        kind=PlayerEventKind.CATCH_APPROVED,
        player_id=player_id,
        fursuit_id=fursuit_id,
        convention_id=convention_id,
    ).delete()


def visible_events(*, now: datetime.datetime) -> QuerySet[PlayerEvent]:
    """Return the events that a reader can show at the database time *now*.

    Every reader uses this rule: the read marks, the inbox (#646), and the worker
    (#689). It hides an event before its ``visible_at`` time. It also hides an event
    from the review deadline of its convention, as the request lists do.

    A decline event also needs a decline that still counts. Undo and restore delete
    the event, but an API image from before #687 only clears ``declined_at``.
    """
    counted_decline = CatchRequest.objects.filter(
        pk=OuterRef("catch_request_number"), declined_at__isnull=False
    )
    return PlayerEvent.objects.filter(
        ~Q(kind=PlayerEventKind.CATCH_DECLINED) | Exists(counted_decline),
        visible_at__lte=now,
        convention__review_deadline_at__gt=now,
    )


def mark_events_read(user: User, kind: PlayerEventKind) -> None:
    """Mark the user's visible events of one kind as read."""
    with transaction.atomic():
        unread = visible_events(now=database_now()).filter(
            recipient_id=user.pk, kind=kind, is_read=False
        )
        PlayerEvent.objects.filter(pk__in=_lock_in_order(unread)).update(is_read=True)


def delete_convention_events(convention_id: int) -> int:
    """Delete every event of one closed convention. The caller locks it."""
    return delete_events(PlayerEvent.objects.filter(convention_id=convention_id))


def delete_old_session_events() -> int:
    """Delete the session events that reached the age limit."""
    with transaction.atomic():
        return delete_events(
            PlayerEvent.objects.filter(
                kind=PlayerEventKind.SESSION_ENDING,
                occurred_at__lte=database_now() - SESSION_EVENT_AGE,
            )
        )


def delete_account_events(user: User, *, suit_ids: list[int]) -> None:
    """Delete the events that the player got or caused, and those of the suits."""
    delete_events(
        PlayerEvent.objects.filter(
            Q(recipient_id=user.pk) | Q(player_id=user.pk) | Q(fursuit_id__in=suit_ids)
        )
    )


def _lock_in_order(events: QuerySet[PlayerEvent]) -> list[int]:
    return list(
        events.select_for_update(of=("self",))
        .order_by("pk")
        .values_list("pk", flat=True)
    )


def delete_events(events: QuerySet[PlayerEvent]) -> int:
    """Delete *events* in the shared lock order, inside the caller's transaction."""
    deleted, _ = PlayerEvent.objects.filter(pk__in=_lock_in_order(events)).delete()
    return deleted
