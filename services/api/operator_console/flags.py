"""The feature flag page of the operator console (#576 AC28).

An operator turns a flag on or off. Only migrations add or delete a flag.
"""

from __future__ import annotations

import datetime
from dataclasses import dataclass
from typing import Final

from django.contrib.admin import AdminSite
from django.core.exceptions import PermissionDenied
from django.http import Http404, HttpRequest, HttpResponse
from django.urls import URLPattern, path, reverse

from feature_flags.models import FeatureFlag
from feature_flags.services import set_feature_flag
from operator_audit.models import OperatorAction, OperatorTargetType

from .pages import (
    FLAGS,
    Confirmation,
    bounded_id,
    can_view,
    console_view,
    has_permission,
    render_confirmation,
    render_page,
    return_url,
    run_console_action,
)

SET_FLAG: Final = "feature_flags.set_feature_flag"
_STATES: Final = {"on": True, "off": False}


@dataclass(frozen=True)
class FlagText:
    """What one flag does, and what happens when it changes."""

    description: str
    on: tuple[str, ...]
    off: tuple[str, ...]


# Add the text here when a migration adds a flag. A test checks every flag.
FLAG_TEXTS: Final[dict[str, FlagText]] = {
    "passkeys_enabled": FlagText(
        description="The app shows passkey options only while this flag is on.",
        on=(
            "The app shows passkey options after its next start or return.",
            "Passkeys work only if this environment has its passkey setup.",
        ),
        off=("The app hides passkey options after its next start or return.",),
    ),
    "terms_required": FlagText(
        description=(
            "While this flag is on, a player must accept the current terms of use to "
            "take part."
        ),
        on=(
            (
                "A player who has not accepted the current terms cannot take part, and "
                "nobody can catch that player's suits."
            ),
            (
                "An old app build cannot accept newer terms. Make sure that testers "
                "have a build that matches the current terms."
            ),
        ),
        off=(
            "Players can take part without accepting the current terms.",
            "The server keeps every acceptance that it recorded.",
        ),
    ),
    "notifications_enabled": FlagText(
        description=(
            "Players get notifications only while this flag is on. The notification "
            "worker sends them."
        ),
        on=(
            "The worker sends alerts for new events. Older events cause no alert.",
            "The app can ask players to allow notifications.",
            (
                "No alert goes out if this environment has no worker. The overview "
                "shows the last run of the worker."
            ),
        ),
        off=(
            "The worker stops all alerts within 1 minute.",
            "Events from the off time cause no alert later.",
        ),
    ),
}
_UNKNOWN: Final = FlagText(
    description="This flag has no description yet.",
    on=("The console does not know what this flag changes.",),
    off=("The console does not know what this flag changes.",),
)


@dataclass(frozen=True)
class FlagRow:
    """One flag. ``change_url`` is None without the permission to change it."""

    key: str
    description: str
    enabled: bool
    updated_at: datetime.datetime
    change_url: str | None


class FlagPages:
    """The flag list and the on or off change."""

    def __init__(self, site: AdminSite) -> None:
        self.site = site

    def get_urls(self) -> list[URLPattern]:
        site = self.site
        return [
            path(
                "console/flags/",
                console_view(site, self.list_page),
                name="console_flags",
            ),
            path(
                "console/flags/<int:flag_id>/<str:state>/",
                console_view(site, self.change, post=True),
                name="console_flag_change",
            ),
        ]

    def list_page(self, request: HttpRequest) -> HttpResponse:
        """List every flag of this environment."""
        if not can_view(self.site, request, FeatureFlag):
            raise PermissionDenied
        can_set = has_permission(request, SET_FLAG)
        return render_page(
            self.site,
            request,
            "flags.html",
            area=FLAGS,
            title="Feature flags",
            context={
                "flags": [
                    FlagRow(
                        key=flag.key,
                        description=FLAG_TEXTS.get(flag.key, _UNKNOWN).description,
                        enabled=flag.enabled,
                        updated_at=flag.updated_at,
                        change_url=reverse(
                            "admin:console_flag_change",
                            args=(flag.pk, "off" if flag.enabled else "on"),
                        )
                        if can_set
                        else None,
                    )
                    for flag in FeatureFlag.objects.order_by("key")
                ],
            },
        )

    def change(self, request: HttpRequest, flag_id: int, state: str) -> HttpResponse:
        """Confirm a flag change, and then apply it."""
        enabled = _STATES.get(state)
        flag_id = bounded_id(flag_id)
        if enabled is None:
            raise Http404
        if request.method != "POST":
            if not has_permission(request, SET_FLAG):
                raise PermissionDenied
            flag = FeatureFlag.objects.filter(pk=flag_id).first()
            if flag is None:
                raise Http404
            text = FLAG_TEXTS.get(flag.key, _UNKNOWN)
            return render_confirmation(
                self.site,
                request,
                area=FLAGS,
                confirmation=Confirmation(
                    title=f"Turn {state} {flag.key}?",
                    consequences=(
                        *(text.on if enabled else text.off),
                        "This changes the flag for everyone in this environment.",
                    ),
                    confirm_label=f"Turn {state}",
                    cancel_label="Go back",
                    cancel_url=return_url(self.site, request, FeatureFlag, flag_id),
                    destructive=False,
                ),
            )

        def explain(cause: Exception | None) -> str:
            if cause is not None:
                return "That flag no longer exists. Nothing changed."
            return f"The flag is already {state}. Nothing changed."

        return run_console_action(
            request,
            permission=SET_FLAG,
            action=OperatorAction.SET_FEATURE_FLAG,
            target_type=OperatorTargetType.FEATURE_FLAG,
            target_id=flag_id,
            operation=lambda: set_feature_flag(flag_id=flag_id, enabled=enabled),
            explain=explain,
            success=f"The flag is now {state}.",
            redirect_to=lambda: return_url(self.site, request, FeatureFlag, flag_id),
        )
