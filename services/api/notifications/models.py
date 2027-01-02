"""The phones of a player, and the alerts that the player wants (#575, #688).

The notification worker (#689) reads both. The API only stores them and never sends.
The worker also keeps one status row here.

The phones and the settings link to the player profile, not to the user row. A registration locks
the profile first. A link to the user row makes a deadlock possible with a report,
as it did for player events (#687 E1).
"""

from __future__ import annotations

import datetime
from typing import ClassVar, Final

from django.db import models

from profiles.models import PlayerProfile

INSTALLATION_ID_MAX_LENGTH: Final = 64


class Phone(models.Model):
    """One copy of the app on one phone. It belongs to one player at a time.

    ``installation_id`` is private data. No log, error report, response, or operator
    page shows it (#688 AC19). The table has no check constraint on it, because
    PostgreSQL repeats the whole row in the error of a failed check.
    """

    id: int
    pk: int
    player_id: int
    player: models.ForeignKey[PlayerProfile, PlayerProfile] = models.ForeignKey(
        PlayerProfile,
        on_delete=models.PROTECT,
        related_name="phones",
        # notifications_phone_refresh covers it.
        db_index=False,
    )
    installation_id: models.CharField[str, str] = models.CharField(
        max_length=INSTALLATION_ID_MAX_LENGTH
    )
    refreshed_at: models.DateTimeField[datetime.datetime, datetime.datetime] = (
        models.DateTimeField(help_text="The last registration or refresh.")
    )

    class Meta:
        # No operator page shows phones (#688 AC19).
        default_permissions = ()
        constraints: ClassVar[list[models.BaseConstraint]] = [
            models.UniqueConstraint(
                fields=["installation_id"],
                name="notifications_phone_one_per_installation",
            ),
        ]
        indexes: ClassVar[list[models.Index]] = [
            models.Index(
                fields=["player", "refreshed_at"],
                name="notifications_phone_refresh",
            ),
        ]

    def __str__(self) -> str:
        """Represent the phone without its installation ID."""
        return f"Phone {self.pk}"


class CatchRequestAlerts(models.TextChoices):
    """How a suit owner gets alerts. Released apps depend on these values."""

    BALANCED = "balanced", "Balanced"
    QUIET = "quiet", "Quiet"
    OFF = "off", "Off"


class NotificationSettings(models.Model):
    """The alerts that one player wants.

    A player who changed nothing has no row, and the defaults here apply (#688 P8).
    """

    pk: int
    player_id: int
    player: models.OneToOneField[PlayerProfile, PlayerProfile] = models.OneToOneField(
        PlayerProfile,
        on_delete=models.PROTECT,
        primary_key=True,
        related_name="notification_settings",
    )
    catch_requests: models.CharField[str, str] = models.CharField(
        max_length=16,
        choices=CatchRequestAlerts.choices,
        default=CatchRequestAlerts.BALANCED,
        help_text="Every alert about the player's suits: requests and automatic catches.",
    )
    catch_results: models.BooleanField[bool, bool] = models.BooleanField(
        default=True, help_text="Alerts about approved catches of the player."
    )
    session_reminders: models.BooleanField[bool, bool] = models.BooleanField(
        default=True, help_text="The alert before a catch session ends."
    )

    class Meta:
        default_permissions = ()

    def __str__(self) -> str:
        return f"Notification settings of player {self.pk}"


class WorkerStatus(models.Model):
    """The one status row of the notification worker (#689). It has no player data.

    A worker locks this row while it claims events, so only one worker claims at a
    time (#689 W3). The first worker run creates the row.
    """

    ROW: Final = 1

    pk: int
    id: models.PositiveSmallIntegerField[int, int] = models.PositiveSmallIntegerField(
        primary_key=True, default=ROW
    )
    last_run_at: models.DateTimeField[
        datetime.datetime | None, datetime.datetime | None
    ] = models.DateTimeField(null=True, blank=True)

    class Meta:
        default_permissions = ()
        constraints: ClassVar[list[models.BaseConstraint]] = [
            models.CheckConstraint(
                condition=models.Q(pk=1), name="notifications_workerstatus_one_row"
            ),
        ]

    def __str__(self) -> str:
        return "Notification worker status"
