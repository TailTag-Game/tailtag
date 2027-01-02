"""Delete catch request history after the review deadline (#507).

The reusable TailTag contract, section "Privacy and retention", is the source
of truth. Cleanup deletes every request row, in any state, every block, and every
player event for each convention whose stored review deadline has passed. It never
changes a catch (#507 G3). It also deletes session events that are too old (#687),
and phones that sent no refresh for 60 days (#688).

Each convention runs in its own transaction. A failure leaves that
convention's rows in place, and the next run deletes them. Reads already hide
closed-window rows, so a late or failed run exposes nothing.
"""

from __future__ import annotations

import logging
from collections import Counter
from dataclasses import dataclass, field
from typing import Final

from django.db import transaction
from django.db.models import Count, Exists, OuterRef
from django.utils import timezone

from catches.models import (
    CatchBlock,
    CatchRequest,
    CatchRequestState,
    CleanupRun,
    CleanupRunOutcome,
)
from conventions.models import Convention
from conventions.review_deadline import database_now
from notifications.services import delete_old_phones
from observability.outcomes import Outcome, Reason, Signal, record_outcome
from player_events.models import PlayerEvent
from player_events.services import delete_convention_events, delete_old_session_events
from reports.services import delete_expired_reports

_logger = logging.getLogger(__name__)

# The state of each deleted row, as a cleanup reason. A pending row expired.
_STATE_REASONS: Final = {
    CatchRequestState.PENDING: Reason.EXPIRED,
    CatchRequestState.APPROVED: Reason.APPROVED,
    CatchRequestState.DECLINED: Reason.DECLINED,
    CatchRequestState.WITHDRAWN: Reason.WITHDRAWN,
    CatchRequestState.INVALIDATED: Reason.INVALIDATED,
}


@dataclass
class CleanupResult:
    """Counts from one run. It holds no convention, request, or player ID."""

    deleted_requests: Counter[str] = field(default_factory=Counter[str])
    deleted_blocks: int = 0
    failed_conventions: int = 0
    deleted_reports: int = 0
    reports_failed: bool = False
    deleted_events: int = 0
    session_events_failed: bool = False
    deleted_phones: int = 0
    phones_failed: bool = False

    @property
    def succeeded(self) -> bool:
        return not (
            self.failed_conventions
            or self.reports_failed
            or self.session_events_failed
            or self.phones_failed
        )


def run_cleanup() -> CleanupResult:
    """Clean every closed convention and record one outcome for the run."""
    result = CleanupResult()
    run_id = _start_run_record()
    try:
        for convention_id in _closed_conventions_with_history():
            try:
                requests, blocks, events = _clean_convention(convention_id)
            except Exception as error:  # noqa: BLE001 - one convention never stops the run.
                result.failed_conventions += 1
                # No traceback: an exception message can carry row values.
                _logger.error(
                    "Catch request cleanup failed for one convention.",
                    extra={
                        "event": str(Signal.REQUEST_CLEANUP),
                        "error_type": type(error).__name__,
                    },
                )
                continue
            result.deleted_requests.update(requests)
            result.deleted_blocks += blocks
            result.deleted_events += events
        _clean_reports(result)
        _clean_session_events(result)
        _clean_phones(result)
    except BaseException:
        _finish_run_record(run_id, result, succeeded=False)
        record_outcome(Signal.REQUEST_CLEANUP, Outcome.FAILED)
        raise
    _finish_run_record(run_id, result, succeeded=result.succeeded)
    for state, reason in _STATE_REASONS.items():
        count = result.deleted_requests[state]
        if count:
            record_outcome(Signal.REQUEST_CLEANUP, Outcome.DELETED, reason, count=count)
    record_outcome(
        Signal.REQUEST_CLEANUP,
        Outcome.SUCCEEDED if result.succeeded else Outcome.FAILED,
    )
    return result


def _start_run_record() -> int | None:
    """Store the start of a run for the operator console (#549).

    A failed write never stops the run or changes its signals.
    """
    try:
        return CleanupRun.objects.create(started_at=timezone.now()).pk
    except Exception as error:  # noqa: BLE001 - the record is display-only.
        _log_run_record_failure(error)
        return None


def _finish_run_record(
    run_id: int | None, result: CleanupResult, *, succeeded: bool
) -> None:
    """Store the end of a run. A failed write never changes the run."""
    if run_id is None:
        return
    try:
        CleanupRun.objects.filter(pk=run_id).update(
            finished_at=timezone.now(),
            outcome=(
                CleanupRunOutcome.SUCCEEDED if succeeded else CleanupRunOutcome.FAILED
            ),
            deleted_requests=sum(result.deleted_requests.values()),
            deleted_blocks=result.deleted_blocks,
            failed_conventions=result.failed_conventions,
            deleted_reports=result.deleted_reports,
        )
    except Exception as error:  # noqa: BLE001 - the record is display-only.
        _log_run_record_failure(error)


def _clean_reports(result: CleanupResult) -> None:
    """Delete closed reports past retention (#567 G10). A failure fails the run."""
    try:
        result.deleted_reports = delete_expired_reports()
    except Exception as error:  # noqa: BLE001 - the next run retries.
        result.reports_failed = True
        # No traceback: an exception message can carry row values.
        _logger.error(
            "Report cleanup failed.",
            extra={
                "event": str(Signal.REQUEST_CLEANUP),
                "error_type": type(error).__name__,
            },
        )


def _clean_session_events(result: CleanupResult) -> None:
    """Delete old session events (#687 E7). A failure fails the run."""
    try:
        result.deleted_events += delete_old_session_events()
    except Exception as error:  # noqa: BLE001 - the next run retries.
        result.session_events_failed = True
        # No traceback: an exception message can carry row values.
        _logger.error(
            "Session event cleanup failed.",
            extra={
                "event": str(Signal.REQUEST_CLEANUP),
                "error_type": type(error).__name__,
            },
        )


def _clean_phones(result: CleanupResult) -> None:
    """Delete old phones (#688 P13). A failure fails the run."""
    try:
        result.deleted_phones = delete_old_phones()
    except Exception as error:  # noqa: BLE001 - the next run retries.
        result.phones_failed = True
        # No traceback: an exception message can carry row values.
        _logger.error(
            "Phone cleanup failed.",
            extra={
                "event": str(Signal.REQUEST_CLEANUP),
                "error_type": type(error).__name__,
            },
        )


def _log_run_record_failure(error: Exception) -> None:
    # No traceback: an exception message can carry row values.
    _logger.warning(
        "Catch request cleanup could not store its run record.",
        extra={
            "event": str(Signal.REQUEST_CLEANUP),
            "error_type": type(error).__name__,
        },
    )


def _closed_conventions_with_history() -> list[int]:
    """Return conventions whose deadline passed and that still hold history.

    A null deadline never matches, so a convention without a zone is skipped. An
    older API image deletes the requests and leaves the events, so events count as
    history too (#687).
    """
    now = database_now()
    return list(
        Convention.objects.filter(review_deadline_at__lte=now)
        .filter(
            Exists(CatchRequest.objects.filter(convention_id=OuterRef("pk")))
            | Exists(CatchBlock.objects.filter(convention_id=OuterRef("pk")))
            | Exists(PlayerEvent.objects.filter(convention_id=OuterRef("pk")))
        )
        .order_by("pk")
        .values_list("pk", flat=True)
    )


def _clean_convention(convention_id: int) -> tuple[dict[str, int], int, int]:
    """Delete one closed convention's requests, blocks, and events in one transaction.

    The Convention lock waits for any request action in flight, because every
    action locks the Convention first. After the lock, no action can write,
    because the window is closed for good.
    """
    with transaction.atomic():
        convention = Convention.objects.select_for_update().get(pk=convention_id)
        deadline = convention.review_deadline_at
        if deadline is None or database_now() < deadline:
            return {}, 0, 0
        blocks, _ = CatchBlock.objects.filter(convention_id=convention_id).delete()
        requests = CatchRequest.objects.filter(convention_id=convention_id)
        counts: dict[str, int] = dict(
            requests.order_by()
            .values_list("state")
            .annotate(rows=Count("pk"))
            .values_list("state", "rows")
        )
        requests.delete()
        return counts, blocks, delete_convention_events(convention_id)
