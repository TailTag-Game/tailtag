"""The feature flag page of the operator console (#549 G3).

An operator changes only ``enabled``. Each change is a sensitive, audited
attempt. No admin path adds, renames, or deletes a flag.
"""

from __future__ import annotations

from typing import TYPE_CHECKING, cast

from django.contrib import admin
from django.core.exceptions import PermissionDenied
from django.forms import ModelForm
from django.http import Http404, HttpRequest, HttpResponse

from accounts.models import User
from operator_audit.admin_actions import (
    execute_bound_operator_transition,
    parse_admin_object_id,
    run_sensitive_admin_attempt,
)
from operator_audit.models import OperatorAction, OperatorTargetType

from .models import FeatureFlag
from .services import set_feature_flag

SET_PERMISSION = "feature_flags.set_feature_flag"

if TYPE_CHECKING:
    FeatureFlagAdminBase = admin.ModelAdmin[FeatureFlag]
else:
    FeatureFlagAdminBase = admin.ModelAdmin


def _has_permission(request: HttpRequest, permission: str) -> bool:
    user = cast(User, request.user)
    return user.is_staff and user.has_perm(permission)


@admin.register(FeatureFlag)
class FeatureFlagAdmin(FeatureFlagAdminBase):
    """Inspect flags and permit only the audited on or off change."""

    fields = ("id", "key", "enabled", "updated_at")
    readonly_fields = ("id", "key", "updated_at")
    list_display = ("key", "enabled", "updated_at")
    ordering = ("key",)
    actions = None

    def has_add_permission(self, request: HttpRequest) -> bool:
        """Only migrations add flags."""
        return False

    def has_delete_permission(
        self, request: HttpRequest, obj: FeatureFlag | None = None
    ) -> bool:
        """Only migrations delete flags."""
        return False

    def has_change_permission(
        self, request: HttpRequest, obj: FeatureFlag | None = None
    ) -> bool:
        return _has_permission(request, SET_PERMISSION)

    def has_view_permission(
        self, request: HttpRequest, obj: FeatureFlag | None = None
    ) -> bool:
        return self.has_change_permission(request, obj) or super().has_view_permission(
            request, obj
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
            permission=SET_PERMISSION,
            action=OperatorAction.SET_FEATURE_FLAG,
            target_type=OperatorTargetType.FEATURE_FLAG,
            target_id=target_id,
            handler=lambda: super(FeatureFlagAdmin, self).changeform_view(
                request, object_id, form_url, extra_context
            ),
            rejected_exceptions=(PermissionDenied,),
        )

    def save_model(
        self,
        request: HttpRequest,
        obj: FeatureFlag,
        form: ModelForm[FeatureFlag],
        change: bool,
    ) -> None:
        """Persist the only permitted change. A same-value save records ``rejected``."""
        if not change or set(form.changed_data) - {"enabled"}:
            raise PermissionDenied
        if "enabled" not in form.changed_data:
            return
        updated = execute_bound_operator_transition(
            request, lambda: set_feature_flag(flag_id=obj.pk, enabled=obj.enabled)
        )
        obj.enabled = updated.enabled
        obj.updated_at = updated.updated_at
