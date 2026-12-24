"""The catch and catch request pages of the operator console (#576 AC24 to AC26).

An operator can remove one catch and invalidate one request. No page adds,
approves, declines, restores, or edits a record.
"""

from __future__ import annotations

from typing import Any, Final

from django.contrib.admin import AdminSite
from django.core.exceptions import PermissionDenied
from django.db.models import Model, QuerySet
from django.http import Http404, HttpRequest, HttpResponse
from django.shortcuts import get_object_or_404
from django.urls import URLPattern, path, reverse

from catches.models import Catch, CatchBlock, CatchRequest, CatchRequestState
from catches.request_invalidation import (
    INVALIDATABLE_STATES,
    invalidate_request_as_operator,
)
from catches.services import remove_catch_as_operator
from conventions.review_deadline import database_now, review_window_open
from operator_audit.models import OperatorAction, OperatorTargetType

from .pages import (
    CATCHES,
    REQUESTS,
    Confirmation,
    SelectFilter,
    audit_history,
    bounded_id,
    can_view,
    console_view,
    has_permission,
    paginate,
    read_search,
    render_confirmation,
    render_page,
    return_url,
    run_console_action,
    select_filter,
)
from .participants import convention_filter, participant_match, participant_rows

REMOVE_CATCH: Final = "catches.delete_catch"
INVALIDATE_REQUEST: Final = "catches.invalidate_catch_request"


class CatchPages:
    """The catch list, the request list, the block list, and their actions."""

    def __init__(self, site: AdminSite) -> None:
        self.site = site

    def get_urls(self) -> list[URLPattern]:
        site = self.site
        catches = "console/catches/"
        requests = "console/requests/"
        return [
            path(
                catches, console_view(site, self.catches_page), name="console_catches"
            ),
            path(
                f"{catches}<int:catch_id>/",
                console_view(site, self.catch_page),
                name="console_catch",
            ),
            path(
                f"{catches}<int:catch_id>/remove/",
                console_view(site, self.remove_catch, post=True),
                name="console_catch_remove",
            ),
            path(
                requests,
                console_view(site, self.requests_page),
                name="console_requests",
            ),
            path(
                f"{requests}blocks/",
                console_view(site, self.blocks_page),
                name="console_blocks",
            ),
            path(
                f"{requests}<int:request_id>/",
                console_view(site, self.request_page),
                name="console_request",
            ),
            path(
                f"{requests}<int:request_id>/invalidate/",
                console_view(site, self.invalidate_request, post=True),
                name="console_request_invalidate",
            ),
        ]

    # Catches

    def catches_page(self, request: HttpRequest) -> HttpResponse:
        """List catches, newest first."""
        return self._list(
            request,
            Catch.objects.order_by("-caught_at", "-pk"),
            template="catches.html",
            area=CATCHES,
            title="Catches",
            search_label="Find a catch",
            player_field="catcher_user",
        )

    def catch_page(self, request: HttpRequest, catch_id: int) -> HttpResponse:
        """Show one catch and where it came from."""
        self._require_view(request, Catch)
        catch = get_object_or_404(Catch, pk=bounded_id(catch_id))
        return render_page(
            self.site,
            request,
            "catch_detail.html",
            area=CATCHES,
            title=f"Catch {catch.pk}",
            context={
                "catch": catch,
                "row": participant_rows(self.site, request, [catch])[0],
                "remove_url": reverse("admin:console_catch_remove", args=(catch.pk,))
                if has_permission(request, REMOVE_CATCH)
                else None,
                "history": audit_history(
                    self.site, request, OperatorTargetType.CATCH, catch.pk
                ),
            },
        )

    def remove_catch(self, request: HttpRequest, catch_id: int) -> HttpResponse:
        """Confirm the removal of one catch, and then remove it."""
        catch_id = bounded_id(catch_id)
        if request.method != "POST":
            if not has_permission(request, REMOVE_CATCH):
                raise PermissionDenied
            if not Catch.objects.filter(pk=catch_id).exists():
                raise Http404
            return render_confirmation(
                self.site,
                request,
                area=CATCHES,
                confirmation=Confirmation(
                    title=f"Remove catch {catch_id}?",
                    consequences=(
                        "The catch leaves the player's list. You cannot undo that.",
                        (
                            "The player can catch this suit at this convention again, "
                            "if the normal rules allow it."
                        ),
                        "The player gets no message.",
                    ),
                    confirm_label="Remove catch",
                    cancel_label="Keep catch",
                    cancel_url=return_url(self.site, request, Catch, catch_id),
                ),
            )
        return run_console_action(
            request,
            permission=REMOVE_CATCH,
            action=OperatorAction.REMOVE_CATCH,
            target_type=OperatorTargetType.CATCH,
            target_id=catch_id,
            operation=lambda: remove_catch_as_operator(catch_id=catch_id),
            explain=lambda _: "That catch is already gone. Nothing changed.",
            success=f"Catch {catch_id} is removed.",
            redirect_to=lambda: return_url(self.site, request, Catch, catch_id),
        )

    # Catch requests and blocks

    def requests_page(self, request: HttpRequest) -> HttpResponse:
        """List requests with their stored state, newest first."""
        state = select_filter(request, "state", "State", CatchRequestState.choices)
        rows = CatchRequest.objects.order_by("-requested_at", "-pk")
        if state.value:
            rows = rows.filter(state=state.value)
        return self._list(
            request,
            rows,
            template="requests.html",
            area=REQUESTS,
            title="Catch requests",
            search_label="Find a request",
            player_field="player",
            filters=(state,),
            context={"can_view_blocks": can_view(self.site, request, CatchBlock)},
        )

    def blocks_page(self, request: HttpRequest) -> HttpResponse:
        """List owner blocks. Only the owner can remove one (AC26)."""
        return self._list(
            request,
            CatchBlock.objects.order_by("-created_at", "-pk"),
            template="blocks.html",
            area=REQUESTS,
            title="Owner blocks",
            search_label="Find a block",
            player_field="player",
            context={"can_view_requests": can_view(self.site, request, CatchRequest)},
        )

    def request_page(self, request: HttpRequest, request_id: int) -> HttpResponse:
        """Show one request with every decision time."""
        self._require_view(request, CatchRequest)
        catch_request = get_object_or_404(
            CatchRequest.objects.select_related("convention"),
            pk=bounded_id(request_id),
        )
        window_open = review_window_open(catch_request.convention, database_now())
        can_invalidate = (
            window_open
            and catch_request.state in INVALIDATABLE_STATES
            and has_permission(request, INVALIDATE_REQUEST)
        )
        return render_page(
            self.site,
            request,
            "request_detail.html",
            area=REQUESTS,
            title=f"Catch request {catch_request.pk}",
            context={
                "catch_request": catch_request,
                "row": participant_rows(self.site, request, [catch_request])[0],
                "window_open": window_open,
                "times": [
                    (label, value)
                    for label, value in (
                        ("Requested", catch_request.requested_at),
                        ("Approved", catch_request.approved_at),
                        ("Declined", catch_request.declined_at),
                        ("Withdrawn", catch_request.withdrawn_at),
                        ("Invalidated", catch_request.invalidated_at),
                    )
                    if value is not None
                ],
                "invalidate_url": reverse(
                    "admin:console_request_invalidate", args=(catch_request.pk,)
                )
                if can_invalidate
                else None,
                "history": audit_history(
                    self.site,
                    request,
                    OperatorTargetType.CATCH_REQUEST,
                    catch_request.pk,
                ),
            },
        )

    def invalidate_request(self, request: HttpRequest, request_id: int) -> HttpResponse:
        """Confirm the end of one request, and then invalidate it."""
        request_id = bounded_id(request_id)
        if request.method != "POST":
            if not has_permission(request, INVALIDATE_REQUEST):
                raise PermissionDenied
            if not CatchRequest.objects.filter(pk=request_id).exists():
                raise Http404
            return render_confirmation(
                self.site,
                request,
                area=REQUESTS,
                confirmation=Confirmation(
                    title=f"Invalidate catch request {request_id}?",
                    consequences=(
                        (
                            "The owner can no longer approve this request, and nobody can "
                            "restore it."
                        ),
                        "The player and the owner see it as unavailable.",
                        "The player can send a new request, if the normal rules allow it.",
                    ),
                    confirm_label="Invalidate request",
                    cancel_label="Keep request",
                    cancel_url=return_url(self.site, request, CatchRequest, request_id),
                ),
            )

        def explain(cause: Exception | None) -> str:
            if cause is not None:
                return "That request no longer exists. Nothing changed."
            return (
                "Only a pending or declined request in an open review window can be "
                "invalidated. Nothing changed."
            )

        return run_console_action(
            request,
            permission=INVALIDATE_REQUEST,
            action=OperatorAction.INVALIDATE_CATCH_REQUEST,
            target_type=OperatorTargetType.CATCH_REQUEST,
            target_id=request_id,
            operation=lambda: invalidate_request_as_operator(request_id=request_id),
            explain=explain,
            success="The request is invalidated.",
            redirect_to=lambda: return_url(
                self.site, request, CatchRequest, request_id
            ),
        )

    # Helpers

    def _require_view(self, request: HttpRequest, model: type[Model]) -> None:
        if not can_view(self.site, request, model):
            raise PermissionDenied

    def _list(
        self,
        request: HttpRequest,
        rows: QuerySet[Any],
        *,
        template: str,
        area: str,
        title: str,
        search_label: str,
        player_field: str,
        filters: tuple[SelectFilter, ...] = (),
        context: dict[str, Any] | None = None,
    ) -> HttpResponse:
        """List one kind of catch record with a search and a convention filter."""
        self._require_view(request, rows.model)
        search = read_search(request)
        convention = convention_filter(self.site, request)
        if convention.value:
            rows = rows.filter(convention_id=int(convention.value))
        if search:
            rows = rows.filter(
                participant_match(self.site, request, search, player_field)
            )
        page, query = paginate(request, rows)
        return render_page(
            self.site,
            request,
            template,
            area=area,
            title=title,
            context={
                "page": page,
                "query": query,
                "rows": participant_rows(self.site, request, page.object_list),
                "search_label": search_label,
                "search": search,
                "filters": (*filters, convention),
                **(context or {}),
            },
        )
