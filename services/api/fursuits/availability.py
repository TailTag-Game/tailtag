"""Whether other players can see a suit's name and photo (#567 G2)."""

from __future__ import annotations

from typing import TYPE_CHECKING, cast

from fursuits.models import Fursuit

if TYPE_CHECKING:
    from profiles.models import PlayerProfile


def is_fursuit_available(fursuit: Fursuit) -> bool:
    """A suit is unavailable when it or its owner's profile is disabled.

    Load ``fursuit__owner__player_profile`` to avoid a query per row.
    """
    if not fursuit.is_enabled:
        return False
    profile = cast(
        "PlayerProfile | None", getattr(fursuit.owner, "player_profile", None)
    )
    return profile is None or profile.is_enabled
