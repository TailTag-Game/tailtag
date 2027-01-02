"""Stored phones and notification settings for tests (#688)."""

from __future__ import annotations

import datetime

from django.utils import timezone

from accounts.models import User
from notifications.models import Phone

# The shape that the Firebase SDKs create: 22 characters.
INSTALLATION_ID = "cTestOnly0123456789_-A"


def create_phone(
    player: User,
    installation_id: str = INSTALLATION_ID,
    *,
    age: datetime.timedelta = datetime.timedelta(),
) -> Phone:
    """Store one phone whose last refresh was *age* ago."""
    return Phone.objects.create(
        player_id=player.pk,
        installation_id=installation_id,
        refreshed_at=timezone.now() - age,
    )


def create_phones(player: User, count: int, *, prefix: str) -> list[Phone]:
    """Store *count* phones. The first one has the oldest refresh."""
    return [
        create_phone(
            player,
            f"{prefix}-{number}",
            age=datetime.timedelta(days=count - number),
        )
        for number in range(count)
    ]
