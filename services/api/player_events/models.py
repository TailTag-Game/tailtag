"""One stored event for each thing that happened to a player (#575, #687).

Push notifications (#689) and the inbox (#646) read the same rows. An event holds
record numbers and times. It never holds a name or free text, because an alert can
show on a lock screen.
"""

from __future__ import annotations

import datetime
from typing import ClassVar, Final

from django.db import models

from conventions.models import Convention
from fursuits.models import Fursuit
from profiles.models import PlayerProfile


class PlayerEventKind(models.TextChoices):
    """What happened. Released apps depend on these values."""

    CATCH_REQUESTED = "catch_requested", "Catch requested"
    CATCH_AUTOMATIC = "catch_automatic", "Automatic catch"
    CATCH_APPROVED = "catch_approved", "Catch approved"
    CATCH_DECLINED = "catch_declined", "Catch declined"
    # #689 creates this event. Only its deletion is part of #687 (E7).
    SESSION_ENDING = "session_ending", "Session ending"


# The suit owner gets these. Permanent rule 6 of #575 limits them.
SUITER_KINDS: Final = (
    PlayerEventKind.CATCH_REQUESTED,
    PlayerEventKind.CATCH_AUTOMATIC,
)
# The catcher gets these.
RESULT_KINDS: Final = (PlayerEventKind.CATCH_APPROVED, PlayerEventKind.CATCH_DECLINED)


class PlayerEvent(models.Model):
    """One event for one recipient.

    The recipient and the player link to the profile, not to the user row. A catch
    submission already locks both profiles. A new lock on the owner's user row makes
    a deadlock with a report that the owner sends about the player (#687 E1).

    ``catch_request_number`` is the ID of the request that created the event. It is
    not a foreign key, because cleanup deletes requests.
    """

    id: int
    pk: int
    recipient_id: int
    recipient: models.ForeignKey[PlayerProfile, PlayerProfile] = models.ForeignKey(
        PlayerProfile,
        on_delete=models.PROTECT,
        related_name="received_events",
        # player_events_recipient_kind covers it.
        db_index=False,
    )
    kind: models.CharField[str, str] = models.CharField(
        max_length=32, choices=PlayerEventKind.choices
    )
    player_id: int | None
    player: models.ForeignKey[PlayerProfile | None, PlayerProfile | None] = (
        models.ForeignKey(
            PlayerProfile,
            on_delete=models.PROTECT,
            null=True,
            blank=True,
            related_name="caused_events",
            help_text="The catcher. Empty for an event that no player caused.",
            # player_events_one_suiter_event covers it.
            db_index=False,
        )
    )
    fursuit_id: int
    fursuit: models.ForeignKey[Fursuit, Fursuit] = models.ForeignKey(
        Fursuit, on_delete=models.PROTECT, related_name="player_events"
    )
    convention_id: int
    convention: models.ForeignKey[Convention, Convention] = models.ForeignKey(
        Convention, on_delete=models.PROTECT, related_name="player_events"
    )
    catch_request_number: models.BigIntegerField[int | None, int | None] = (
        models.BigIntegerField(null=True, blank=True)
    )
    counted_declines: models.PositiveIntegerField[int | None, int | None] = (
        models.PositiveIntegerField(
            null=True,
            blank=True,
            help_text="The counted declines at the submission. Suiter events only.",
        )
    )
    occurred_at: models.DateTimeField[datetime.datetime, datetime.datetime] = (
        models.DateTimeField()
    )
    visible_at: models.DateTimeField[datetime.datetime, datetime.datetime] = (
        models.DateTimeField(help_text="No reader shows the event before this time.")
    )
    is_read: models.BooleanField[bool, bool] = models.BooleanField(
        default=False, db_default=False
    )

    class Meta:
        # No operator page shows events (#687).
        default_permissions = ()
        constraints: ClassVar[list[models.BaseConstraint]] = [
            # Permanent rule 6 of #575. Other kinds have no decline number, and
            # PostgreSQL never treats two nulls as equal, so they never conflict.
            models.UniqueConstraint(
                fields=["player", "fursuit", "convention", "counted_declines"],
                name="player_events_one_suiter_event",
            ),
            models.UniqueConstraint(
                fields=["catch_request_number", "kind"],
                name="player_events_one_per_request_kind",
            ),
            models.CheckConstraint(
                condition=models.Q(
                    kind__in=SUITER_KINDS,
                    player__isnull=False,
                    catch_request_number__isnull=False,
                    counted_declines__isnull=False,
                )
                | models.Q(
                    kind__in=RESULT_KINDS,
                    player__isnull=False,
                    catch_request_number__isnull=False,
                    counted_declines__isnull=True,
                )
                | models.Q(
                    kind=PlayerEventKind.SESSION_ENDING,
                    player__isnull=True,
                    catch_request_number__isnull=True,
                    counted_declines__isnull=True,
                ),
                name="player_events_kind_fields",
            ),
        ]
        indexes: ClassVar[list[models.Index]] = [
            models.Index(
                fields=["recipient", "kind"], name="player_events_recipient_kind"
            ),
        ]

    def __str__(self) -> str:
        return f"PlayerEvent {self.pk}: {self.kind}"
