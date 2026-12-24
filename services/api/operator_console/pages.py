"""Shared parts of the operator console pages (#576, ADR 0016).

A console page is a custom page on ``TailTagAdminSite``. It uses the same
permission checks as the matching Django admin page, and it sends each
sensitive action through ``run_sensitive_admin_attempt``.
"""

from __future__ import annotations

import functools
import re
from collections.abc import Callable, Iterable
from dataclasses import dataclass
from typing import Any, Final, cast

from django.contrib import messages
from django.contrib.admin import AdminSite
from django.core.exceptions import ObjectDoesNotExist, PermissionDenied
from django.core.paginator import Page, Paginator
from django.db.models import Model, QuerySet
from django.http import (
    Http404,
    HttpRequest,
    HttpResponse,
    HttpResponseNotAllowed,
    HttpResponseRedirect,
)
from django.template.response import TemplateResponse
from django.urls import reverse
from django.utils import timezone

from accounts.models import User
from catches.models import Catch, CatchRequest
from conventions.catch_credential_protocol import CATCH_CREDENTIAL_TOKEN_PATTERN
from conventions.models import Convention
from feature_flags.models import FeatureFlag
from fursuits.models import Fursuit
from fursuits.tag_protocol import TAG_TOKEN_PATTERN
from operator_audit.admin_actions import (
    execute_bound_operator_transition,
    parse_admin_object_id,
    run_sensitive_admin_attempt,
)
from operator_audit.models import (
    OperatorAction,
    OperatorAuditEvent,
    OperatorTargetType,
)
from operator_audit.services import OperatorTransition
from profiles.models import PlayerProfile
from reports.models import Report

from .environment import console_environment

PAGE_SIZE: Final = 50
HISTORY_SIZE: Final = 10
OVERVIEW: Final = "Overview"
REPORTS: Final = "Reports"
CONVENTIONS: Final = "Conventions"
PLAYERS: Final = "Players"
SUITS: Final = "Suits"

_SECRET_PATTERN: Final = re.compile(
    f"{TAG_TOKEN_PATTERN}|{CATCH_CREDENTIAL_TOKEN_PATTERN}", re.ASCII
)
# Label, icon, URL name, and the model whose view permission opens the area.
# An area without console pages links to its Django admin page for now.
_AREAS: Final[tuple[tuple[str, str, str, type[Model]], ...]] = (
    (REPORTS, "flag", "admin:console_reports", Report),
    (CONVENTIONS, "calendar", "admin:console_conventions", Convention),
    (PLAYERS, "player", "admin:console_players", PlayerProfile),
    (SUITS, "suit", "admin:console_suits", Fursuit),
    ("Catches", "check", "admin:catches_catch_changelist", Catch),
    ("Catch requests", "inbox", "admin:catches_catchrequest_changelist", CatchRequest),
    (
        "Audit log",
        "log",
        "admin:operator_audit_operatorauditevent_changelist",
        OperatorAuditEvent,
    ),
    (
        "Feature flags",
        "toggle",
        "admin:feature_flags_featureflag_changelist",
        FeatureFlag,
    ),
)
# The list page and the detail page of each record type with console pages.
_RECORD_PAGES: Final[dict[type[Model], tuple[str, str]]] = {
    Report: ("admin:console_reports", "admin:console_report"),
    Convention: ("admin:console_conventions", "admin:console_convention"),
    PlayerProfile: ("admin:console_players", "admin:console_player"),
    Fursuit: ("admin:console_suits", "admin:console_suit"),
}


@dataclass(frozen=True)
class NavItem:
    """One navigation link."""

    label: str
    icon: str
    url: str
    current: bool


@dataclass(frozen=True)
class Confirmation:
    """The confirmation step of one action."""

    title: str
    consequences: tuple[str, ...]
    confirm_label: str
    cancel_label: str
    cancel_url: str
    fields: tuple[tuple[str, str], ...] = ()


@dataclass(frozen=True)
class ListFilter:
    """The search field and the one choice filter of a list page."""

    search_label: str
    placeholder: str
    search: str
    legend: str
    param: str
    value: str
    choices: tuple[tuple[str, str], ...]


def has_permission(request: HttpRequest, permission: str) -> bool:
    """Return whether the signed-in staff user holds one explicit permission."""
    user = cast(User, request.user)
    return user.is_staff and user.has_perm(permission)


def can_view(site: AdminSite, request: HttpRequest, model: type[Model]) -> bool:
    """Apply the view check of the matching Django admin page."""
    return site.get_model_admin(model).has_view_permission(request)


def bounded_id(object_id: int) -> int:
    """Refuse an ID that no database row and no audit row can hold."""
    parsed = parse_admin_object_id(str(object_id))
    if parsed is None:
        raise Http404
    return parsed


def read_search(request: HttpRequest) -> str:
    """Return the search text. PostgreSQL refuses a null character."""
    return request.GET.get("q", "").replace("\x00", "").strip()


def read_choice(request: HttpRequest, param: str, allowed: Iterable[str]) -> str:
    """Return a known filter value, or an empty string."""
    value = request.GET.get(param, "")
    return value if value in allowed else ""


def return_url(
    site: AdminSite, request: HttpRequest, model: type[Model], record_id: int
) -> str:
    """Return a page that exists and that the user can open.

    The result of an action then always shows, also when the record is gone.
    """
    if not can_view(site, request, model):
        return reverse("admin:index")
    list_name, detail_name = _RECORD_PAGES[model]
    if model._default_manager.filter(pk=record_id).exists():
        return reverse(detail_name, args=(record_id,))
    return reverse(list_name)


def _navigation(site: AdminSite, request: HttpRequest, area: str) -> list[NavItem]:
    return [
        NavItem(OVERVIEW, "home", reverse("admin:index"), area == OVERVIEW),
        *(
            NavItem(label, icon, reverse(url_name), area == label)
            for label, icon, url_name, model in _AREAS
            if can_view(site, request, model)
        ),
    ]


def render_page(
    site: AdminSite,
    request: HttpRequest,
    template: str,
    *,
    area: str,
    title: str,
    context: dict[str, Any],
    status: int = 200,
) -> TemplateResponse:
    """Render one console page inside the shared shell."""
    request.__dict__["current_app"] = site.name
    return TemplateResponse(
        request,
        f"operator_console/{template}",
        {
            "site_header": site.site_header,
            "title": title,
            "console_environment": console_environment(),
            "navigation": _navigation(site, request, area),
            "as_of": timezone.now(),
            **context,
        },
        status=status,
    )


def render_confirmation(
    site: AdminSite, request: HttpRequest, *, area: str, confirmation: Confirmation
) -> TemplateResponse:
    """Render the confirmation step. A script can show it as a dialog."""
    return render_page(
        site,
        request,
        "confirm.html",
        area=area,
        title=confirmation.title,
        context={"confirmation": confirmation},
    )


def redirect_without_secrets(request: HttpRequest) -> HttpResponse | None:
    """Drop query values shaped like a tag token or a catch credential.

    The redirect also replaces the address in the browser history.
    """
    kept = request.GET.copy()
    for key, values in request.GET.lists():
        if any(_SECRET_PATTERN.search(text) for text in (key, *values)):
            del kept[key]
    if len(kept) == len(request.GET):
        return None
    query = kept.urlencode()
    return HttpResponseRedirect(f"{request.path}?{query}" if query else request.path)


def console_view(
    site: AdminSite,
    view: Callable[..., HttpResponse],
    *,
    post: bool = False,
    get: bool = True,
) -> Callable[..., HttpResponse]:
    """Wrap one console view with the secret guard, staff check, and methods.

    The guard runs before the staff check. Otherwise the redirect to the login
    page copies the secret into its own address.
    """
    methods = (("GET", "HEAD") if get else ()) + (("POST",) if post else ())

    @functools.wraps(view)
    def limited(request: HttpRequest, *args: Any, **kwargs: Any) -> HttpResponse:
        if request.method not in methods:
            return HttpResponseNotAllowed(methods)
        return view(request, *args, **kwargs)

    staff_view = site.admin_view(limited)

    @functools.wraps(view)
    def guarded(request: HttpRequest, *args: Any, **kwargs: Any) -> HttpResponse:
        return redirect_without_secrets(request) or staff_view(request, *args, **kwargs)

    return guarded


def paginate(request: HttpRequest, rows: QuerySet[Any]) -> tuple[Page[Any], str]:
    """Return the requested page and the other query values for its links."""
    query = request.GET.copy()
    query.pop("page", None)
    page = Paginator(rows, PAGE_SIZE).get_page(request.GET.get("page"))
    return page, query.urlencode()


def audit_history(
    site: AdminSite,
    request: HttpRequest,
    target_type: OperatorTargetType,
    target_id: int,
) -> list[OperatorAuditEvent] | None:
    """Return the newest audit rows of one record, or None without permission."""
    if not can_view(site, request, OperatorAuditEvent):
        return None
    return list(
        OperatorAuditEvent.objects.filter(
            affected_record_type=target_type, affected_record_id=target_id
        ).order_by("-occurred_at", "-id")[:HISTORY_SIZE]
    )


def run_console_action[T](
    request: HttpRequest,
    *,
    permission: str,
    action: OperatorAction,
    target_type: OperatorTargetType,
    target_id: int,
    operation: Callable[[], OperatorTransition[T]],
    refusals: tuple[type[Exception], ...] = (),
    explain: Callable[[Exception | None], str],
    success: str,
    redirect_to: Callable[[], str],
) -> HttpResponse:
    """Run one sensitive action and return to the page with its result.

    The coordinator raises ``PermissionDenied`` for a missing permission and
    for a refused action. Only a refused action returns to the page, so the
    permission is read before the attempt. ``explain`` gets the domain error,
    or None when the action changed nothing. ``redirect_to`` runs after the
    attempt, so it sees the final state.
    """
    allowed = has_permission(request, permission)
    cause: Exception | None = None

    def handler() -> HttpResponse:
        nonlocal cause
        try:
            execute_bound_operator_transition(request, operation)
        except (ObjectDoesNotExist, *refusals) as error:
            cause = error
            raise
        return HttpResponseRedirect(redirect_to())

    try:
        response = run_sensitive_admin_attempt(
            request,
            permission=permission,
            action=action,
            target_type=target_type,
            target_id=target_id,
            handler=handler,
            rejected_exceptions=refusals,
        )
    except PermissionDenied:
        if not allowed:
            raise
        messages.error(request, explain(cause))
        return HttpResponseRedirect(redirect_to())
    messages.success(request, success)
    return response
