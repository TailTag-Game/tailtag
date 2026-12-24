"""Template helpers for the operator console pages (#576)."""

from __future__ import annotations

import datetime
import zoneinfo
from typing import Final

from django import template
from django.templatetags.static import static
from django.utils.html import format_html
from django.utils.safestring import SafeString

from catches.models import CatchRequestState
from conventions.models import ConventionStatus
from operator_audit.models import OperatorAuditOutcome

register = template.Library()

_FORMAT: Final = "%m-%d-%Y %H:%M"
# Every chip has an icon and a text label, so color is never the only signal.
_CHIPS: Final[dict[str, tuple[str, str]]] = {
    ConventionStatus.DRAFT: ("neutral", "draft"),
    ConventionStatus.ACTIVE: ("success", "check"),
    ConventionStatus.PAUSED: ("warning", "pause"),
    ConventionStatus.COMPLETED: ("neutral", "done"),
    ConventionStatus.CANCELLED: ("error", "cross"),
    CatchRequestState.PENDING: ("warning", "inbox"),
    CatchRequestState.APPROVED: ("success", "check"),
    CatchRequestState.DECLINED: ("error", "cross"),
    CatchRequestState.WITHDRAWN: ("neutral", "previous"),
    CatchRequestState.INVALIDATED: ("neutral", "cross"),
    OperatorAuditOutcome.SUCCEEDED: ("success", "check"),
    OperatorAuditOutcome.REJECTED: ("warning", "cross"),
    OperatorAuditOutcome.DENIED: ("error", "cross"),
    OperatorAuditOutcome.FAILED: ("error", "warning"),
}


@register.filter
def utc(value: datetime.datetime) -> str:
    """Show a timestamp as ``MM-DD-YYYY HH:MM UTC``."""
    return f"{value.astimezone(datetime.UTC).strftime(_FORMAT)} UTC"


@register.filter
def local(value: datetime.datetime, time_zone: str) -> str:
    """Show a timestamp in the convention's time zone."""
    return f"{value.astimezone(zoneinfo.ZoneInfo(time_zone)).strftime(_FORMAT)} local"


@register.simple_tag
def icon(name: str) -> SafeString:
    """Draw one decorative icon from the first-party sprite."""
    return format_html(
        '<svg class="icon" aria-hidden="true"><use href="{}#{}"></use></svg>',
        static("operator_console/icons.svg"),
        name,
    )


@register.simple_tag
def chip(value: str, label: str) -> SafeString:
    """Show a known status as an icon and a label."""
    tone, icon_name = _CHIPS.get(value, ("neutral", "draft"))
    return toned_chip(tone, icon_name, label)


@register.simple_tag
def toned_chip(tone: str, icon_name: str, label: str) -> SafeString:
    """Show a chip with an explicit tone and icon."""
    return format_html(
        '<span class="chip chip--{}">{}{}</span>', tone, icon(icon_name), label
    )
