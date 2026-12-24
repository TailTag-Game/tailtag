"""The player pages of the operator console (#576 AC20, AC23)."""

from __future__ import annotations

from django.contrib.admin import AdminSite
from django.core.exceptions import PermissionDenied
from django.db.models import Q
from django.http import HttpRequest, HttpResponse
from django.shortcuts import get_object_or_404
from django.urls import URLPattern, path

from operator_audit.admin_actions import parse_admin_object_id
from operator_audit.models import OperatorTargetType
from profiles.models import PlayerProfile

from .moderation import (
    PLAYER_SWITCH,
    STATES,
    disable_view,
    enable_view,
    record_name,
)
from .pages import (
    PLAYERS,
    ListFilter,
    audit_history,
    bounded_id,
    can_view,
    console_view,
    has_permission,
    paginate,
    read_choice,
    read_search,
    render_page,
)


class PlayerPages:
    """The player list, detail, and enabled switch."""

    def __init__(self, site: AdminSite) -> None:
        self.site = site

    def get_urls(self) -> list[URLPattern]:
        base = "console/players/"
        one = f"{base}<int:user_id>/"
        site = self.site
        return [
            path(base, console_view(site, self.list_page), name="console_players"),
            path(one, console_view(site, self.detail_page), name="console_player"),
            path(
                f"{one}disable/",
                console_view(site, self.disable, post=True),
                name="console_player_disable",
            ),
            path(
                f"{one}enable/",
                console_view(site, self.enable, post=True, get=False),
                name="console_player_enable",
            ),
        ]

    def list_page(self, request: HttpRequest) -> HttpResponse:
        """List players, newest first."""
        self._require_view(request)
        state = read_choice(request, "state", dict(STATES))
        search = read_search(request)
        rows = PlayerProfile.objects.order_by("-user_id")
        if state:
            rows = rows.filter(is_enabled=state == "enabled")
        if search:
            text = search.removeprefix("@")
            match = Q(pk__in=())
            if text:
                match = Q(handle__icontains=text) | Q(display_name__icontains=text)
            user_id = parse_admin_object_id(search)
            if user_id is not None:
                match |= Q(user_id=user_id)
            rows = rows.filter(match)
        page, query = paginate(request, rows)
        return render_page(
            self.site,
            request,
            "players.html",
            area=PLAYERS,
            title="Players",
            context={
                "page": page,
                "query": query,
                "filter": ListFilter(
                    search_label="Find a player",
                    placeholder="Name, handle, or ID",
                    search=search,
                    legend="State",
                    param="state",
                    value=state,
                    choices=STATES,
                ),
            },
        )

    def detail_page(self, request: HttpRequest, user_id: int) -> HttpResponse:
        """Show one player. The page never shows the profile photo (AC23)."""
        self._require_view(request)
        player = get_object_or_404(PlayerProfile, pk=bounded_id(user_id))
        return render_page(
            self.site,
            request,
            "player_detail.html",
            area=PLAYERS,
            title=record_name(player),
            context={
                "player": player,
                "can_switch": has_permission(request, PLAYER_SWITCH.permission),
                "switch": PLAYER_SWITCH,
                "history": audit_history(
                    self.site, request, OperatorTargetType.PLAYER_PROFILE, player.pk
                ),
            },
        )

    def disable(self, request: HttpRequest, user_id: int) -> HttpResponse:
        return disable_view(self.site, request, PLAYER_SWITCH, user_id)

    def enable(self, request: HttpRequest, user_id: int) -> HttpResponse:
        return enable_view(self.site, request, PLAYER_SWITCH, user_id)

    def _require_view(self, request: HttpRequest) -> None:
        if not can_view(self.site, request, PlayerProfile):
            raise PermissionDenied
