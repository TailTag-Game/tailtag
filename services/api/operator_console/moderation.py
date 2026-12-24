"""Turn a player profile or a suit off and on (#576 AC19 to AC21).

The player page, the suit page, and the report page share these views. Both
changes are sensitive actions, so each runs through the audit coordinator.
"""

from __future__ import annotations

from collections.abc import Callable
from dataclasses import dataclass
from typing import Any, Final
from urllib.parse import urlencode

from django.contrib.admin import AdminSite
from django.core.exceptions import PermissionDenied
from django.http import Http404, HttpRequest, HttpResponse
from django.urls import reverse

from fursuits.models import Fursuit
from fursuits.services import set_fursuit_enabled
from operator_audit.admin_actions import parse_admin_object_id
from operator_audit.models import OperatorAction, OperatorTargetType
from operator_audit.services import OperatorTransition
from profiles.models import PlayerProfile
from profiles.services import set_profile_enabled
from reports.models import Report

from .pages import (
    PLAYERS,
    SUITS,
    Confirmation,
    bounded_id,
    can_view,
    has_permission,
    render_confirmation,
    return_url,
    run_console_action,
)

STATES: Final = (("enabled", "Enabled"), ("disabled", "Disabled"))


@dataclass(frozen=True)
class EnabledSwitch:
    """How one record type turns off and on."""

    model: type[PlayerProfile | Fursuit]
    area: str
    noun: str
    permission: str
    action: OperatorAction
    target_type: OperatorTargetType
    report_field: str
    disable_url: str
    summary: str
    enable_summary: str
    consequences: tuple[str, ...]
    change: Callable[[int, bool], OperatorTransition[Any]]


PLAYER_SWITCH: Final = EnabledSwitch(
    model=PlayerProfile,
    area=PLAYERS,
    noun="player",
    permission="profiles.set_profile_enabled",
    action=OperatorAction.SET_PROFILE_ENABLED,
    target_type=OperatorTargetType.PLAYER_PROFILE,
    report_field="player_profile_id",
    disable_url="admin:console_player_disable",
    summary="Stops the player from taking part until you enable them again.",
    enable_summary="Lets the player take part again.",
    consequences=(
        (
            "Live catch sessions of the player's suits end now, and their old catch "
            "codes are revoked."
        ),
        (
            "The player cannot join conventions, catch suits, or change their "
            "profile and suits until you enable them again."
        ),
        "Other players see the player and the player's suits as unavailable.",
        "Pending catch requests stay pending, but nobody can approve them until then.",
    ),
    change=lambda record_id, enabled: set_profile_enabled(
        profile_id=record_id, is_enabled=enabled
    ),
)
SUIT_SWITCH: Final = EnabledSwitch(
    model=Fursuit,
    area=SUITS,
    noun="suit",
    permission="fursuits.set_fursuit_enabled",
    action=OperatorAction.SET_FURSUIT_ENABLED,
    target_type=OperatorTargetType.FURSUIT,
    report_field="fursuit_id",
    disable_url="admin:console_suit_disable",
    summary="Makes the suit unavailable to other players until you enable it again.",
    enable_summary=(
        "Lets other players catch the suit again, if its owner is enabled too."
    ),
    consequences=(
        (
            "Live catch sessions of this suit end now, and its old catch codes are "
            "revoked."
        ),
        "Players cannot catch the suit until you enable it again.",
        "Other players see it as an unavailable suit.",
        "Pending catch requests stay pending, but nobody can approve them until then.",
    ),
    change=lambda record_id, enabled: set_fursuit_enabled(
        fursuit_id=record_id, is_enabled=enabled
    ),
)


def record_name(record: PlayerProfile | Fursuit) -> str:
    """Name a record for a user who can view it."""
    if isinstance(record, Fursuit):
        return record.name
    return record.display_name or f"TailTag user {record.pk}"


def disable_link(switch: EnabledSwitch, record_id: int, report_id: int) -> str:
    """Return the disable step that leads back to one report."""
    url = reverse(switch.disable_url, args=(record_id,))
    return f"{url}?{urlencode({'report': report_id})}"


def _origin(
    site: AdminSite, request: HttpRequest, switch: EnabledSwitch, record_id: int
) -> tuple[str, tuple[tuple[str, str], ...]]:
    """Return the page to go back to, and the form fields that remember it.

    An operator can start from a report. The report must name this record.
    """
    values = request.POST if request.method == "POST" else request.GET
    report_id = parse_admin_object_id(values.get("report"))
    if (
        report_id is not None
        and can_view(site, request, Report)
        and Report.objects.filter(
            pk=report_id, **{switch.report_field: record_id}
        ).exists()
    ):
        return (
            reverse("admin:console_report", args=(report_id,)),
            (("report", str(report_id)),),
        )
    return return_url(site, request, switch.model, record_id), ()


def disable_view(
    site: AdminSite, request: HttpRequest, switch: EnabledSwitch, record_id: int
) -> HttpResponse:
    """Confirm the change, and then turn the record off."""
    record_id = bounded_id(record_id)
    if request.method == "POST":
        return _change(site, request, switch, record_id, enabled=False)
    if not has_permission(request, switch.permission):
        raise PermissionDenied
    record = switch.model.objects.filter(pk=record_id).first()
    if record is None:
        raise Http404
    back, fields = _origin(site, request, switch, record_id)
    return render_confirmation(
        site,
        request,
        area=switch.area,
        confirmation=Confirmation(
            title=f"Disable {record_name(record)}?",
            consequences=switch.consequences,
            confirm_label=f"Disable {switch.noun}",
            cancel_label="Keep enabled",
            cancel_url=back,
            fields=fields,
        ),
    )


def enable_view(
    site: AdminSite, request: HttpRequest, switch: EnabledSwitch, record_id: int
) -> HttpResponse:
    """Turn the record on. This needs no extra step (#576 AC34)."""
    return _change(site, request, switch, bounded_id(record_id), enabled=True)


def _change(
    site: AdminSite,
    request: HttpRequest,
    switch: EnabledSwitch,
    record_id: int,
    *,
    enabled: bool,
) -> HttpResponse:
    word = "enabled" if enabled else "disabled"

    def explain(cause: Exception | None) -> str:
        if cause is not None:
            return f"That {switch.noun} no longer exists. Nothing changed."
        return f"The {switch.noun} is already {word}. Nothing changed."

    return run_console_action(
        request,
        permission=switch.permission,
        action=switch.action,
        target_type=switch.target_type,
        target_id=record_id,
        operation=lambda: switch.change(record_id, enabled),
        explain=explain,
        success=f"The {switch.noun} is now {word}.",
        redirect_to=lambda: _origin(site, request, switch, record_id)[0],
    )
