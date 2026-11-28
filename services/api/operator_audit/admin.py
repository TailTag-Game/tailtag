"""Read-only operator audit viewer (#549 G12).

The viewer shows only the closed audit fields. It never shows a Clerk ID, an
operator identifier, an email, a token, a payload, or a secret.
"""

from __future__ import annotations

from typing import TYPE_CHECKING

from django.contrib import admin
from django.http import HttpRequest

from .models import OperatorAuditEvent

if TYPE_CHECKING:
    OperatorAuditEventAdminBase = admin.ModelAdmin[OperatorAuditEvent]
else:
    OperatorAuditEventAdminBase = admin.ModelAdmin


@admin.register(OperatorAuditEvent)
class OperatorAuditEventAdmin(OperatorAuditEventAdminBase):
    """List and inspect audit rows. No user can add, change, or delete one."""

    fields = (
        "id",
        "occurred_at",
        "action",
        "outcome",
        "actor_class",
        "actor_display",
        "affected_record_type",
        "affected_record_id",
    )
    readonly_fields = fields
    list_display = (
        "occurred_at",
        "action",
        "outcome",
        "actor_class",
        "actor_display",
        "affected_record_type",
        "affected_record_id",
    )
    list_display_links = ("occurred_at",)
    list_filter = ("action", "outcome", "actor_class")
    date_hierarchy = "occurred_at"
    ordering = ("-occurred_at", "-id")
    actions = None
    search_fields = ()
    list_select_related = False

    @admin.display(description="Actor", ordering="actor_id")
    def actor_display(self, event: OperatorAuditEvent) -> str:
        """Show the TailTag user ID only, never the login identifier."""
        return f"TailTag user {event.actor_id}"  # pyright: ignore[reportAttributeAccessIssue, reportUnknownMemberType]

    def has_add_permission(self, request: HttpRequest) -> bool:
        return False

    def has_change_permission(
        self, request: HttpRequest, obj: OperatorAuditEvent | None = None
    ) -> bool:
        return False

    def has_delete_permission(
        self, request: HttpRequest, obj: OperatorAuditEvent | None = None
    ) -> bool:
        return False
