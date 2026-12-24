"""The suit pages of the operator console (#576 AC21, AC22).

One suit has tags, catch sessions, and catch credentials. An operator can end
the current one of each. No page shows a token or a payload.
"""

from __future__ import annotations

import datetime
import logging
import uuid
from collections.abc import Callable, Iterable
from dataclasses import dataclass
from typing import Any, Final

from django.contrib.admin import AdminSite
from django.core.exceptions import PermissionDenied
from django.db.models import F, Q, QuerySet
from django.http import Http404, HttpRequest, HttpResponse
from django.shortcuts import get_object_or_404
from django.urls import URLPattern, path, reverse
from django.utils import timezone

from conventions.catch_credentials import revoke_catch_credential_as_operator
from conventions.catch_sessions import terminate_session_as_operator
from conventions.models import (
    Convention,
    FursuitCatchCredential,
    FursuitCatchCredentialRevocationReason,
    FursuitCatchSession,
    FursuitCatchSessionEndReason,
)
from fursuits.models import Fursuit, FursuitTag, FursuitTagRevocationReason
from fursuits.tags import revoke_tag_as_operator
from media.service import read_image_url
from operator_audit.admin_actions import parse_admin_object_id
from operator_audit.models import OperatorAction, OperatorTargetType
from operator_audit.services import OperatorTransition
from profiles.models import PlayerProfile

from .moderation import STATES, SUIT_SWITCH, disable_view, enable_view
from .pages import (
    SUITS,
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

PREVIEW_SIZE: Final = 5
logger = logging.getLogger(__name__)

type SuitRecord = FursuitTag | FursuitCatchSession | FursuitCatchCredential


@dataclass(frozen=True)
class RecordKind:
    """One kind of suit record, and how an operator ends the current one."""

    model: type[FursuitTag | FursuitCatchSession | FursuitCatchCredential]
    suit_field: str
    end_field: str
    title: str
    first_label: str
    start_label: str
    end_label: str
    empty: str
    permission: str
    action: OperatorAction
    target_type: OperatorTargetType
    end: Callable[[int], OperatorTransition[Any]]
    control: str
    question: str
    consequences: tuple[str, ...]
    confirm_label: str
    cancel_label: str
    success: str
    refused: str


KINDS: Final[dict[str, RecordKind]] = {
    "tags": RecordKind(
        model=FursuitTag,
        suit_field="fursuit_id",
        end_field="revoked_at",
        title="Tags",
        first_label="Tag",
        start_label="Created",
        end_label="Revoked",
        empty="This suit never had a tag.",
        permission="fursuits.revoke_fursuit_tag",
        action=OperatorAction.REVOKE_FURSUIT_TAG,
        target_type=OperatorTargetType.FURSUIT_TAG,
        end=revoke_tag_as_operator,
        control="Revoke",
        question="Revoke this tag?",
        consequences=(
            "Every printed and saved copy of this tag stops working for good.",
            "The suit has no tag until its owner creates a new one in the app.",
            "Pending catch requests stay open for review.",
        ),
        confirm_label="Revoke tag",
        cancel_label="Keep tag",
        success="The tag is revoked.",
        refused="That tag is not the current tag of this suit. Nothing changed.",
    ),
    "sessions": RecordKind(
        model=FursuitCatchSession,
        suit_field="activation__fursuit_id",
        end_field="ended_at",
        title="Catch sessions",
        first_label="Convention",
        start_label="Started",
        end_label="Ended",
        empty="This suit never had a catch session.",
        permission="conventions.terminate_catch_session",
        action=OperatorAction.TERMINATE_CATCH_SESSION,
        target_type=OperatorTargetType.FURSUIT_CATCH_SESSION,
        end=terminate_session_as_operator,
        control="End",
        question="End this catch session?",
        consequences=(
            (
                "Players cannot catch the suit at this convention until its owner "
                "starts a new session."
            ),
            "The owner can do that at any time. To stop that, disable the suit.",
            "Pending catch requests stay open for review.",
        ),
        confirm_label="End session",
        cancel_label="Keep session",
        success="The catch session is ended.",
        refused="That catch session is not open for this suit. Nothing changed.",
    ),
    "credentials": RecordKind(
        model=FursuitCatchCredential,
        suit_field="activation__fursuit_id",
        end_field="revoked_at",
        title="Catch credentials",
        first_label="Convention",
        start_label="Created",
        end_label="Revoked",
        empty="This suit never had a catch credential.",
        permission="conventions.revoke_catch_credential",
        action=OperatorAction.REVOKE_CATCH_CREDENTIAL,
        target_type=OperatorTargetType.FURSUIT_CATCH_CREDENTIAL,
        end=revoke_catch_credential_as_operator,
        control="Revoke",
        question="Revoke this catch credential?",
        consequences=(
            "Every copy of this old catch code stops working for good.",
            (
                "While catch requests are on, players already cannot use these codes, "
                "and the app creates no new one."
            ),
            (
                "To stop catches of this suit, end its catch session, revoke its tag, "
                "or disable it."
            ),
        ),
        confirm_label="Revoke credential",
        cancel_label="Keep credential",
        success="The catch credential is revoked.",
        refused=(
            "That catch credential is not current for this suit. Nothing changed."
        ),
    ),
}


@dataclass(frozen=True)
class RecordRow:
    """One suit record. It never holds a token."""

    name: str
    url: str | None
    tone: str
    icon: str
    state: str
    started_at: datetime.datetime
    ended_at: datetime.datetime | None
    expires_at: datetime.datetime | None
    note: str
    time_zone: str | None
    control_url: str | None
    record_id: int


@dataclass(frozen=True)
class RecordTable:
    """The records of one kind on the suit page or on their own page."""

    kind: RecordKind
    url: str
    count: int
    rows: list[RecordRow]


def suit_photo_url(suit: Fursuit) -> str | None:
    """Return a new short-lived photo link, or None. The page loads anyway."""
    try:
        return read_image_url(suit.photo_key)
    except Exception:  # noqa: BLE001 - a storage failure must not block moderation.
        # The key and the exception text can identify the photo.
        logger.warning("Suit photo link is unavailable.")
        return None


class SuitPages:
    """The suit list, detail, record lists, and actions."""

    def __init__(self, site: AdminSite) -> None:
        self.site = site

    def get_urls(self) -> list[URLPattern]:
        base = "console/suits/"
        one = f"{base}<int:suit_id>/"
        site = self.site
        return [
            path(base, console_view(site, self.list_page), name="console_suits"),
            path(one, console_view(site, self.detail_page), name="console_suit"),
            path(
                f"{one}disable/",
                console_view(site, self.disable, post=True),
                name="console_suit_disable",
            ),
            path(
                f"{one}enable/",
                console_view(site, self.enable, post=True, get=False),
                name="console_suit_enable",
            ),
            path(
                f"{one}<str:kind>/",
                console_view(site, self.records_page),
                name="console_suit_records",
            ),
            path(
                f"{one}<str:kind>/<int:record_id>/end/",
                console_view(site, self.end_record, post=True),
                name="console_suit_record_end",
            ),
        ]

    # Pages

    def list_page(self, request: HttpRequest) -> HttpResponse:
        """List suits, newest first."""
        self._require_view(request)
        state = read_choice(request, "state", dict(STATES))
        search = read_search(request)
        rows = Fursuit.objects.order_by("-pk")
        if state:
            rows = rows.filter(is_enabled=state == "enabled")
        if search:
            rows = rows.filter(_suit_match(search))
        page, query = paginate(request, rows)
        return render_page(
            self.site,
            request,
            "suits.html",
            area=SUITS,
            title="Suits",
            context={
                "page": page,
                "query": query,
                "filter": ListFilter(
                    search_label="Find a suit",
                    placeholder="Name or any ID",
                    search=search,
                    legend="State",
                    param="state",
                    value=state,
                    choices=STATES,
                ),
            },
        )

    def detail_page(self, request: HttpRequest, suit_id: int) -> HttpResponse:
        """Show one suit with its photo, tags, sessions, and credentials."""
        suit = self._suit(request, suit_id)
        show_players = can_view(self.site, request, PlayerProfile)
        tables: list[RecordTable] = []
        for key, kind in KINDS.items():
            if not can_view(self.site, request, kind.model):
                continue
            records = _records(kind, suit.pk)
            tables.append(
                RecordTable(
                    kind=kind,
                    url=reverse("admin:console_suit_records", args=(suit.pk, key)),
                    count=records.count(),
                    rows=self._rows(request, suit, key, records[:PREVIEW_SIZE]),
                )
            )
        return render_page(
            self.site,
            request,
            "suit_detail.html",
            area=SUITS,
            title=suit.name,
            context={
                "suit": suit,
                "photo_url": suit_photo_url(suit),
                "can_view_players": show_players,
                "owner_disabled": show_players
                and PlayerProfile.objects.filter(
                    pk=suit.owner_id, is_enabled=False
                ).exists(),
                "can_switch": has_permission(request, SUIT_SWITCH.permission),
                "switch": SUIT_SWITCH,
                "tables": tables,
                "history": audit_history(
                    self.site, request, OperatorTargetType.FURSUIT, suit.pk
                ),
            },
        )

    def records_page(
        self, request: HttpRequest, suit_id: int, kind: str
    ) -> HttpResponse:
        """List every tag, session, or credential of one suit."""
        spec = _kind(kind)
        suit = self._suit(request, suit_id)
        if not can_view(self.site, request, spec.model):
            raise PermissionDenied
        page, query = paginate(request, _records(spec, suit.pk))
        return render_page(
            self.site,
            request,
            "suit_records.html",
            area=SUITS,
            title=f"{spec.title} of {suit.name}",
            context={
                "suit": suit,
                "page": page,
                "query": query,
                "table": RecordTable(
                    kind=spec,
                    url=request.path,
                    count=page.paginator.count,
                    rows=self._rows(request, suit, kind, page.object_list),
                ),
            },
        )

    # Actions

    def disable(self, request: HttpRequest, suit_id: int) -> HttpResponse:
        return disable_view(self.site, request, SUIT_SWITCH, suit_id)

    def enable(self, request: HttpRequest, suit_id: int) -> HttpResponse:
        return enable_view(self.site, request, SUIT_SWITCH, suit_id)

    def end_record(
        self, request: HttpRequest, suit_id: int, kind: str, record_id: int
    ) -> HttpResponse:
        """Confirm the end of one tag, session, or credential, and end it."""
        spec = _kind(kind)
        suit_id = bounded_id(suit_id)
        record_id = bounded_id(record_id)
        rows = spec.model.objects.filter(pk=record_id, **{spec.suit_field: suit_id})
        if request.method != "POST":
            if not has_permission(request, spec.permission):
                raise PermissionDenied
            if not rows.exists():
                raise Http404
            return render_confirmation(
                self.site,
                request,
                area=SUITS,
                confirmation=Confirmation(
                    title=spec.question,
                    consequences=spec.consequences,
                    confirm_label=spec.confirm_label,
                    cancel_label=spec.cancel_label,
                    cancel_url=return_url(self.site, request, Fursuit, suit_id),
                ),
            )

        def operation() -> OperatorTransition[Any]:
            if not rows.exists():
                raise spec.model.DoesNotExist
            return spec.end(record_id)

        return run_console_action(
            request,
            permission=spec.permission,
            action=spec.action,
            target_type=spec.target_type,
            target_id=record_id,
            operation=operation,
            explain=lambda _: spec.refused,
            success=spec.success,
            redirect_to=lambda: return_url(self.site, request, Fursuit, suit_id),
        )

    # Helpers

    def _require_view(self, request: HttpRequest) -> None:
        if not can_view(self.site, request, Fursuit):
            raise PermissionDenied

    def _suit(self, request: HttpRequest, suit_id: int) -> Fursuit:
        self._require_view(request)
        return get_object_or_404(Fursuit, pk=bounded_id(suit_id))

    def _rows(
        self,
        request: HttpRequest,
        suit: Fursuit,
        key: str,
        records: Iterable[SuitRecord],
    ) -> list[RecordRow]:
        can_end = has_permission(request, KINDS[key].permission)
        show_conventions = can_view(self.site, request, Convention)
        now = timezone.now()
        rows: list[RecordRow] = []
        for record in records:
            url = None
            time_zone = None
            if isinstance(record, FursuitTag):
                name = f"Tag {record.pk}"
            else:
                convention = record.activation.convention
                name = f"Convention {convention.pk}"
                time_zone = convention.time_zone
                # Convention names belong to the convention pages.
                if show_conventions:
                    name = convention.name
                    url = reverse("admin:console_convention", args=(convention.pk,))
            started_at, ended_at, chip, note = _state(record, now)
            tone, icon, state = chip
            rows.append(
                RecordRow(
                    name=name,
                    url=url,
                    tone=tone,
                    icon=icon,
                    state=state,
                    started_at=started_at,
                    ended_at=ended_at,
                    expires_at=record.expires_at
                    if isinstance(record, FursuitCatchSession) and ended_at is None
                    else None,
                    note=note,
                    time_zone=time_zone,
                    control_url=reverse(
                        "admin:console_suit_record_end",
                        args=(suit.pk, key, record.pk),
                    )
                    if can_end and ended_at is None
                    else None,
                    record_id=record.pk,
                )
            )
        return rows


def _kind(key: str) -> RecordKind:
    kind = KINDS.get(key)
    if kind is None:
        raise Http404
    return kind


def _records(kind: RecordKind, suit_id: int) -> QuerySet[Any]:
    """Return the records of one suit, the current ones first."""
    rows: QuerySet[Any] = kind.model.objects.filter(**{kind.suit_field: suit_id})
    if kind.model is not FursuitTag:
        rows = rows.select_related("activation__convention")
    # The token never leaves the database.
    if kind.model is not FursuitCatchSession:
        rows = rows.defer("token")
    return rows.order_by(F(kind.end_field).desc(nulls_first=True), "-pk")


def _state(
    record: SuitRecord, now: datetime.datetime
) -> tuple[datetime.datetime, datetime.datetime | None, tuple[str, str, str], str]:
    """Return the start, the end, the chip, and the end reason of a record."""
    if isinstance(record, FursuitCatchSession):
        if record.ended_at is not None:
            reason = str(FursuitCatchSessionEndReason(record.end_reason).label)
            return record.started_at, record.ended_at, _ENDED, reason
        if record.expires_at <= now:
            return record.started_at, None, _EXPIRED, ""
        return record.started_at, None, _LIVE, ""
    if record.revoked_at is None:
        return record.created_at, None, _CURRENT, ""
    reasons = (
        FursuitTagRevocationReason
        if isinstance(record, FursuitTag)
        else FursuitCatchCredentialRevocationReason
    )
    reason = str(reasons(record.revocation_reason).label)
    return record.created_at, record.revoked_at, _REVOKED, reason


_LIVE: Final = ("success", "check", "Live")
_EXPIRED: Final = ("neutral", "pause", "Expired")
_ENDED: Final = ("neutral", "cross", "Ended")
_CURRENT: Final = ("success", "check", "Current")
_REVOKED: Final = ("neutral", "cross", "Revoked")


def _suit_match(search: str) -> Q:
    """Match a part of the name, or an exact suit, owner, or TailTag ID."""
    match = Q(name__icontains=search)
    number = parse_admin_object_id(search)
    if number is not None:
        match |= Q(pk=number) | Q(owner_id=number)
    try:
        match |= Q(tailtag_id=uuid.UUID(search))
    except ValueError:
        pass
    return match
