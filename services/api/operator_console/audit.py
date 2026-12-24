"""The audit log page of the operator console (#576 AC27).

The page keeps the redaction rules of #549. It shows only the closed audit
fields, and the actor as a TailTag user ID. It has no search, no export, and no
record link, because cleanup can delete the record that a row names. It is
read-only for every user.
"""

from __future__ import annotations

import datetime
from dataclasses import dataclass

from django import forms
from django.contrib.admin import AdminSite
from django.core.exceptions import PermissionDenied, ValidationError
from django.http import HttpRequest, HttpResponse
from django.urls import URLPattern, path

from operator_audit.models import (
    OperatorAction,
    OperatorActorClass,
    OperatorAuditEvent,
    OperatorAuditOutcome,
)

from .pages import (
    AUDIT_LOG,
    can_view,
    console_view,
    paginate,
    render_page,
    select_filter,
)


@dataclass(frozen=True)
class DateFilter:
    """One date field. An invalid date filters nothing and shows an error."""

    param: str
    label: str
    text: str
    value: datetime.date | None
    error: str


def _date_filter(request: HttpRequest, param: str, label: str) -> DateFilter:
    text = request.GET.get(param, "").strip()
    try:
        value = forms.DateField(required=False).clean(text)
    except ValidationError:
        return DateFilter(param, label, text, None, "Use MM-DD-YYYY.")
    return DateFilter(param, label, text, value, "")


class AuditPages:
    """The read-only audit log."""

    def __init__(self, site: AdminSite) -> None:
        self.site = site

    def get_urls(self) -> list[URLPattern]:
        return [
            path(
                "console/audit/",
                console_view(self.site, self.list_page),
                name="console_audit",
            )
        ]

    def list_page(self, request: HttpRequest) -> HttpResponse:
        """List audit rows, newest first. The dates are UTC days."""
        if not can_view(self.site, request, OperatorAuditEvent):
            raise PermissionDenied
        action = select_filter(request, "action", "Action", OperatorAction.choices)
        outcome = select_filter(
            request, "outcome", "Outcome", OperatorAuditOutcome.choices
        )
        actor = select_filter(
            request, "actor", "Actor class", OperatorActorClass.choices
        )
        first = _date_filter(request, "from", "From (UTC)")
        last = _date_filter(request, "to", "To (UTC)")
        rows = OperatorAuditEvent.objects.order_by("-occurred_at", "-id")
        if action.value:
            rows = rows.filter(action=action.value)
        if outcome.value:
            rows = rows.filter(outcome=outcome.value)
        if actor.value:
            rows = rows.filter(actor_class=actor.value)
        if first.value:
            rows = rows.filter(occurred_at__date__gte=first.value)
        if last.value:
            rows = rows.filter(occurred_at__date__lte=last.value)
        page, query = paginate(request, rows)
        return render_page(
            self.site,
            request,
            "audit.html",
            area=AUDIT_LOG,
            title="Audit log",
            context={
                "page": page,
                "query": query,
                "filters": (action, outcome, actor),
                "dates": (first, last),
            },
        )
