"""The report pages of the operator console (#576 AC18, AC19, AC22)."""

from __future__ import annotations

from typing import cast

from django.contrib.admin import AdminSite
from django.core.exceptions import PermissionDenied
from django.http import HttpRequest, HttpResponse
from django.shortcuts import get_object_or_404
from django.urls import URLPattern, path

from accounts.models import User
from operator_audit.models import OperatorAction, OperatorTargetType
from operator_audit.services import OperatorTransition
from profiles.models import PlayerProfile
from reports.models import (
    Report,
    ReportReason,
    ReportResolution,
    ReportStatus,
    ReportTarget,
)
from reports.services import close_report_as_operator

from .moderation import PLAYER_SWITCH, SUIT_SWITCH, disable_link, record_name
from .pages import (
    REPORTS,
    audit_history,
    bounded_id,
    can_view,
    console_view,
    has_permission,
    paginate,
    read_choice,
    render_page,
    return_url,
    run_console_action,
)
from .suits import suit_photo_url

CLOSE = "reports.close_report"


class _NoResolutionError(Exception):
    """The request names no known resolution."""


class ReportPages:
    """The report list, detail, and close action."""

    def __init__(self, site: AdminSite) -> None:
        self.site = site

    def get_urls(self) -> list[URLPattern]:
        base = "console/reports/"
        one = f"{base}<int:report_id>/"
        site = self.site
        return [
            path(base, console_view(site, self.list_page), name="console_reports"),
            path(one, console_view(site, self.detail_page), name="console_report"),
            path(
                f"{one}close/",
                console_view(site, self.close, post=True, get=False),
                name="console_report_close",
            ),
        ]

    def list_page(self, request: HttpRequest) -> HttpResponse:
        """List reports, open ones first and newest first."""
        self._require_view(request)
        status = read_choice(request, "status", ReportStatus.values)
        target = read_choice(request, "target", ReportTarget.values)
        reason = read_choice(request, "reason", ReportReason.values)
        # "open" sorts after "closed", so the descending order puts it first.
        rows = Report.objects.select_related("reporter__player_profile").order_by(
            "-status", "-created_at", "-pk"
        )
        if status:
            rows = rows.filter(status=status)
        if target:
            rows = rows.filter(target_type=target)
        if reason:
            rows = rows.filter(reason=reason)
        page, query = paginate(request, rows)
        return render_page(
            self.site,
            request,
            "reports.html",
            area=REPORTS,
            title="Reports",
            context={
                "page": page,
                "query": query,
                "filters": (
                    ("status", "Status", status, ReportStatus.choices),
                    ("target", "Reported", target, ReportTarget.choices),
                    ("reason", "Reason", reason, ReportReason.choices),
                ),
            },
        )

    def detail_page(self, request: HttpRequest, report_id: int) -> HttpResponse:
        """Show one report, its snapshots, and the target as it is now."""
        self._require_view(request)
        report = get_object_or_404(
            Report.objects.select_related(
                "reporter__player_profile", "fursuit", "player_profile"
            ),
            pk=bounded_id(report_id),
        )
        target = report.fursuit or report.player_profile
        switch = PLAYER_SWITCH if report.fursuit is None else SUIT_SWITCH
        show_target = target is not None and can_view(self.site, request, switch.model)
        return render_page(
            self.site,
            request,
            "report_detail.html",
            area=REPORTS,
            title=f"Report {report.pk}",
            context={
                "report": report,
                "suit": report.fursuit if show_target else None,
                "player": report.player_profile if show_target else None,
                "photo_url": suit_photo_url(report.fursuit)
                if show_target and report.fursuit is not None
                else None,
                "can_view_players": can_view(self.site, request, PlayerProfile),
                "switch": switch,
                "target_name": record_name(target)
                if show_target and target is not None
                else None,
                "disable_url": disable_link(switch, target.pk, report.pk)
                if target is not None
                and target.is_enabled
                and has_permission(request, switch.permission)
                else None,
                "resolutions": ReportResolution.choices
                if report.status == ReportStatus.OPEN.value
                and has_permission(request, CLOSE)
                else (),
                "history": audit_history(
                    self.site, request, OperatorTargetType.REPORT, report.pk
                ),
            },
        )

    def close(self, request: HttpRequest, report_id: int) -> HttpResponse:
        """Close one report. This needs no extra step (AC34)."""
        report_id = bounded_id(report_id)
        resolution = request.POST.get("resolution", "")

        def operation() -> OperatorTransition[Report]:
            if resolution not in ReportResolution.values:
                raise _NoResolutionError
            return close_report_as_operator(
                report_id=report_id,
                resolution=ReportResolution(resolution),
                operator=cast(User, request.user),
            )

        def explain(cause: Exception | None) -> str:
            if isinstance(cause, _NoResolutionError):
                return "Choose how to close the report. Nothing changed."
            if cause is not None:
                return "That report no longer exists. Nothing changed."
            return "The report is already closed. Nothing changed."

        return run_console_action(
            request,
            permission=CLOSE,
            action=OperatorAction.CLOSE_REPORT,
            target_type=OperatorTargetType.REPORT,
            target_id=report_id,
            operation=operation,
            refusals=(_NoResolutionError,),
            explain=explain,
            success="The report is closed.",
            redirect_to=lambda: return_url(self.site, request, Report, report_id),
        )

    def _require_view(self, request: HttpRequest) -> None:
        if not can_view(self.site, request, Report):
            raise PermissionDenied
