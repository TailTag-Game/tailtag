"""The operator report queue (#567 AC22 to AC24).

Operators read reports, follow the link to the target, and close a report with
a fixed resolution. No admin path adds, edits, or deletes a report. To act on
a target, the operator uses the audited profile or suit enable switch.
"""

from __future__ import annotations

from typing import TYPE_CHECKING, cast

from django import forms
from django.contrib import admin
from django.core.exceptions import PermissionDenied
from django.http import Http404, HttpRequest, HttpResponse
from django.urls import reverse
from django.utils.html import format_html

from accounts.models import User
from operator_audit.admin_actions import (
    execute_bound_operator_transition,
    parse_admin_object_id,
    run_sensitive_admin_attempt,
)
from operator_audit.models import OperatorAction, OperatorTargetType

from .models import Report, ReportResolution
from .services import close_report_as_operator

CLOSE_PERMISSION = "reports.close_report"
VIEW_PERMISSION = "reports.view_report"

if TYPE_CHECKING:
    ReportAdminBase = admin.ModelAdmin[Report]
    ReportAdminFormBase = forms.ModelForm[Report]
else:
    ReportAdminBase = admin.ModelAdmin
    ReportAdminFormBase = forms.ModelForm


def _has_permission(request: HttpRequest, permission: str) -> bool:
    user = cast(User, request.user)
    return user.is_staff and user.has_perm(permission)


class ReportAdminForm(ReportAdminFormBase):
    """Expose only the close control. No report field is editable."""

    close_with = forms.ChoiceField(
        required=False,
        label="Close this report as",
        choices=[("", "Keep open"), *ReportResolution.choices],
    )

    class Meta:
        model = Report
        fields: tuple[()] = ()


_REPORT_FIELDS = (
    "id",
    "created_at",
    "target_type",
    "snapshot",
    "bio_snapshot",
    "target_link",
    "reason",
    "note",
    "status",
    "reporter_id_display",
    "reporter_handle",
    "resolution",
    "closed_at",
    "closed_by",
)


@admin.register(Report)
class ReportAdmin(ReportAdminBase):
    """List reports, open first and newest first, and close one."""

    form = ReportAdminForm
    fields = (*_REPORT_FIELDS, "close_with")
    readonly_fields = _REPORT_FIELDS
    list_display = (
        "created_at",
        "target_type",
        "snapshot",
        "target_link",
        "reason",
        "note",
        "status",
        "reporter_id_display",
        "reporter_handle",
    )
    list_select_related = ("reporter__player_profile", "fursuit", "player_profile")
    list_filter = ("status", "target_type", "reason")
    ordering = ("-status", "-created_at", "-id")
    actions = None

    @admin.display(description="Target")
    def target_link(self, obj: Report) -> str:
        if obj.fursuit_id is not None:
            url = reverse("admin:fursuits_fursuit_change", args=[obj.fursuit_id])
            return format_html('<a href="{}">Suit {}</a>', url, obj.fursuit_id)
        if obj.player_profile_id is not None:
            url = reverse(
                "admin:profiles_playerprofile_change", args=[obj.player_profile_id]
            )
            return format_html('<a href="{}">Player {}</a>', url, obj.player_profile_id)
        return "-"

    @admin.display(description="Reporter user ID")
    def reporter_id_display(self, obj: Report) -> int:
        return obj.reporter_id

    @admin.display(description="Reporter handle")
    def reporter_handle(self, obj: Report) -> str:
        profile = getattr(obj.reporter, "player_profile", None)
        handle = None if profile is None else profile.handle
        return handle or "-"

    def has_add_permission(self, request: HttpRequest) -> bool:
        """Reports come only from players."""
        return False

    def has_delete_permission(
        self, request: HttpRequest, obj: Report | None = None
    ) -> bool:
        """Only cleanup and account deletion delete reports."""
        return False

    def has_change_permission(
        self, request: HttpRequest, obj: Report | None = None
    ) -> bool:
        return _has_permission(request, CLOSE_PERMISSION)

    def has_view_permission(
        self, request: HttpRequest, obj: Report | None = None
    ) -> bool:
        return self.has_change_permission(request, obj) or _has_permission(
            request, VIEW_PERMISSION
        )

    def changeform_view(
        self,
        request: HttpRequest,
        object_id: str | None = None,
        form_url: str = "",
        extra_context: dict[str, object] | None = None,
    ) -> HttpResponse:
        if request.method != "POST" or object_id is None:
            return super().changeform_view(request, object_id, form_url, extra_context)
        target_id = parse_admin_object_id(object_id)
        if target_id is None:
            raise Http404
        return run_sensitive_admin_attempt(
            request,
            permission=CLOSE_PERMISSION,
            action=OperatorAction.CLOSE_REPORT,
            target_type=OperatorTargetType.REPORT,
            target_id=target_id,
            handler=lambda: super(ReportAdmin, self).changeform_view(
                request, object_id, form_url, extra_context
            ),
            rejected_exceptions=(PermissionDenied,),
        )

    def save_model(
        self,
        request: HttpRequest,
        obj: Report,
        form: ReportAdminForm,
        change: bool,
    ) -> None:
        """Delegate the sole permitted change to its lock-aware service."""
        if not change or set(form.changed_data) - {"close_with"}:
            raise PermissionDenied
        resolution = form.cleaned_data["close_with"]
        if not resolution:
            # Saving without a resolution changes nothing, so the attempt is
            # rejected like a repeat close.
            return
        transition = close_report_as_operator(
            report_id=obj.pk,
            resolution=ReportResolution(resolution),
            operator=cast(User, request.user),
        )
        updated = (
            execute_bound_operator_transition(request, lambda: transition)
            if hasattr(request, "_operator_audit_attempt")
            else transition.value
        )
        obj.status = updated.status
        obj.resolution = updated.resolution
        obj.closed_at = updated.closed_at
        obj.closed_by = updated.closed_by
