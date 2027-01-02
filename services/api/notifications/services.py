"""Register phones, store notification settings, and delete both (#688).

Lock order: the player's profile, and then phones in primary key order. Two players
who take a phone from each other then do not deadlock. The daily cleanup locks only
phones, and it never waits for a profile.

One rare case stays. The lock cannot include a row that another registration has not
committed yet, so the insert can wait for that row out of order. Two players who both
register the same two phones, in the opposite order and with no pause between the
requests, can then still deadlock. PostgreSQL stops one request, and the next refresh
of the app repeats it.
"""

from __future__ import annotations

import datetime
from collections.abc import Collection, Generator
from contextlib import contextmanager
from typing import Final

from django.db import Error, transaction
from django.db.models import Q, QuerySet

from accounts.models import User
from conventions.review_deadline import database_now
from notifications.models import NotificationSettings, Phone
from profiles.eligibility import eligible_player_profiles, is_participation_eligible
from profiles.models import PlayerProfile

MAX_PHONES: Final = 10
# The app refreshes its phone at each start, so an older phone is not in use.
PHONE_MAX_AGE: Final = datetime.timedelta(days=60)


class PlayerNotEligibleError(Exception):
    """The player has no enabled, completed profile, or must accept the terms."""


class PhoneStorageError(Exception):
    """A database failure, without the text that can hold an installation ID."""

    def __init__(self, error: Error) -> None:
        sqlstate = getattr(error.__cause__, "sqlstate", None)
        super().__init__(f"{type(error).__name__} (SQLSTATE {sqlstate})")


@contextmanager
def _hide_row_values() -> Generator[None]:
    """Replace a database error, because its text can repeat the whole row."""
    try:
        yield
    except Error as error:
        raise PhoneStorageError(error) from None


def register_phone(user: User, installation_id: str) -> None:
    """Store or refresh the player's phone, and move it here from another player.

    The ID is the only proof that the phone is theirs (#688 P1). A player over the
    limit loses the phone with the oldest refresh.
    """
    with _hide_row_values(), transaction.atomic():
        profile = _lock_eligible_profile(user)
        # Lock every phone that this registration can change, before any change.
        _lock_in_order(
            Phone.objects.filter(
                Q(installation_id=installation_id) | Q(player_id=profile.pk)
            )
        )
        # Another player can store the same new ID after the lock above. This
        # statement then waits for that player, and moves the phone.
        Phone.objects.bulk_create(
            [
                Phone(
                    player_id=profile.pk,
                    installation_id=installation_id,
                    refreshed_at=database_now(),
                )
            ],
            update_conflicts=True,
            unique_fields=["installation_id"],
            update_fields=["player", "refreshed_at"],
        )
        others = Phone.objects.filter(player_id=profile.pk).exclude(
            installation_id=installation_id
        )
        over_limit = list(
            others.order_by("-refreshed_at", "-pk").values_list("pk", flat=True)[
                MAX_PHONES - 1 :
            ]
        )
        if over_limit:
            Phone.objects.filter(pk__in=over_limit).delete()


def remove_phone(user: User, installation_id: str) -> None:
    """Delete the player's own phone. Any other ID changes nothing.

    A disabled player can do this too, so that sign-out always works (#688 P9).
    """
    with _hide_row_values():
        Phone.objects.filter(
            player_id=user.pk, installation_id=installation_id
        ).delete()


def get_settings(user: User) -> NotificationSettings:
    """Return the player's settings, or the defaults if none are stored."""
    if not is_participation_eligible(user):
        raise PlayerNotEligibleError
    stored = NotificationSettings.objects.filter(player_id=user.pk).first()
    return stored or NotificationSettings(player_id=user.pk)


def change_settings(user: User, changes: dict[str, object]) -> NotificationSettings:
    """Store *changes* and keep every other setting."""
    with transaction.atomic():
        profile = _lock_eligible_profile(user)
        settings, _ = NotificationSettings.objects.update_or_create(
            player=profile, defaults=changes
        )
    return settings


def delete_old_phones() -> int:
    """Delete the phones that sent no refresh for 60 days."""
    with transaction.atomic():
        return _delete_phones(
            Phone.objects.filter(refreshed_at__lte=database_now() - PHONE_MAX_AGE)
        )


def delete_gone_phones(
    phones: Collection[tuple[int, int, datetime.datetime]],
) -> None:
    """Delete phones that the provider no longer knows (#575 AC31).

    Each one is the key, the player, and the last refresh that the worker read. A
    phone that registered again or moved since then stays.
    """
    if not phones:
        return
    unchanged = Q()
    for pk, player_id, refreshed_at in phones:
        unchanged |= Q(pk=pk, player_id=player_id, refreshed_at=refreshed_at)
    with transaction.atomic():
        _delete_phones(Phone.objects.filter(unchanged))


def delete_player_notifications(player_ids: Collection[int]) -> None:
    """Delete the phones and the settings of players, in the caller's transaction.

    The profiles come first in the lock order. Account deletion already holds its
    own. The simulation cleanup and the rehearsal reset change them later.
    """
    list(
        PlayerProfile.objects.select_for_update(of=("self",))
        .filter(pk__in=player_ids)
        .order_by("pk")
        .values_list("pk", flat=True)
    )
    _delete_phones(Phone.objects.filter(player_id__in=player_ids))
    NotificationSettings.objects.filter(player_id__in=player_ids).delete()


def players_with_notifications(player_ids: Collection[int]) -> set[int]:
    """Return the players who have a phone or stored settings."""
    return set(
        Phone.objects.filter(player_id__in=player_ids).values_list(
            "player_id", flat=True
        )
    ) | set(
        NotificationSettings.objects.filter(player_id__in=player_ids).values_list(
            "player_id", flat=True
        )
    )


def _lock_eligible_profile(user: User) -> PlayerProfile:
    """Lock the player's profile, the first lock of every write here.

    Account deletion takes the same lock first. Without it, a new row and a deletion
    of its player can wait for each other.
    """
    profile = (
        eligible_player_profiles()
        .select_for_update(of=("self",))
        .filter(user_id=user.pk)
        .first()
    )
    if profile is None:
        raise PlayerNotEligibleError
    return profile


def _lock_in_order(phones: QuerySet[Phone]) -> list[int]:
    return list(
        phones.select_for_update(of=("self",))
        .order_by("pk")
        .values_list("pk", flat=True)
    )


def _delete_phones(phones: QuerySet[Phone]) -> int:
    deleted, _ = Phone.objects.filter(pk__in=_lock_in_order(phones)).delete()
    return deleted
