"""The boundary between the notification worker and a push provider (#689 W9).

The worker decides who gets an alert, when, and with which number. A sender only
takes one finished message for one phone and reports what the provider said. #690
adds the Firebase sender here and changes no rule of the worker.

Only the worker process builds a sender (permanent rule 2 of #575).
"""

from __future__ import annotations

import datetime
import time
from collections.abc import Callable
from dataclasses import dataclass
from enum import StrEnum
from typing import Final, Protocol, override

FAKE: Final = "fake"
SENDER_NAMES: Final = (FAKE,)
"""The values of ``NOTIFICATION_SENDER``. #690 adds Firebase."""


@dataclass(frozen=True, slots=True)
class AlertMessage:
    """One fixed text with a number. It holds no name, free text, or link."""

    kind: str
    """The event kind. A new alert of a kind replaces the old one on the phone."""
    title: str
    text: str
    number: int
    quiet: bool
    """Whether the phone shows the alert with no sound and no buzz."""
    expires_at: datetime.datetime
    """The provider must not deliver the message after this time."""


class SendOutcome(StrEnum):
    """What the provider said about one message."""

    ACCEPTED = "accepted"
    TEMPORARY = "temporary"
    """The provider says that a later try can work."""
    GONE = "gone"
    """The provider no longer knows the installation ID."""
    REFUSED = "refused"
    """The provider will never accept this message."""
    UNKNOWN = "unknown"
    """A timeout or an unexpected error. The phone can have the message."""


@dataclass(frozen=True, slots=True)
class SendResult:
    outcome: SendOutcome
    retry_after: datetime.timedelta | None = None
    """The wait that the provider asks for, with ``TEMPORARY`` only."""


class Sender(Protocol):
    """Send one message to one phone.

    Many threads call ``send`` at the same moment. It must return within 12 seconds,
    because the worker has 30 seconds to stop. It must not use the database. An
    exception counts as ``UNKNOWN``. Its text can hold the installation ID, so nobody
    may log it.
    """

    def send(self, installation_id: str, message: AlertMessage) -> SendResult: ...


type Answer = Callable[[str, AlertMessage], SendResult]


class FakeSender(Sender):
    """A sender that contacts nobody. It accepts every message by default."""

    def __init__(
        self, answer: Answer | None = None, *, delay_seconds: float = 0
    ) -> None:
        self._answer = answer
        self._delay_seconds = delay_seconds

    @override
    def send(self, installation_id: str, message: AlertMessage) -> SendResult:
        if self._delay_seconds:
            time.sleep(self._delay_seconds)
        if self._answer is None:
            return SendResult(SendOutcome.ACCEPTED)
        return self._answer(installation_id, message)


def parse_sender_name(value: str | None) -> str:
    """Return the sender name. Unset means the fake one.

    An unknown name stops the start. The error does not repeat the value.
    """
    if not value:
        return FAKE
    if value not in SENDER_NAMES:
        raise RuntimeError(
            f"NOTIFICATION_SENDER must be one of: {', '.join(SENDER_NAMES)}."
        )
    return value


def build_sender(name: str) -> Sender:
    """Build the sender that the worker settings name."""
    if parse_sender_name(name) == FAKE:
        return FakeSender()
    raise NotImplementedError(name)
