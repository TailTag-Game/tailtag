"""One synchronous worker round and stored clock changes for tests (#689)."""

from __future__ import annotations

import datetime
from typing import Any

from django.db.models import F
from django.utils import timezone

from accounts.models import User
from catches.models import CatchRequest
from conventions.models import FursuitCatchSession
from feature_flags.models import FeatureFlag
from notifications.claims import Claim, claim_alerts, finish_alert
from notifications.senders import AlertMessage, FakeSender, Sender, SendResult
from player_events.models import PlayerEvent, PlayerEventKind
from tests.fursuit_tag_test_support import PreviewScenario, create_player
from tests.player_event_test_support import create_event

REQUESTED = PlayerEventKind.CATCH_REQUESTED
AUTOMATIC = PlayerEventKind.CATCH_AUTOMATIC
APPROVED = PlayerEventKind.CATCH_APPROVED
SESSION = PlayerEventKind.SESSION_ENDING
SWITCH = "notifications_enabled"


def turn_switch(*, on: bool, ago: datetime.timedelta = datetime.timedelta()) -> None:
    """Store the switch with its last change *ago*."""
    FeatureFlag.objects.update_or_create(key=SWITCH)
    FeatureFlag.objects.filter(key=SWITCH).update(
        enabled=on, updated_at=timezone.now() - ago
    )


def add_event(
    scenario: PreviewScenario, kind: PlayerEventKind, **values: Any
) -> PlayerEvent:
    """Store one new event of *kind*. A suiter event gets its own new catcher."""
    session = kind == SESSION
    catcher: User | None = values.pop("catcher", None)
    if catcher is None and not session:
        catcher = (
            scenario.catcher
            if kind == APPROVED
            else create_player(f"extra_{User.objects.count()}")[0]
        )
    player_id = None if catcher is None else catcher.pk
    if session:
        values.setdefault("catch_session_number", scenario.session.pk)
    else:
        values.setdefault("catch_request_number", 1_000 + PlayerEvent.objects.count())
    if kind == REQUESTED:
        request = CatchRequest.objects.create(
            player_id=player_id,
            fursuit=scenario.fursuit,
            convention=scenario.convention,
            activation_id=scenario.activation.pk,
            catch_session_id=scenario.session.pk,
            state=values.pop("state", "pending"),
            requested_at=timezone.now(),
        )
        values["catch_request_number"] = request.pk
    return create_event(
        kind,
        fursuit=scenario.fursuit,
        convention=scenario.convention,
        player_id=player_id,
        **values,
    )


def end_session_in(scenario: PreviewScenario, left: datetime.timedelta) -> None:
    """Move the running session so that it ends after *left*."""
    end = timezone.now() + left
    FursuitCatchSession.objects.filter(pk=scenario.session.pk).update(
        started_at=end - datetime.timedelta(hours=12), expires_at=end
    )


def pass_time(seconds: float) -> None:
    """Move every stored event time back, as if *seconds* passed."""
    back = datetime.timedelta(seconds=seconds)
    PlayerEvent.objects.update(
        occurred_at=F("occurred_at") - back,
        visible_at=F("visible_at") - back,
        alert_tried_at=F("alert_tried_at") - back,
        alert_retry_at=F("alert_retry_at") - back,
    )


def claim(**values: Any) -> list[Claim]:
    return claim_alerts(**{"free_sends": 20, **values})


def sender_with(result: SendResult) -> FakeSender:
    """Return a sender that gives *result* for every message."""

    def answer(installation_id: str, message: AlertMessage) -> SendResult:
        return result

    return FakeSender(answer)


def run_round(sender: Sender | None = None) -> list[AlertMessage]:
    """Claim, send, and finish once. Return the messages, one for each alert."""
    sender = sender or FakeSender()
    claims = claim()
    for item in claims:
        finish_alert(
            item,
            [
                (phone, sender.send(phone.installation_id, item.message))
                for phone in item.phones
            ],
        )
    return [item.message for item in claims]


def results() -> list[str | None]:
    """Return the alert result of each event, in the order of the events."""
    return list(
        PlayerEvent.objects.order_by("pk").values_list("alert_result", flat=True)
    )
