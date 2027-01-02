"""Decide which alerts go out, and store the result of each one (#689).

A claim is saved on the events before the send. A worker that stops too early can
then lose an alert, but no worker sends one twice.

Locks: a claim takes the status row first, and then event rows in primary key order.
It skips every row that another transaction holds, so it never waits. It never locks
a profile, because a submission locks it in each catch. ``finish_alert`` locks phones
and events in two separate transactions.

One query plan note: no index covers the alert columns, because each index adds work
to a catch submission. Every query here starts at ``first_id``, the first event of
about the last hour, and reads the primary key from there.
"""

from __future__ import annotations

import datetime
from collections import defaultdict
from collections.abc import Collection, Iterable, Sequence
from dataclasses import dataclass, field
from typing import Final, cast

from django.db import transaction
from django.db.models import Count, Max, Min, OuterRef, Q, QuerySet, Subquery

from catches.models import CatchRequest, CatchRequestState
from catches.owner_requests import open_pending_requests
from conventions.models import FursuitCatchSession
from conventions.review_deadline import database_now
from feature_flags.models import FeatureFlag
from notifications.alerts import ALERT_KINDS, build_message
from notifications.models import (
    CatchRequestAlerts,
    NotificationSettings,
    Phone,
    WorkerStatus,
)
from notifications.reminders import REMINDER_MIN_LEFT
from notifications.senders import AlertMessage, SendOutcome, SendResult
from notifications.services import delete_gone_phones
from observability.outcomes import Outcome, Reason, Signal, record_outcome
from player_events.models import (
    SUITER_KINDS,
    AlertResult,
    PlayerEvent,
    PlayerEventKind,
)
from player_events.services import visible_events
from profiles.eligibility import eligible_player_profiles

NOTIFICATIONS_ENABLED_FLAG: Final = "notifications_enabled"

ALERT_GAP: Final = datetime.timedelta(seconds=30)
EVENT_MAX_AGE: Final = datetime.timedelta(hours=1)
MESSAGE_LIFETIME: Final = datetime.timedelta(hours=6)
RETRY_MAX_WAIT: Final = datetime.timedelta(minutes=5)
# No send takes this long. A claim with no result after it has no live worker.
_CLAIM_MAX_AGE: Final = datetime.timedelta(minutes=2)
_RUN_RECORD_GAP: Final = datetime.timedelta(seconds=10)
_MAX_PLAYERS: Final = 200
_MAX_OLD_EVENTS: Final = 1000
# An open transaction can hold a lower event number than a committed one.
_OPEN_TRANSACTION_MARGIN: Final = 1000


@dataclass(frozen=True, slots=True)
class PhoneTarget:
    """One phone as the worker read it. Its text form hides the installation ID."""

    pk: int
    player_id: int
    refreshed_at: datetime.datetime
    installation_id: str = field(repr=False)


@dataclass(frozen=True, slots=True)
class Claim:
    """One alert for one player, saved as claimed and ready to send."""

    player_id: int
    event_ids: tuple[int, ...]
    phones: tuple[PhoneTarget, ...]
    message: AlertMessage
    claimed_at: datetime.datetime
    """It tells this claim from a later one of the same events."""
    last_wait: datetime.timedelta
    """The wait before this try. Zero means the first try."""


@dataclass(slots=True)
class _Plan:
    claims: list[Claim] = field(default_factory=list[Claim])
    skips: dict[Reason, list[int]] = field(
        default_factory=lambda: defaultdict[Reason, list[int]](list)
    )

    def skip(self, events: Iterable[PlayerEvent], reason: Reason) -> None:
        self.skips[reason].extend(event.pk for event in events)


def alerts_on_since() -> datetime.datetime | None:
    """Return when the operator switch turned on, or None while it is off."""
    return (
        FeatureFlag.objects.filter(key=NOTIFICATIONS_ENABLED_FLAG, enabled=True)
        .values_list("updated_at", flat=True)
        .first()
    )


def waiting_events(
    *, now: datetime.datetime, since: datetime.datetime
) -> QuerySet[PlayerEvent]:
    """Return the events that can still cause an alert.

    An event from before the last change of the switch never can, also if no worker
    ran at that time (#689 AC32a).
    """
    return visible_events(now=now).filter(
        kind__in=ALERT_KINDS,
        alert_result__isnull=True,
        visible_at__gt=_oldest_allowed(now=now, since=since),
    )


def _oldest_allowed(
    *, now: datetime.datetime, since: datetime.datetime
) -> datetime.datetime:
    return max(now - EVENT_MAX_AGE, since)


def first_recent_event_id(after: int = 0) -> int:
    """Return an event number below every event of the last hour."""
    limit = database_now() - EVENT_MAX_AGE - datetime.timedelta(minutes=10)
    numbers = PlayerEvent.objects.filter(pk__gte=after).values_list("pk", flat=True)
    first = numbers.filter(occurred_at__gt=limit).order_by("pk").first()
    if first is None:
        first = numbers.order_by("-pk").first() or 0
    return max(after, first - _OPEN_TRANSACTION_MARGIN)


def claim_alerts(*, free_sends: int, first_id: int = 0) -> list[Claim]:
    """Claim alerts for players who are due, until *free_sends* phones are in use.

    The last claim can use more, because one alert goes to every phone of a player.
    """
    with transaction.atomic():
        status = _lock_status()
        if status is None:
            return []
        now = database_now()
        _record_run(status, now)
        since = alerts_on_since()
        if since is None:
            return []
        _skip_old_events(now=now, since=since, first_id=first_id)
        waiting = waiting_events(now=now, since=since).filter(pk__gte=first_id)
        players = _due_players(waiting, now=now, first_id=first_id)
        if not players:
            return []
        plan = _plan(waiting, players, now=now, free_sends=free_sends)
        _save(plan, now=now)
        return plan.claims


def _lock_status() -> WorkerStatus | None:
    """Lock the status row, or return None if another worker claims now."""
    row = WorkerStatus.objects.select_for_update(skip_locked=True)
    status = row.first()
    if status is None:
        # The first run creates the row. A row that another worker holds stays.
        WorkerStatus.objects.bulk_create(
            [WorkerStatus(pk=WorkerStatus.ROW)], ignore_conflicts=True
        )
        status = row.first()
    return status


def _record_run(status: WorkerStatus, now: datetime.datetime) -> None:
    """Store the time of this run, at most every 10 seconds.

    It shares the transaction of the claim. If the claim fails, then the time does not
    move, and the console shows the worker as stopped.
    """
    if status.last_run_at is None or status.last_run_at <= now - _RUN_RECORD_GAP:
        status.last_run_at = now
        status.save(update_fields=["last_run_at"])


def _skip_old_events(
    *, now: datetime.datetime, since: datetime.datetime, first_id: int
) -> None:
    """Skip the events that waited too long, and those from before the switch."""
    old = dict(
        PlayerEvent.objects.select_for_update(skip_locked=True)
        .filter(
            pk__gte=first_id,
            kind__in=ALERT_KINDS,
            alert_result__isnull=True,
            visible_at__lte=_oldest_allowed(now=now, since=since),
        )
        .order_by("pk")
        .values_list("pk", "visible_at")[:_MAX_OLD_EVENTS]
    )
    if not old:
        return
    too_old = [pk for pk, at in old.items() if at <= now - EVENT_MAX_AGE]
    _mark_skipped(too_old, Reason.TOO_OLD)
    _mark_skipped(sorted(set(old) - set(too_old)), Reason.SWITCH_OFF)


def _due_players(
    waiting: QuerySet[PlayerEvent], *, now: datetime.datetime, first_id: int
) -> list[int]:
    """Return the players who can get an alert now, the longest wait first."""
    busy = PlayerEvent.objects.filter(pk__gte=first_id).filter(
        Q(alert_tried_at__gt=now - ALERT_GAP)
        | Q(
            alert_result=AlertResult.CLAIMED,
            alert_tried_at__gt=now - _CLAIM_MAX_AGE,
        )
    )
    return list(
        waiting.exclude(recipient_id__in=busy.values("recipient_id"))
        .order_by()
        .values("recipient_id")
        .annotate(oldest=Min("visible_at"), retry_at=Max("alert_retry_at"))
        .filter(Q(retry_at__isnull=True) | Q(retry_at__lte=now))
        .order_by("oldest", "recipient_id")
        .values_list("recipient_id", flat=True)[:_MAX_PLAYERS]
    )


def _plan(
    waiting: QuerySet[PlayerEvent],
    players: Sequence[int],
    *,
    now: datetime.datetime,
    free_sends: int,
) -> _Plan:
    newest_state = (
        CatchRequest.objects.filter(
            player_id=OuterRef("player_id"),
            fursuit_id=OuterRef("fursuit_id"),
            convention_id=OuterRef("convention_id"),
        )
        .order_by("-requested_at", "-pk")
        .values("state")[:1]
    )
    groups: dict[int, dict[PlayerEventKind, list[PlayerEvent]]] = defaultdict(
        lambda: defaultdict(list)
    )
    events = list(
        waiting.filter(recipient_id__in=players)
        .annotate(newest_request_state=Subquery(newest_state))
        .select_for_update(skip_locked=True, of=("self",))
        .order_by("pk")
    )
    # The first event of each list is the oldest, and so is the first kind.
    for event in sorted(events, key=lambda event: (event.visible_at, event.pk)):
        groups[event.recipient_id][PlayerEventKind(event.kind)].append(event)
    facts = _read_facts(players, now=now)

    plan = _Plan()
    for player_id in players:
        kinds = groups.get(player_id)
        if not kinds:
            continue
        everything = [event for group in kinds.values() for event in group]
        if player_id not in facts.eligible:
            plan.skip(everything, Reason.RECIPIENT_INELIGIBLE)
            continue
        phones = facts.phones.get(player_id)
        if not phones:
            plan.skip(everything, Reason.NO_PHONE)
            continue
        if free_sends <= 0:
            continue
        claim = _plan_player(plan, facts, player_id, kinds, tuple(phones), now=now)
        if claim is not None:
            plan.claims.append(claim)
            free_sends -= len(phones)
    return plan


@dataclass(frozen=True, slots=True)
class _Facts:
    """What the worker reads at the time of sending, for all due players."""

    eligible: set[int]
    phones: dict[int, list[PhoneTarget]]
    settings: dict[int, NotificationSettings]
    pending: dict[int, int]
    unread: dict[tuple[int, str], int]
    reminders: dict[int, dict[int, datetime.datetime]]
    """For each player, the end of the running session of each reminded suit."""


def _read_facts(players: Collection[int], *, now: datetime.datetime) -> _Facts:
    phones: dict[int, list[PhoneTarget]] = defaultdict(list)
    for phone in Phone.objects.filter(player_id__in=players).order_by("pk"):
        phones[phone.player_id].append(
            PhoneTarget(
                pk=phone.pk,
                player_id=phone.player_id,
                refreshed_at=phone.refreshed_at,
                installation_id=phone.installation_id,
            )
        )
    unread = visible_events(now=now).filter(recipient_id__in=phones, is_read=False)
    return _Facts(
        eligible=set(
            eligible_player_profiles()
            .filter(user_id__in=players)
            .values_list("user_id", flat=True)
        ),
        phones=phones,
        settings={
            row.player_id: row
            for row in NotificationSettings.objects.filter(player_id__in=phones)
        },
        pending=dict(
            open_pending_requests(now=now)
            .filter(fursuit__owner_id__in=phones)
            .order_by()
            .values("fursuit__owner_id")
            .annotate(total=Count("pk"))
            .values_list("fursuit__owner_id", "total")
        ),
        unread={
            (player_id, kind): total
            for player_id, kind, total in unread.order_by()
            .values("recipient_id", "kind")
            .annotate(total=Count("pk"))
            .values_list("recipient_id", "kind", "total")
        },
        reminders=_running_reminders(unread, now=now),
    )


def _running_reminders(
    unread: QuerySet[PlayerEvent], *, now: datetime.datetime
) -> dict[int, dict[int, datetime.datetime]]:
    """Return the suits with an unread reminder whose session still runs (W1)."""
    reminded = list(
        unread.filter(kind=PlayerEventKind.SESSION_ENDING).values_list(
            "recipient_id", "fursuit_id", "catch_session_number"
        )
    )
    ends = dict(
        FursuitCatchSession.objects.filter(
            pk__in=[number for _, _, number in reminded],
            ended_at__isnull=True,
            expires_at__gt=now,
        ).values_list("pk", "expires_at")
        if reminded
        else ()
    )
    running: dict[int, dict[int, datetime.datetime]] = defaultdict(dict)
    for player_id, fursuit_id, number in reminded:
        end = ends.get(cast(int, number))
        if end is not None:
            running[player_id][fursuit_id] = end
    return running


def _plan_player(
    plan: _Plan,
    facts: _Facts,
    player_id: int,
    kinds: dict[PlayerEventKind, list[PlayerEvent]],
    phones: tuple[PhoneTarget, ...],
    *,
    now: datetime.datetime,
) -> Claim | None:
    """Claim the oldest kind that deserves an alert, and skip those before it.

    The other kinds keep waiting for their own turn (#689 W8).
    """
    settings = facts.settings.get(player_id) or NotificationSettings(
        player_id=player_id
    )
    for kind, events in kinds.items():
        if not _wants(settings, kind):
            plan.skip(events, Reason.SETTING_OFF)
            continue
        number = _number(facts, player_id, kind)
        if not number or not any(
            _is_news(event, facts, player_id, now=now) for event in events
        ):
            plan.skip(events, Reason.NOTHING_NEW)
            continue
        return Claim(
            player_id=player_id,
            event_ids=tuple(event.pk for event in events),
            phones=phones,
            message=build_message(
                kind,
                number,
                quiet=(
                    kind in SUITER_KINDS
                    and settings.catch_requests == CatchRequestAlerts.QUIET.value
                ),
                expires_at=(
                    min(facts.reminders[player_id].values())
                    if kind == PlayerEventKind.SESSION_ENDING
                    else now + MESSAGE_LIFETIME
                ),
            ),
            claimed_at=now,
            last_wait=max(
                (
                    event.alert_retry_at - event.alert_tried_at
                    for event in events
                    if event.alert_retry_at is not None
                    and event.alert_tried_at is not None
                ),
                default=datetime.timedelta(),
            ),
        )
    return None


def _wants(settings: NotificationSettings, kind: PlayerEventKind) -> bool:
    if kind in SUITER_KINDS:
        return settings.catch_requests != CatchRequestAlerts.OFF.value
    if kind == PlayerEventKind.CATCH_APPROVED:
        return settings.catch_results
    return settings.session_reminders


def _number(facts: _Facts, player_id: int, kind: PlayerEventKind) -> int:
    """Return the number that the alert of *kind* shows now (#689 AC26)."""
    if kind == PlayerEventKind.CATCH_REQUESTED:
        return facts.pending.get(player_id, 0)
    if kind == PlayerEventKind.SESSION_ENDING:
        return len(facts.reminders.get(player_id, ()))
    return facts.unread.get((player_id, kind.value), 0)


def _is_news(
    event: PlayerEvent, facts: _Facts, player_id: int, *, now: datetime.datetime
) -> bool:
    """Return whether the event alone deserves an alert (#689 AC26a, AC28d)."""
    if event.is_read:
        return False
    if event.kind == PlayerEventKind.CATCH_REQUESTED.value:
        state = cast(str | None, getattr(event, "newest_request_state", None))
        return state == CatchRequestState.PENDING.value
    if event.kind == PlayerEventKind.SESSION_ENDING.value:
        end = facts.reminders.get(player_id, {}).get(event.fursuit_id)
        return end is not None and end - now >= REMINDER_MIN_LEFT
    return True


def _save(plan: _Plan, *, now: datetime.datetime) -> None:
    claimed = [pk for claim in plan.claims for pk in claim.event_ids]
    if claimed:
        PlayerEvent.objects.filter(pk__in=claimed).update(
            alert_result=AlertResult.CLAIMED, alert_tried_at=now
        )
    for reason, skipped in plan.skips.items():
        _mark_skipped(skipped, reason)


def _mark_skipped(event_ids: Collection[int], reason: Reason) -> None:
    if not event_ids:
        return
    PlayerEvent.objects.filter(pk__in=event_ids).update(
        alert_result=AlertResult.SKIPPED
    )
    _count(Outcome.SKIPPED, reason, count=len(event_ids))


def finish_alert(
    claim: Claim, results: Sequence[tuple[PhoneTarget, SendResult]]
) -> None:
    """Store what happened to a claimed alert. A repeat changes nothing.

    The worker repeats this call if the database fails. The first call can still have
    worked, and then the events can already belong to a later claim.
    """
    delete_gone_phones(
        [
            (phone.pk, phone.player_id, phone.refreshed_at)
            for phone, result in results
            if result.outcome == SendOutcome.GONE
        ]
    )
    outcomes = {result.outcome for _, result in results}
    with transaction.atomic():
        events = PlayerEvent.objects.filter(
            pk__in=list(
                PlayerEvent.objects.select_for_update()
                .filter(
                    pk__in=claim.event_ids,
                    alert_result=AlertResult.CLAIMED,
                    alert_tried_at=claim.claimed_at,
                )
                .order_by("pk")
                .values_list("pk", flat=True)
            )
        )
        now = database_now()
        if SendOutcome.ACCEPTED in outcomes:
            if events.update(alert_result=AlertResult.SENT, alert_tried_at=now):
                _count(Outcome.SENT)
        elif SendOutcome.TEMPORARY in outcomes and SendOutcome.UNKNOWN not in outcomes:
            # No phone can have the alert, so the events wait again (#689 AC29a).
            events.update(
                alert_result=None,
                alert_tried_at=now,
                alert_retry_at=now + _next_wait(claim, results),
            )
        elif events.update(alert_result=AlertResult.FAILED, alert_tried_at=now):
            _count(Outcome.FAILED, _failure_reason(outcomes))


def _next_wait(
    claim: Claim, results: Sequence[tuple[PhoneTarget, SendResult]]
) -> datetime.timedelta:
    """Double the last wait up to 5 minutes, or wait as long as the provider asks."""
    asked = [result.retry_after for _, result in results if result.retry_after]
    return max(ALERT_GAP, min(claim.last_wait * 2, RETRY_MAX_WAIT), *asked)


def _failure_reason(outcomes: Collection[SendOutcome]) -> Reason:
    if SendOutcome.UNKNOWN in outcomes:
        return Reason.UNKNOWN_RESULT
    if SendOutcome.REFUSED in outcomes:
        return Reason.REFUSED
    return Reason.PHONE_GONE


def _count(outcome: Outcome, reason: Reason | None = None, *, count: int = 1) -> None:
    transaction.on_commit(
        lambda: record_outcome(Signal.NOTIFICATION_ALERT, outcome, reason, count=count)
    )
