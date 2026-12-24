"""The TailTag operator console admin site (#549 G10, #576)."""

from __future__ import annotations

from typing import Any, cast

from django.contrib import admin
from django.http import HttpRequest
from django.template.response import TemplateResponse
from django.urls import URLPattern, URLResolver, path

from accounts.models import User

from .environment import console_environment
from .overview import build_overview
from .pages import OVERVIEW, console_view, has_permission, render_page


class TailTagAdminSite(admin.AdminSite):
    """The default admin site, with the console pages and the environment badge.

    The console pages come before the Django admin pages, which stay as a
    fallback (ADR 0016).
    """

    site_header = "TailTag Operator Console"
    site_title = "TailTag Operator Console"

    def get_urls(self) -> list[URLPattern | URLResolver]:
        """Add the console pages before the Django admin URLs."""
        # The convention pages import ``conventions.admin``, which registers
        # with this site. Importing them here breaks that cycle.
        from .audit import AuditPages
        from .catches import CatchPages
        from .conventions import ConventionPages
        from .flags import FlagPages
        from .players import PlayerPages
        from .reports import ReportPages
        from .suits import SuitPages

        return [
            path("", console_view(self, self.index), name="index"),
            path("records/", console_view(self, self.records), name="records"),
            *ConventionPages(self).get_urls(),
            *PlayerPages(self).get_urls(),
            *ReportPages(self).get_urls(),
            *SuitPages(self).get_urls(),
            *CatchPages(self).get_urls(),
            *AuditPages(self).get_urls(),
            *FlagPages(self).get_urls(),
            *super().get_urls(),
        ]

    def each_context(self, request: HttpRequest) -> dict[str, Any]:
        """Add the environment badge to every Django admin page and the login."""
        context = super().each_context(request)
        context["console_environment"] = console_environment()
        return context

    def index(
        self, request: HttpRequest, extra_context: dict[str, Any] | None = None
    ) -> TemplateResponse:
        """Show the overview (#576 AC8)."""
        return render_page(
            self,
            request,
            "overview.html",
            area=OVERVIEW,
            title=OVERVIEW,
            context={
                **(extra_context or {}),
                "overview": build_overview(cast(User, request.user)),
                "can_edit_conventions": has_permission(
                    request, "conventions.change_convention"
                ),
            },
        )

    def records(self, request: HttpRequest) -> TemplateResponse:
        """Show the Django admin app list, which opens every record type."""
        return super().index(request, {"title": "All records"})
