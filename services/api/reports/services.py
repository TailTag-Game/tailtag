"""Create, close, and delete player reports (#567).

The server finds the target from the screen record that the player reported
from (#567 G4). Each source keeps the eligibility of its own screen (G15).
"""

from __future__ import annotations

import datetime
import math
from dataclasses import dataclass
from typing import Final, Literal

from django.db import transaction
from django.db.models import Q

from accounts.models import User
from catches.models import Catch, CatchRequest
from catches.owner_requests import open_owner_request_rows
from catches.tag_preview import TagPreviewError, TagPreviewSelfCatchError, preview_tag
from config.catch_requests_gate import catch_requests_enabled
from conventions.review_deadline import database_now
from fursuits.availability import is_fursuit_available
from fursuits.models import Fursuit
from observability.outcomes import Outcome, Reason, Signal, record_outcome
from operator_audit.services import OperatorTransition
from profiles.eligibility import is_participation_eligible
from profiles.models import PlayerProfile
from reports.models import (
    REASONS_BY_TARGET,
    Report,
    ReportReason,
    ReportResolution,
    ReportStatus,
    ReportTarget,
)

# At most this many new reports per reporter in any rolling window (#567 G8).
REPORT_LIMIT: Final = 20
REPORT_LIMIT_WINDOW: Final = datetime.timedelta(hours=24)
# Closed reports go this long after they close (#567 G10).
CLOSED_REPORT_RETENTION: Final = datetime.timedelta(days=30)

Source = Literal["tag_payload", "catch_request_id", "catch_id"]


@dataclass(frozen=True)
class ReportInput:
    """A validated request body. Exactly one source is set."""

    target: ReportTarget
    source: Source
    tag_payload: str | None
    source_id: int | None
    reason: ReportReason
    note: str


@dataclass(frozen=True)
class ReportResult:
    """``created`` is False for a repeat of an open report (#567 AC18)."""

    created: bool


class ReportError(Exception):
    """A refused report. ``reason`` is for telemetry and never public."""

    def __init__(self, reason: Reason) -> None:
        super().__init__()
        self.reason = reason


class ReportTargetUnavailableError(ReportError):
    """404 ``report_target_unavailable``."""


class SelfReportError(ReportError):
    """409 ``self_report_not_allowed``."""


class ReportLimitError(ReportError):
    """429 ``rate_limited``."""

    def __init__(self, retry_after_seconds: int) -> None:
        super().__init__(Reason.RATE_LIMITED)
        self.retry_after_seconds = retry_after_seconds


@dataclass(frozen=True)
class _Target:
    fursuit: Fursuit | None
    profile: PlayerProfile | None
    owner_id: int
    snapshot: str
    bio_snapshot: str = ""


def create_report(user: User, data: ReportInput) -> ReportResult:
    """Store one report, or find the open one, and record the outcome."""
    try:
        result = _create_report(user, data)
    except ReportError as error:
        record_outcome(Signal.REPORT_CREATED, Outcome.REJECTED, error.reason)
        raise
    record_outcome(
        Signal.REPORT_CREATED,
        Outcome.SUCCEEDED if result.created else Outcome.ALREADY_PENDING,
        Reason(data.reason.value),
    )
    return result


def record_invalid_report() -> None:
    """Record a request body that the serializer refused."""
    record_outcome(Signal.REPORT_CREATED, Outcome.REJECTED, Reason.REPORT_INVALID)


def _create_report(user: User, data: ReportInput) -> ReportResult:
    if data.reason not in REASONS_BY_TARGET[data.target]:
        raise ReportError(Reason.REPORT_INVALID)
    target = _resolve_target(user, data)
    if target.owner_id == user.pk:
        raise SelfReportError(Reason.SELF_REPORT)
    with transaction.atomic():
        # The reporter lock makes the repeat check, the limit, and the insert
        # one step for this reporter.
        User.objects.select_for_update().get(pk=user.pk)
        open_reports = Report.objects.filter(
            reporter=user, status=ReportStatus.OPEN
        ).filter(
            Q(fursuit=target.fursuit)
            if target.fursuit is not None
            else Q(player_profile=target.profile)
        )
        if open_reports.exists():
            return ReportResult(created=False)
        now = database_now()
        _check_limit(user, now)
        Report.objects.create(
            reporter=user,
            target_type=data.target,
            fursuit=target.fursuit,
            player_profile=target.profile,
            reason=data.reason,
            note=data.note,
            snapshot=target.snapshot,
            bio_snapshot=target.bio_snapshot,
            created_at=now,
        )
    return ReportResult(created=True)


def _resolve_target(user: User, data: ReportInput) -> _Target:
    if data.target == ReportTarget.SUIT:
        return _suit_target(_reported_suit(user, data))
    if data.source == "catch_request_id" and data.source_id is not None:
        return _player_target(_reported_player(user, data.source_id))
    raise ReportError(Reason.REPORT_INVALID)


def _require_requests_gate() -> None:
    """Tag preview and both request lists are off while the gate is off."""
    if not catch_requests_enabled():
        raise ReportTargetUnavailableError(Reason.REQUESTS_UNAVAILABLE)


def _reported_suit(user: User, data: ReportInput) -> Fursuit:
    if data.source == "tag_payload" and data.tag_payload is not None:
        _require_requests_gate()
        # The same checks as catch preview (#567 AC13).
        try:
            return preview_tag(user, payload=data.tag_payload).fursuit
        except TagPreviewSelfCatchError:
            raise SelfReportError(Reason.SELF_REPORT) from None
        except TagPreviewError as error:
            raise ReportTargetUnavailableError(error.reason) from None
    if data.source == "catch_request_id" and data.source_id is not None:
        # The player's sent request list: participation and an open window.
        _require_requests_gate()
        if not is_participation_eligible(user):
            raise ReportTargetUnavailableError(Reason.CALLER_INELIGIBLE)
        request = (
            CatchRequest.objects.filter(
                pk=data.source_id,
                player=user,
                convention__review_deadline_at__gt=database_now(),
            )
            .select_related("fursuit__owner__player_profile")
            .first()
        )
        if request is None:
            raise ReportTargetUnavailableError(Reason.SOURCE_UNKNOWN)
        return _available_suit(request.fursuit)
    if data.source == "catch_id" and data.source_id is not None:
        # Catch history: only the catcher.
        catch = (
            Catch.objects.filter(pk=data.source_id, catcher_user=user)
            .select_related("fursuit__owner__player_profile")
            .first()
        )
        if catch is None:
            raise ReportTargetUnavailableError(Reason.SOURCE_UNKNOWN)
        return _available_suit(catch.fursuit)
    raise ReportError(Reason.REPORT_INVALID)


def _reported_player(user: User, request_id: int) -> PlayerProfile:
    # The owner review list: participation and an open window.
    _require_requests_gate()
    if not is_participation_eligible(user):
        raise ReportTargetUnavailableError(Reason.CALLER_INELIGIBLE)
    request = (
        open_owner_request_rows(user, now=database_now()).filter(pk=request_id).first()
    )
    if request is None:
        raise ReportTargetUnavailableError(Reason.SOURCE_UNKNOWN)
    profile = PlayerProfile.objects.filter(user_id=request.player_id).first()
    # A disabled player is already hidden, so every source refuses it, as the
    # tag source does (#567 AC13).
    if profile is None or not profile.is_enabled:
        raise ReportTargetUnavailableError(Reason.TARGET_INELIGIBLE)
    return profile


def _available_suit(fursuit: Fursuit) -> Fursuit:
    """Refuse a hidden suit, as tag preview does for the tag source."""
    if not is_fursuit_available(fursuit):
        raise ReportTargetUnavailableError(Reason.TARGET_INELIGIBLE)
    return fursuit


def _suit_target(fursuit: Fursuit) -> _Target:
    return _Target(
        fursuit=fursuit,
        profile=None,
        owner_id=fursuit.owner_id,
        snapshot=fursuit.name,
        bio_snapshot=fursuit.bio,
    )


def _player_target(profile: PlayerProfile) -> _Target:
    handle = profile.handle or ""
    display_name = profile.display_name or ""
    snapshot = f"{handle} ({display_name})" if display_name else handle
    return _Target(
        fursuit=None,
        profile=profile,
        owner_id=profile.user_id,
        snapshot=snapshot or "(no handle)",
    )


def _check_limit(user: User, now: datetime.datetime) -> None:
    """Refuse a new report while the reporter's rolling window is full."""
    times = list(
        Report.objects.filter(reporter=user, created_at__gt=now - REPORT_LIMIT_WINDOW)
        .order_by("-created_at")
        .values_list("created_at", flat=True)[:REPORT_LIMIT]
    )
    if len(times) < REPORT_LIMIT:
        return
    until = times[-1] + REPORT_LIMIT_WINDOW
    raise ReportLimitError(max(1, math.ceil((until - now).total_seconds())))


def close_report_as_operator(
    *, report_id: int, resolution: ReportResolution, operator: User
) -> OperatorTransition[Report]:
    """Close one open report. A closed report is no change (``rejected``)."""
    with transaction.atomic():
        report = Report.objects.select_for_update().filter(pk=report_id).first()
        if report is None:
            raise Report.DoesNotExist()
        if report.status != ReportStatus.OPEN:
            return OperatorTransition(value=report, changed=False)
        report.status = ReportStatus.CLOSED
        report.resolution = resolution
        report.closed_at = database_now()
        report.closed_by = operator
        report.save(update_fields=["status", "resolution", "closed_at", "closed_by"])
    return OperatorTransition(value=report, changed=True)


def delete_expired_reports() -> int:
    """Delete reports closed more than the retention period ago (#567 G10)."""
    cutoff = database_now() - CLOSED_REPORT_RETENTION
    deleted, _ = Report.objects.filter(
        status=ReportStatus.CLOSED, closed_at__lt=cutoff
    ).delete()
    return deleted


def delete_account_reports(user: User, *, suit_ids: list[int]) -> None:
    """Delete reports made by *user* and reports about the player or suits."""
    Report.objects.filter(
        Q(reporter=user) | Q(fursuit_id__in=suit_ids) | Q(player_profile__user=user)
    ).delete()
