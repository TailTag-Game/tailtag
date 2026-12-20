"""Player reports about a suit or a player (#567).

A report points to its target record. It holds the name text at report time,
never a photo key, photo URL, or photo copy (#567 G9).
"""

from __future__ import annotations

import datetime
from typing import ClassVar, Final

from django.conf import settings
from django.db import models

from accounts.models import User
from fursuits.models import Fursuit
from fursuits.normalization import FURSUIT_BIO_MAX_LENGTH
from profiles.models import PlayerProfile

NOTE_MAX_LENGTH: Final = 500


class ReportTarget(models.TextChoices):
    SUIT = "suit", "Suit"
    PLAYER = "player", "Player"


class ReportReason(models.TextChoices):
    INAPPROPRIATE_PHOTO = "inappropriate_photo", "Inappropriate photo"
    INAPPROPRIATE_NAME = "inappropriate_name", "Inappropriate name"
    INAPPROPRIATE_BIO = "inappropriate_bio", "Inappropriate bio"
    HARASSMENT = "harassment", "Harassment"
    IMPERSONATION = "impersonation", "Impersonation"
    UNDER_18 = "under_18", "May be under 18"
    OTHER = "other", "Other"


# The reasons that each target type takes (#567 G6, #574 G4).
SUIT_REASONS: Final = (
    ReportReason.INAPPROPRIATE_PHOTO,
    ReportReason.INAPPROPRIATE_NAME,
    ReportReason.INAPPROPRIATE_BIO,
    ReportReason.IMPERSONATION,
    ReportReason.UNDER_18,
    ReportReason.OTHER,
)
PLAYER_REASONS: Final = (
    ReportReason.INAPPROPRIATE_NAME,
    ReportReason.HARASSMENT,
    ReportReason.IMPERSONATION,
    ReportReason.UNDER_18,
    ReportReason.OTHER,
)
REASONS_BY_TARGET: Final = {
    ReportTarget.SUIT: SUIT_REASONS,
    ReportTarget.PLAYER: PLAYER_REASONS,
}


class ReportStatus(models.TextChoices):
    OPEN = "open", "Open"
    CLOSED = "closed", "Closed"


class ReportResolution(models.TextChoices):
    ACTION_TAKEN = "action_taken", "Action taken"
    NO_ACTION = "no_action", "No action"


class Report(models.Model):
    """One player's report of one suit or one player.

    Deleting the reporter, the suit, or the profile deletes the report.
    Account deletion also deletes them in its own transaction (#567 G11).
    """

    id: int
    pk: int
    reporter_id: int
    fursuit_id: int | None
    player_profile_id: int | None
    closed_by_id: int | None
    reporter: models.ForeignKey[User, User] = models.ForeignKey(
        settings.AUTH_USER_MODEL,
        on_delete=models.CASCADE,
        related_name="reports_made",
    )
    target_type: models.CharField[str, str] = models.CharField(
        max_length=8, choices=ReportTarget.choices
    )
    fursuit: models.ForeignKey[Fursuit | None, Fursuit | None] = models.ForeignKey(
        Fursuit,
        on_delete=models.CASCADE,
        null=True,
        blank=True,
        related_name="reports",
    )
    player_profile: models.ForeignKey[PlayerProfile | None, PlayerProfile | None] = (
        models.ForeignKey(
            PlayerProfile,
            on_delete=models.CASCADE,
            null=True,
            blank=True,
            related_name="reports",
        )
    )
    reason: models.CharField[str, str] = models.CharField(
        max_length=32, choices=ReportReason.choices
    )
    note: models.CharField[str, str] = models.CharField(
        max_length=NOTE_MAX_LENGTH, blank=True, default=""
    )
    snapshot: models.CharField[str, str] = models.CharField(
        max_length=128,
        help_text="The suit name, or the player's handle and display name, "
        "when the player sent the report.",
    )
    bio_snapshot: models.CharField[str, str] = models.CharField(
        max_length=FURSUIT_BIO_MAX_LENGTH,
        blank=True,
        default="",
        db_default="",
        help_text="The suit bio when the player sent the report.",
    )
    created_at: models.DateTimeField[datetime.datetime, datetime.datetime] = (
        models.DateTimeField()
    )
    status: models.CharField[str, str] = models.CharField(
        max_length=8, choices=ReportStatus.choices, default=ReportStatus.OPEN
    )
    resolution: models.CharField[str | None, str | None] = models.CharField(
        max_length=16,
        choices=ReportResolution.choices,
        null=True,
        blank=True,
    )
    closed_at: models.DateTimeField[
        datetime.datetime | None, datetime.datetime | None
    ] = models.DateTimeField(null=True, blank=True)
    closed_by: models.ForeignKey[User | None, User | None] = models.ForeignKey(
        settings.AUTH_USER_MODEL,
        on_delete=models.PROTECT,
        null=True,
        blank=True,
        related_name="+",
    )

    class Meta:
        default_permissions = ("view",)
        permissions: ClassVar[list[tuple[str, str]]] = [
            ("close_report", "Can close a report"),
        ]
        ordering: ClassVar[list[str]] = ["-status", "-created_at", "-pk"]
        indexes: ClassVar[list[models.Index]] = [
            models.Index(
                fields=["reporter", "created_at"],
                name="reports_reporter_created_idx",
            ),
            models.Index(
                fields=["status", "created_at"], name="reports_status_created_idx"
            ),
            models.Index(fields=["closed_at"], name="reports_closed_at_idx"),
        ]
        constraints: ClassVar[list[models.BaseConstraint]] = [
            models.CheckConstraint(
                condition=models.Q(
                    target_type=ReportTarget.SUIT,
                    fursuit__isnull=False,
                    player_profile__isnull=True,
                    reason__in=[reason.value for reason in SUIT_REASONS],
                )
                | models.Q(
                    target_type=ReportTarget.PLAYER,
                    fursuit__isnull=True,
                    player_profile__isnull=False,
                    reason__in=[reason.value for reason in PLAYER_REASONS],
                ),
                name="reports_report_target_and_reason_valid",
            ),
            models.CheckConstraint(
                condition=models.Q(
                    status=ReportStatus.OPEN,
                    resolution__isnull=True,
                    closed_at__isnull=True,
                    closed_by__isnull=True,
                )
                | models.Q(
                    status=ReportStatus.CLOSED,
                    resolution__in=ReportResolution.values,
                    closed_at__isnull=False,
                    closed_by__isnull=False,
                ),
                name="reports_report_close_complete",
            ),
            models.CheckConstraint(
                condition=~models.Q(snapshot=""),
                name="reports_report_snapshot_not_empty",
            ),
            # One open report per reporter and target (#567 G8).
            models.UniqueConstraint(
                fields=["reporter", "fursuit"],
                condition=models.Q(status=ReportStatus.OPEN, fursuit__isnull=False),
                name="reports_report_one_open_per_suit",
            ),
            models.UniqueConstraint(
                fields=["reporter", "player_profile"],
                condition=models.Q(
                    status=ReportStatus.OPEN, player_profile__isnull=False
                ),
                name="reports_report_one_open_per_player",
            ),
        ]

    def __str__(self) -> str:
        return f"Report {self.pk}"
