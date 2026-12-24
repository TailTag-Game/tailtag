"""The convention pages of the operator console (#576 AC10 to AC17).

The pages change data only through the convention services. A playability
change, an enrollment removal, and an activation deactivation are sensitive
actions, so each runs through the operator audit coordinator.
"""

from __future__ import annotations

import datetime
from collections.abc import Iterable
from dataclasses import dataclass
from typing import Final, cast

from django import forms
from django.contrib import messages
from django.contrib.admin import AdminSite
from django.core.exceptions import PermissionDenied
from django.db import transaction
from django.db.models import Q, QuerySet
from django.http import (
    Http404,
    HttpRequest,
    HttpResponse,
    HttpResponseRedirect,
)
from django.shortcuts import get_object_or_404
from django.urls import URLPattern, path, reverse
from django.utils import timezone

from conventions.admin import ConventionAdmin, ConventionAdminForm
from conventions.models import (
    Convention,
    ConventionEnrollment,
    ConventionStatus,
    FursuitActivation,
)
from conventions.review_deadline import review_window_open
from conventions.services import (
    ConventionNotReadyError,
    ConventionPlayabilityBoundaryError,
    activation_blockers,
    crosses_playability_boundary,
    deactivate_fursuit_activation_as_operator,
    remove_convention_enrollment,
    set_convention_admin_state,
)
from fursuits.models import Fursuit
from operator_audit.admin_actions import parse_admin_object_id
from operator_audit.models import OperatorAction, OperatorTargetType
from operator_audit.services import OperatorTransition
from profiles.models import PlayerProfile

from .pages import (
    CONVENTIONS,
    Confirmation,
    ListFilter,
    audit_history,
    bounded_id,
    can_view,
    console_view,
    has_permission,
    paginate,
    read_choice,
    read_search,
    render_confirmation,
    render_page,
    return_url,
    run_console_action,
)

CHANGE: Final = "conventions.change_convention"
SET_PLAYABILITY: Final = "conventions.set_convention_playability"
REMOVE_ENROLLMENT: Final = "conventions.remove_convention_enrollment"
DEACTIVATE_ACTIVATION: Final = "conventions.deactivate_fursuit_activation"
PREVIEW_SIZE: Final = 5

_ENDS_SESSIONS: Final = (
    "Every live catch session at this convention ends now, and its old catch codes "
    "are revoked."
)


class _StatusChangedError(Exception):
    """The convention changed after the operator saw it."""


@dataclass(frozen=True)
class _StatusAction:
    """One status that an operator can move a convention into."""

    label: str
    summary: str
    question: str
    confirm_label: str
    result: str
    consequences: tuple[str, ...]


_STATUS_ACTIONS: Final[dict[str, _StatusAction]] = {
    ConventionStatus.ACTIVE: _StatusAction(
        label="Make Active",
        summary="Players can join this convention and catch suits here.",
        question="Make {name} Active?",
        confirm_label="Make Active",
        result="{name} is now Active.",
        consequences=(
            "Players can join this convention now.",
            "Suit owners can start catch sessions here.",
        ),
    ),
    ConventionStatus.PAUSED: _StatusAction(
        label="Pause",
        summary="Ends any live catch sessions and holds approvals until it is Active again.",
        question="Pause {name}?",
        confirm_label="Pause convention",
        result="{name} is now Paused.",
        consequences=(
            (
                "Players cannot catch suits here until you make it Active again. "
                "Owners then start new sessions."
            ),
            (
                "Pending catch requests stay pending, but owners cannot approve them "
                "until then."
            ),
        ),
    ),
    ConventionStatus.COMPLETED: _StatusAction(
        label="Complete",
        summary="Ends any live catch sessions. Owners can still review requests until "
        "review ends.",
        question="Complete {name}?",
        confirm_label="Complete convention",
        result="{name} is now Completed.",
        consequences=(
            "Players can no longer join or catch suits here.",
            "Owners can still review pending requests until review ends.",
        ),
    ),
    ConventionStatus.CANCELLED: _StatusAction(
        label="Cancel convention",
        summary="Ends any live catch sessions. While the review window is open, "
        "invalidates every pending or declined request.",
        question="Cancel {name}?",
        confirm_label="Cancel convention",
        result="{name} is now Cancelled.",
        consequences=(
            "Players can no longer join or catch suits here.",
            (
                "While the review window is open, every pending or declined catch "
                "request becomes invalid. You cannot undo that."
            ),
        ),
    ),
}
# The status changes that the detail page offers. The Django admin page still
# offers every change, for example back to Draft.
_OFFERED: Final[dict[str, tuple[ConventionStatus, ...]]] = {
    ConventionStatus.DRAFT: (ConventionStatus.ACTIVE, ConventionStatus.CANCELLED),
    ConventionStatus.ACTIVE: (
        ConventionStatus.PAUSED,
        ConventionStatus.COMPLETED,
        ConventionStatus.CANCELLED,
    ),
    ConventionStatus.PAUSED: (
        ConventionStatus.ACTIVE,
        ConventionStatus.COMPLETED,
        ConventionStatus.CANCELLED,
    ),
    ConventionStatus.COMPLETED: (ConventionStatus.ACTIVE, ConventionStatus.CANCELLED),
    ConventionStatus.CANCELLED: (ConventionStatus.ACTIVE,),
}


@dataclass(frozen=True)
class StatusLink:
    """One status control on the detail page."""

    label: str
    summary: str
    url: str
    destructive: bool
    blockers: tuple[str, ...]


@dataclass(frozen=True)
class EnrollmentRow:
    """One enrollment. The name is None when the user cannot view players."""

    user_id: int
    name: str | None
    handle: str | None
    player_url: str | None
    selected: bool
    created_at: datetime.datetime
    remove_url: str | None


@dataclass(frozen=True)
class ActivationRow:
    """One activation. Suit fields are None when the user cannot view suits."""

    fursuit_id: int
    name: str | None
    owner_id: int | None
    suit_url: str | None
    is_active: bool
    activated_at: datetime.datetime
    deactivate_url: str | None


class ConventionDetailsForm(ConventionAdminForm):
    """The convention fields without the status, with the same rules."""

    class Meta(ConventionAdminForm.Meta):
        fields = ("name", "start_date", "end_date", "time_zone")
        help_texts = {  # noqa: RUF012
            "name": "",
            "start_date": "MM-DD-YYYY",
            "end_date": "MM-DD-YYYY",
        }
        widgets = {  # noqa: RUF012
            "start_date": forms.DateInput(attrs={"autocomplete": "off"}),
            "end_date": forms.DateInput(attrs={"autocomplete": "off"}),
        }


class ConventionPages:
    """The convention list, detail, forms, and actions."""

    def __init__(self, site: AdminSite) -> None:
        self.site = site

    @property
    def model_admin(self) -> ConventionAdmin:
        """Return the Django admin page, which owns the permission checks."""
        return cast(ConventionAdmin, self.site.get_model_admin(Convention))

    def get_urls(self) -> list[URLPattern]:
        base = "console/conventions/"
        one = f"{base}<int:convention_id>/"
        view = console_view
        site = self.site
        return [
            path(base, view(site, self.list_page), name="console_conventions"),
            path(
                f"{base}new/",
                view(site, self.create_page, post=True),
                name="console_convention_add",
            ),
            path(one, view(site, self.detail_page), name="console_convention"),
            path(
                f"{one}edit/",
                view(site, self.edit_page, post=True),
                name="console_convention_edit",
            ),
            path(
                f"{one}status/<str:status>/",
                view(site, self.status_action, post=True),
                name="console_convention_status",
            ),
            path(
                f"{one}enrollments/",
                view(site, self.enrollments_page),
                name="console_enrollments",
            ),
            path(
                f"{one}enrollments/<int:enrollment_id>/remove/",
                view(site, self.remove_enrollment, post=True),
                name="console_enrollment_remove",
            ),
            path(
                f"{one}activations/",
                view(site, self.activations_page),
                name="console_activations",
            ),
            path(
                f"{one}activations/<int:activation_id>/deactivate/",
                view(site, self.deactivate_activation, post=True),
                name="console_activation_deactivate",
            ),
        ]

    # Pages

    def list_page(self, request: HttpRequest) -> HttpResponse:
        """List conventions, newest start date first."""
        self._require_view(request)
        status = read_choice(request, "status", ConventionStatus.values)
        search = read_search(request)
        rows = Convention.objects.order_by("-start_date", "name", "pk")
        if status:
            rows = rows.filter(status=status)
        if search:
            match = Q(name__icontains=search)
            convention_id = parse_admin_object_id(search)
            if convention_id is not None:
                match |= Q(pk=convention_id)
            rows = rows.filter(match)
        page, query = paginate(request, rows)
        return render_page(
            self.site,
            request,
            "conventions.html",
            area=CONVENTIONS,
            title="Conventions",
            context={
                "page": page,
                "query": query,
                "filter": ListFilter(
                    search_label="Find a convention",
                    placeholder="Name or ID",
                    search=search,
                    legend="Status",
                    param="status",
                    value=status,
                    choices=tuple(
                        (item.value, str(item.label)) for item in ConventionStatus
                    ),
                ),
                "can_add": self.model_admin.has_add_permission(request),
            },
        )

    def detail_page(self, request: HttpRequest, convention_id: int) -> HttpResponse:
        """Show one convention, its enrollments, and its suit activations."""
        convention = self._convention(request, convention_id)
        enrollments = self._enrollments(request, convention)
        activations = self._activations(request, convention)
        return render_page(
            self.site,
            request,
            "convention_detail.html",
            area=CONVENTIONS,
            title=convention.name,
            context={
                "convention": convention,
                "blockers": activation_blockers(
                    convention.time_zone, convention.end_date
                ),
                "review_open": review_window_open(convention, timezone.now()),
                "can_edit": has_permission(request, CHANGE),
                "status_links": self._status_links(request, convention),
                "enrollments": None
                if enrollments is None
                else self._enrollment_rows(request, enrollments[:PREVIEW_SIZE]),
                "enrollment_count": None
                if enrollments is None
                else enrollments.count(),
                "activations": None
                if activations is None
                else self._activation_rows(request, activations[:PREVIEW_SIZE]),
                "active_count": None
                if activations is None
                else activations.filter(is_active=True).count(),
                "history": audit_history(
                    self.site, request, OperatorTargetType.CONVENTION, convention.pk
                ),
            },
        )

    def enrollments_page(
        self, request: HttpRequest, convention_id: int
    ) -> HttpResponse:
        """List every enrollment of one convention."""
        convention = self._convention(request, convention_id)
        rows = self._enrollments(request, convention)
        if rows is None:
            raise PermissionDenied
        page, query = paginate(request, rows)
        return render_page(
            self.site,
            request,
            "enrollments.html",
            area=CONVENTIONS,
            title=f"Enrollments at {convention.name}",
            context={
                "convention": convention,
                "page": page,
                "query": query,
                "enrollments": self._enrollment_rows(request, page.object_list),
            },
        )

    def activations_page(
        self, request: HttpRequest, convention_id: int
    ) -> HttpResponse:
        """List every suit activation of one convention."""
        convention = self._convention(request, convention_id)
        rows = self._activations(request, convention)
        if rows is None:
            raise PermissionDenied
        page, query = paginate(request, rows)
        return render_page(
            self.site,
            request,
            "activations.html",
            area=CONVENTIONS,
            title=f"Suit activations at {convention.name}",
            context={
                "convention": convention,
                "page": page,
                "query": query,
                "activations": self._activation_rows(request, page.object_list),
            },
        )

    # Forms

    def create_page(self, request: HttpRequest) -> HttpResponse:
        """Create a Draft convention."""
        if not self.model_admin.has_add_permission(request):
            raise PermissionDenied
        form = ConventionDetailsForm(request.POST or None)
        if request.method == "POST" and form.is_valid():
            with transaction.atomic():
                convention = cast(Convention, form.save(commit=False))
                self.model_admin.save_model(request, convention, form, change=False)
                self.model_admin.log_addition(
                    request,
                    convention,
                    self._change_message(request, form, add=True),
                )
            messages.success(request, f"{convention.name} is now a Draft convention.")
            return HttpResponseRedirect(self._return_url(request, convention.pk))
        return self._form_page(
            request, form, "New convention", reverse("admin:console_conventions")
        )

    def edit_page(self, request: HttpRequest, convention_id: int) -> HttpResponse:
        """Edit the name, dates, and time zone. The status never changes here."""
        if not has_permission(request, CHANGE):
            raise PermissionDenied
        convention = self._convention(request, convention_id)
        url = _convention_url(convention.pk)
        title = f"Edit {convention.name}"
        if request.method != "POST":
            form = ConventionDetailsForm(instance=convention)
            return self._form_page(request, form, title, url)
        with transaction.atomic():
            # The lock keeps the status that the service writes back current.
            locked = get_object_or_404(
                Convention.objects.select_for_update(), pk=convention.pk
            )
            form = ConventionDetailsForm(request.POST, instance=locked)
            if not form.is_valid():
                return self._form_page(request, form, title, url)
            details = form.cleaned_data
            transition = set_convention_admin_state(
                convention_id=locked.pk,
                name=details["name"],
                status=locked.status,
                start_date=details["start_date"],
                end_date=details["end_date"],
                time_zone=details["time_zone"],
                expected_is_playable=locked.is_playable,
                allow_playability_transition=False,
            )
            if transition.changed:
                self.model_admin.log_change(
                    request,
                    transition.value,
                    self._change_message(request, form),
                )
        messages.success(
            request,
            "The details are saved." if transition.changed else "Nothing changed.",
        )
        return HttpResponseRedirect(url)

    # Actions

    def status_action(
        self, request: HttpRequest, convention_id: int, status: str
    ) -> HttpResponse:
        """Confirm a status change, and then apply it."""
        action = _STATUS_ACTIONS.get(status)
        target_id = bounded_id(convention_id)
        if action is None:
            raise Http404
        convention = Convention.objects.filter(pk=target_id).first()
        if request.method != "POST":
            return self._confirm_status(request, convention, status, action)

        seen = request.POST.get("from", "")
        revision = request.POST.get("revision", "")
        # A stale page can submit a change that no longer crosses the boundary.
        # It stays a sensitive attempt, so the audit log still records it.
        sensitive = (
            convention is None
            or crosses_playability_boundary(convention.status, status)
            or crosses_playability_boundary(seen, status)
        )
        name = "The convention" if convention is None else convention.name
        success = action.result.format(name=name)

        def operation() -> OperatorTransition[Convention]:
            return self._set_status(
                request, target_id, seen, revision, status, sensitive
            )

        def explain(cause: Exception | None) -> str:
            return _explain_status(target_id, cause)

        if sensitive:
            return run_console_action(
                request,
                permission=SET_PLAYABILITY,
                action=OperatorAction.SET_CONVENTION_PLAYABILITY,
                target_type=OperatorTargetType.CONVENTION,
                target_id=target_id,
                operation=operation,
                refusals=(
                    _StatusChangedError,
                    ConventionNotReadyError,
                    ConventionPlayabilityBoundaryError,
                ),
                explain=explain,
                success=success,
                redirect_to=lambda: self._return_url(request, target_id),
            )
        if not has_permission(request, CHANGE):
            raise PermissionDenied
        try:
            changed = operation().changed
        except (
            Convention.DoesNotExist,
            _StatusChangedError,
            ConventionPlayabilityBoundaryError,
        ) as error:
            messages.error(request, explain(error))
        else:
            if changed:
                messages.success(request, success)
            else:
                messages.error(request, explain(None))
        return HttpResponseRedirect(self._return_url(request, target_id))

    def remove_enrollment(
        self, request: HttpRequest, convention_id: int, enrollment_id: int
    ) -> HttpResponse:
        """Confirm the removal of one enrollment, and then remove it."""
        convention_id = bounded_id(convention_id)
        enrollment_id = bounded_id(enrollment_id)
        rows = ConventionEnrollment.objects.filter(
            pk=enrollment_id, convention_id=convention_id
        )
        if request.method != "POST":
            if not has_permission(request, REMOVE_ENROLLMENT):
                raise PermissionDenied
            enrollment = rows.first()
            if enrollment is None:
                raise Http404
            return render_confirmation(
                self.site,
                request,
                area=CONVENTIONS,
                confirmation=Confirmation(
                    title=f"Remove TailTag user {enrollment.user_id}?",
                    consequences=(
                        "The player leaves this convention.",
                        (
                            "Live catch sessions of the player's suits here end now, "
                            "and their old catch codes are revoked."
                        ),
                        (
                            "While the review window is open, the player's pending and "
                            "declined requests here become invalid, as a player and as "
                            "a suit owner. You cannot undo that."
                        ),
                    ),
                    confirm_label="Remove enrollment",
                    cancel_label="Keep enrollment",
                    cancel_url=self._return_url(request, convention_id),
                ),
            )

        def operation() -> OperatorTransition[None]:
            if not rows.exists():
                raise ConventionEnrollment.DoesNotExist
            return remove_convention_enrollment(enrollment_id=enrollment_id)

        return run_console_action(
            request,
            permission=REMOVE_ENROLLMENT,
            action=OperatorAction.REMOVE_CONVENTION_ENROLLMENT,
            target_type=OperatorTargetType.CONVENTION_ENROLLMENT,
            target_id=enrollment_id,
            operation=operation,
            explain=lambda _: "That enrollment is already gone. Nothing changed.",
            success="The enrollment is removed.",
            redirect_to=lambda: self._return_url(request, convention_id),
        )

    def deactivate_activation(
        self, request: HttpRequest, convention_id: int, activation_id: int
    ) -> HttpResponse:
        """Confirm the end of one suit activation, and then deactivate it."""
        convention_id = bounded_id(convention_id)
        activation_id = bounded_id(activation_id)
        rows = FursuitActivation.objects.filter(
            pk=activation_id, convention_id=convention_id
        )
        if request.method != "POST":
            if not has_permission(request, DEACTIVATE_ACTIVATION):
                raise PermissionDenied
            activation = rows.first()
            if activation is None:
                raise Http404
            return render_confirmation(
                self.site,
                request,
                area=CONVENTIONS,
                confirmation=Confirmation(
                    title=f"Deactivate suit {activation.fursuit_id} here?",
                    consequences=(
                        (
                            "The suit's live catch session at this convention ends "
                            "now, and its old catch code is revoked."
                        ),
                        (
                            "While the review window is open, pending and declined "
                            "requests for this suit here become invalid. You cannot "
                            "undo that."
                        ),
                        "Only the suit owner can activate the suit here again.",
                    ),
                    confirm_label="Deactivate suit",
                    cancel_label="Keep it active",
                    cancel_url=self._return_url(request, convention_id),
                ),
            )

        def operation() -> OperatorTransition[FursuitActivation]:
            if not rows.exists():
                raise FursuitActivation.DoesNotExist
            return deactivate_fursuit_activation_as_operator(
                activation_id=activation_id
            )

        return run_console_action(
            request,
            permission=DEACTIVATE_ACTIVATION,
            action=OperatorAction.DEACTIVATE_FURSUIT_ACTIVATION,
            target_type=OperatorTargetType.FURSUIT_ACTIVATION,
            target_id=activation_id,
            operation=operation,
            explain=lambda _: "That suit is not active here. Nothing changed.",
            success="The suit is no longer active at this convention.",
            redirect_to=lambda: self._return_url(request, convention_id),
        )

    # Helpers

    def _change_message(
        self, request: HttpRequest, form: ConventionDetailsForm, *, add: bool = False
    ) -> list[dict[str, dict[str, list[str]]]]:
        """Describe the change like the Django admin page does."""
        return self.model_admin.construct_change_message(  # pyright: ignore[reportUnknownMemberType]
            request, cast(forms.Form, form), [], add=add
        )

    def _require_view(self, request: HttpRequest) -> None:
        if not self.model_admin.has_view_permission(request):
            raise PermissionDenied

    def _convention(self, request: HttpRequest, convention_id: int) -> Convention:
        self._require_view(request)
        return get_object_or_404(Convention, pk=bounded_id(convention_id))

    def _return_url(self, request: HttpRequest, convention_id: int) -> str:
        return return_url(self.site, request, Convention, convention_id)

    def _form_page(
        self, request: HttpRequest, form: forms.BaseForm, title: str, cancel_url: str
    ) -> HttpResponse:
        return render_page(
            self.site,
            request,
            "convention_form.html",
            area=CONVENTIONS,
            title=title,
            context={"form": form, "cancel_url": cancel_url},
        )

    def _status_links(
        self, request: HttpRequest, convention: Convention
    ) -> list[StatusLink]:
        links: list[StatusLink] = []
        for status in _OFFERED[convention.status]:
            crosses = crosses_playability_boundary(convention.status, status)
            if not has_permission(request, SET_PLAYABILITY if crosses else CHANGE):
                continue
            action = _STATUS_ACTIONS[status]
            links.append(
                StatusLink(
                    label=action.label,
                    summary=action.summary,
                    url=reverse(
                        "admin:console_convention_status",
                        args=(convention.pk, status.value),
                    ),
                    destructive=status is ConventionStatus.CANCELLED,
                    blockers=tuple(
                        activation_blockers(convention.time_zone, convention.end_date)
                    )
                    if status is ConventionStatus.ACTIVE
                    else (),
                )
            )
        return links

    def _confirm_status(
        self,
        request: HttpRequest,
        convention: Convention | None,
        status: str,
        action: _StatusAction,
    ) -> HttpResponse:
        if convention is None:
            raise Http404
        crosses = crosses_playability_boundary(convention.status, status)
        if not has_permission(request, SET_PLAYABILITY if crosses else CHANGE):
            raise PermissionDenied
        url = _convention_url(convention.pk)
        if convention.status == status:
            messages.error(request, _explain_status(convention.pk, None))
            return HttpResponseRedirect(url)
        return render_confirmation(
            self.site,
            request,
            area=CONVENTIONS,
            confirmation=Confirmation(
                title=action.question.format(name=convention.name),
                consequences=(
                    *((_ENDS_SESSIONS,) if convention.is_playable else ()),
                    *action.consequences,
                ),
                confirm_label=action.confirm_label,
                cancel_label=f"Keep it {ConventionStatus(convention.status).label}",
                cancel_url=url,
                fields=(
                    ("from", convention.status),
                    ("revision", _revision(convention)),
                ),
                destructive=status != ConventionStatus.ACTIVE.value,
            ),
        )

    def _set_status(
        self,
        request: HttpRequest,
        convention_id: int,
        seen: str,
        revision: str,
        status: str,
        crosses: bool,
    ) -> OperatorTransition[Convention]:
        """Change only the status, if the operator saw this exact convention."""
        with transaction.atomic():
            convention = Convention.objects.select_for_update().get(pk=convention_id)
            # The status can leave and return, so the status alone proves nothing.
            if convention.status != seen or _revision(convention) != revision:
                raise _StatusChangedError
            # The caller chose the permission before this lock. If the status
            # changed since then, that choice can be wrong.
            if crosses_playability_boundary(convention.status, status) != crosses:
                raise _StatusChangedError
            transition = set_convention_admin_state(
                convention_id=convention.pk,
                name=convention.name,
                status=status,
                start_date=convention.start_date,
                end_date=convention.end_date,
                time_zone=convention.time_zone,
                expected_is_playable=convention.is_playable,
                allow_playability_transition=crosses,
                require_activation_ready=True,
            )
            if transition.changed:
                self.model_admin.log_change(
                    request, transition.value, [{"changed": {"fields": ["Status"]}}]
                )
            return transition

    def _enrollments(
        self, request: HttpRequest, convention: Convention
    ) -> QuerySet[ConventionEnrollment] | None:
        if not can_view(self.site, request, ConventionEnrollment):
            return None
        return ConventionEnrollment.objects.filter(convention=convention).order_by(
            "-created_at", "-pk"
        )

    def _activations(
        self, request: HttpRequest, convention: Convention
    ) -> QuerySet[FursuitActivation] | None:
        if not can_view(self.site, request, FursuitActivation):
            return None
        return FursuitActivation.objects.filter(convention=convention).order_by(
            "-is_active", "-activated_at", "-pk"
        )

    def _enrollment_rows(
        self, request: HttpRequest, rows: Iterable[ConventionEnrollment]
    ) -> list[EnrollmentRow]:
        # Names belong to the player pages, so they need that permission.
        show_players = can_view(self.site, request, PlayerProfile)
        can_remove = has_permission(request, REMOVE_ENROLLMENT)
        profiles: dict[int, PlayerProfile] = {}
        enrollments = list(rows)
        if show_players:
            profiles = PlayerProfile.objects.in_bulk(
                [enrollment.user_id for enrollment in enrollments]
            )
        result: list[EnrollmentRow] = []
        for enrollment in enrollments:
            profile = profiles.get(enrollment.user_id)
            result.append(
                EnrollmentRow(
                    user_id=enrollment.user_id,
                    name=None if profile is None else profile.display_name,
                    handle=None if profile is None else profile.handle,
                    player_url=None
                    if profile is None
                    else reverse("admin:console_player", args=(profile.pk,)),
                    selected=enrollment.is_active,
                    created_at=enrollment.created_at,
                    remove_url=reverse(
                        "admin:console_enrollment_remove",
                        args=(enrollment.convention_id, enrollment.pk),
                    )
                    if can_remove
                    else None,
                )
            )
        return result

    def _activation_rows(
        self, request: HttpRequest, rows: Iterable[FursuitActivation]
    ) -> list[ActivationRow]:
        # Suit names and owners belong to the suit pages.
        show_suits = can_view(self.site, request, Fursuit)
        can_deactivate = has_permission(request, DEACTIVATE_ACTIVATION)
        activations = list(rows)
        suits: dict[int, Fursuit] = {}
        if show_suits:
            suits = Fursuit.objects.in_bulk(
                [activation.fursuit_id for activation in activations]
            )
        result: list[ActivationRow] = []
        for activation in activations:
            suit = suits.get(activation.fursuit_id)
            result.append(
                ActivationRow(
                    fursuit_id=activation.fursuit_id,
                    name=None if suit is None else suit.name,
                    owner_id=None if suit is None else suit.owner_id,
                    suit_url=None
                    if suit is None
                    else reverse("admin:console_suit", args=(suit.pk,)),
                    is_active=activation.is_active,
                    activated_at=activation.activated_at,
                    deactivate_url=reverse(
                        "admin:console_activation_deactivate",
                        args=(activation.convention_id, activation.pk),
                    )
                    if can_deactivate and activation.is_active
                    else None,
                )
            )
        return result


def _revision(convention: Convention) -> str:
    """Identify the saved version of a convention. Every save changes it."""
    return convention.updated_at.isoformat()


def _convention_url(convention_id: int) -> str:
    return reverse("admin:console_convention", args=(convention_id,))


def _explain_status(convention_id: int, cause: Exception | None) -> str:
    """Say in plain words why a status change did not happen."""
    convention = Convention.objects.filter(pk=convention_id).first()
    if convention is None:
        return "That convention no longer exists. Nothing changed."
    if isinstance(cause, ConventionNotReadyError):
        blockers = activation_blockers(convention.time_zone, convention.end_date)
        return (
            f"{convention.name} cannot become Active: {'; '.join(blockers)}. "
            "Nothing changed."
        )
    return (
        f"{convention.name} is {ConventionStatus(convention.status).label} now. Someone may "
        "have changed it after you opened the page. Nothing changed."
    )
