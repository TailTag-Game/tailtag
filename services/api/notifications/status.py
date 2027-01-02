"""What the operator console shows about the notification worker (#689 AC33a)."""

from __future__ import annotations

import datetime
from dataclasses import dataclass
from typing import Final

from django.db.models import Min

from conventions.review_deadline import database_now
from notifications.claims import alerts_on_since, waiting_events
from notifications.models import WorkerStatus

RUN_MAX_AGE: Final = datetime.timedelta(minutes=2)
WAIT_MAX_AGE: Final = datetime.timedelta(minutes=5)


@dataclass(frozen=True, slots=True)
class AlertStatus:
    """The state of alerts in one environment. It names no player."""

    now: datetime.datetime
    is_on: bool
    last_run_at: datetime.datetime | None
    oldest_waiting_at: datetime.datetime | None
    """The oldest event that can still cause an alert. None while the switch is off."""

    @property
    def problem(self) -> str | None:
        """Say why players miss alerts, or return None. An off switch is no problem."""
        if not self.is_on:
            return None
        if self.last_run_at is None:
            return "No notification worker has run in this environment"
        if self.now - self.last_run_at > RUN_MAX_AGE:
            return "The notification worker has not run for more than 2 minutes"
        if (
            self.oldest_waiting_at is not None
            and self.now - self.oldest_waiting_at > WAIT_MAX_AGE
        ):
            return "An event has waited more than 5 minutes for its alert"
        return None


def read_alert_status() -> AlertStatus:
    now = database_now()
    since = alerts_on_since()
    oldest = (
        None
        if since is None
        else waiting_events(now=now, since=since).aggregate(at=Min("visible_at"))["at"]
    )
    return AlertStatus(
        now=now,
        is_on=since is not None,
        last_run_at=WorkerStatus.objects.values_list("last_run_at", flat=True).first(),
        oldest_waiting_at=oldest,
    )
