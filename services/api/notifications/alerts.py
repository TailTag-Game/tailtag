"""The fixed alert texts of #575 and #689."""

from __future__ import annotations

import datetime
from dataclasses import dataclass
from typing import Final

from notifications.senders import AlertMessage
from player_events.models import PlayerEventKind


@dataclass(frozen=True, slots=True)
class AlertText:
    title: str
    one: str
    many: str
    """The text for two or more. It holds ``{n}``."""


# A declined catch has no alert. It goes to the inbox only (#575 G6).
ALERT_TEXTS: Final[dict[PlayerEventKind, AlertText]] = {
    PlayerEventKind.CATCH_REQUESTED: AlertText(
        title="Catch requests",
        one="1 catch request to review",
        many="{n} catch requests to review",
    ),
    PlayerEventKind.CATCH_AUTOMATIC: AlertText(
        title="New catch",
        one="Your suit was caught",
        many="{n} new catches of your suits",
    ),
    PlayerEventKind.CATCH_APPROVED: AlertText(
        title="Catch approved",
        one="Your catch was approved",
        many="{n} of your catches were approved",
    ),
    PlayerEventKind.SESSION_ENDING: AlertText(
        title="Out for catching ends soon",
        one="Your suit is out for less than 30 more minutes",
        many="{n} suits are out for less than 30 more minutes",
    ),
}
ALERT_KINDS: Final = tuple(ALERT_TEXTS)


def build_message(
    kind: PlayerEventKind, number: int, *, quiet: bool, expires_at: datetime.datetime
) -> AlertMessage:
    """Fill the number into the fixed text of *kind*."""
    if number < 1:
        raise ValueError("An alert needs a positive number.")
    text = ALERT_TEXTS[kind]
    return AlertMessage(
        kind=kind.value,
        title=text.title,
        text=text.one if number == 1 else text.many.format(n=number),
        number=number,
        quiet=quiet,
        expires_at=expires_at,
    )
