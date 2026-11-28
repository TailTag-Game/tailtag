"""The TailTag operator console admin site (#549 G10)."""

from __future__ import annotations

from typing import Any, cast

from django.contrib import admin
from django.http import HttpRequest
from django.template.response import TemplateResponse

from accounts.models import User

from .environment import console_environment
from .overview import build_overview


class TailTagAdminSite(admin.AdminSite):
    """The default admin site, with branding, the environment, and an overview."""

    site_header = "TailTag operator console"
    site_title = "TailTag operator console"
    index_title = "Overview"
    index_template = "operator_console/index.html"

    def each_context(self, request: HttpRequest) -> dict[str, Any]:
        """Add the environment badge to every console page, including login."""
        context = super().each_context(request)
        context["console_environment"] = console_environment()
        return context

    def index(
        self, request: HttpRequest, extra_context: dict[str, Any] | None = None
    ) -> TemplateResponse:
        """Show the overview above the app list."""
        context = {
            **(extra_context or {}),
            "overview": build_overview(cast(User, request.user)),
        }
        return super().index(request, context)
