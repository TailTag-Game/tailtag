"""Name the player, suit, and convention of a catch record (#576 AC24 to AC26).

Each name belongs to its own area, so it needs that area's view permission.
Without it, the pages show the ID only, and the search does not match the name.
"""

from __future__ import annotations

import uuid
from collections.abc import Iterable, Sequence
from dataclasses import dataclass
from typing import Any

from django.contrib.admin import AdminSite
from django.db.models import Q
from django.http import HttpRequest
from django.urls import reverse

from catches.models import Catch, CatchBlock, CatchRequest
from conventions.models import Convention
from fursuits.models import Fursuit
from operator_audit.admin_actions import parse_admin_object_id
from profiles.models import PlayerProfile

from .moderation import record_name
from .pages import SelectFilter, can_view, select_filter

type CatchRecord = Catch | CatchRequest | CatchBlock


@dataclass(frozen=True)
class Party:
    """One player, suit, or convention. ``url`` is None without permission."""

    name: str
    url: str | None


@dataclass(frozen=True)
class ParticipantRow:
    """One catch record with the names that the user can view."""

    record: CatchRecord
    player_id: int
    player: Party
    suit: Party
    convention: Party
    time_zone: str | None


def player_id_of(record: CatchRecord) -> int:
    """Return the TailTag user ID of the player."""
    return record.catcher_user_id if isinstance(record, Catch) else record.player_id


def participant_rows(
    site: AdminSite, request: HttpRequest, records: Iterable[Any]
) -> list[ParticipantRow]:
    """Add the names with one query for each record type."""
    items: Sequence[CatchRecord] = list(records)
    players: dict[int, PlayerProfile] = {}
    suits: dict[int, Fursuit] = {}
    if can_view(site, request, PlayerProfile):
        players = PlayerProfile.objects.in_bulk({player_id_of(row) for row in items})
    if can_view(site, request, Fursuit):
        suits = Fursuit.objects.in_bulk({row.fursuit_id for row in items})
    # The time zone is needed also without the permission to view the name.
    conventions = Convention.objects.in_bulk({row.convention_id for row in items})
    show_conventions = can_view(site, request, Convention)

    rows: list[ParticipantRow] = []
    for record in items:
        user_id = player_id_of(record)
        player = players.get(user_id)
        suit = suits.get(record.fursuit_id)
        convention = conventions[record.convention_id]
        rows.append(
            ParticipantRow(
                record=record,
                player_id=user_id,
                player=Party(f"TailTag user {user_id}", None)
                if player is None
                else Party(
                    record_name(player),
                    reverse("admin:console_player", args=(user_id,)),
                ),
                suit=Party(f"Suit {record.fursuit_id}", None)
                if suit is None
                else Party(suit.name, reverse("admin:console_suit", args=(suit.pk,))),
                convention=Party(
                    convention.name,
                    reverse("admin:console_convention", args=(convention.pk,)),
                )
                if show_conventions
                else Party(f"Convention {convention.pk}", None),
                time_zone=convention.time_zone,
            )
        )
    return rows


def participant_match(
    site: AdminSite, request: HttpRequest, search: str, player_field: str
) -> Q:
    """Match a part of a visible name, or an exact record, user, or TailTag ID."""
    match = Q(pk__in=())
    text = search.removeprefix("@")
    if text and can_view(site, request, PlayerProfile):
        profile = f"{player_field}__player_profile"
        match |= Q(**{f"{profile}__handle__icontains": text})
        match |= Q(**{f"{profile}__display_name__icontains": text})
    if can_view(site, request, Fursuit):
        match |= Q(fursuit__name__icontains=search)
    if can_view(site, request, Convention):
        match |= Q(convention__name__icontains=search)
    number = parse_admin_object_id(search)
    if number is not None:
        match |= Q(pk=number) | Q(**{player_field: number})
    try:
        match |= Q(fursuit__tailtag_id=uuid.UUID(search))
    except ValueError:
        pass
    return match


def convention_filter(site: AdminSite, request: HttpRequest) -> SelectFilter:
    """Filter by convention, newest start date first."""
    show_names = can_view(site, request, Convention)
    return select_filter(
        request,
        "convention",
        "Convention",
        (
            (str(pk), name if show_names else f"Convention {pk}")
            for pk, name in Convention.objects.order_by(
                "-start_date", "name", "pk"
            ).values_list("pk", "name")
        ),
    )
