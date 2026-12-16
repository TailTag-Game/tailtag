"""Finish accepted account deletions whose outside steps are left (#559).

Each unfinished record is tried on its own. A failure keeps the record, and the
next sweep tries it again. A sweep can overlap a live request or another sweep,
because every step is safe to repeat.
"""

from __future__ import annotations

from dataclasses import dataclass
from datetime import datetime

from django.core.files.storage import Storage, default_storage
from django.db import Error, close_old_connections

from accounts.clerk_users import (
    AccountDeletionNotConfigured,
    ClerkUserDeleter,
    get_clerk_user_deleter,
)
from accounts.deletion import finish_deletion
from accounts.models import UnfinishedAccountDeletion
from observability.outcomes import Outcome, Reason, Signal, record_outcome


@dataclass(frozen=True)
class SweepResult:
    """Counts from one sweep. It holds no Clerk user ID and no image key."""

    finished: int
    unfinished: int
    oldest_unfinished_at: datetime | None


def sweep_unfinished_deletions(
    *, storage: Storage | None = None, deleter: ClerkUserDeleter | None = None
) -> SweepResult:
    """Try every unfinished record once and record one outcome for each.

    A sweep that cannot read the records raises. It records one failed outcome
    first, so that the failure alert sees it.
    """
    try:
        records = list(
            UnfinishedAccountDeletion.objects.order_by("created_at", "pk").values_list(
                "pk", "created_at"
            )
        )
    except Error:
        record_outcome(
            Signal.ACCOUNT_DELETION_SWEEP, Outcome.FAILED, Reason.DATABASE_UNAVAILABLE
        )
        raise
    if records and deleter is None:
        deleter = _configured_deleter()
    finished = 0
    unfinished: list[datetime] = []
    for pk, created_at in records:
        # One broken connection must not fail every later record.
        close_old_connections()
        reason = _finish(pk, storage=storage or default_storage, deleter=deleter)
        if reason is None:
            finished += 1
            record_outcome(Signal.ACCOUNT_DELETION_SWEEP, Outcome.SUCCEEDED)
        else:
            unfinished.append(created_at)
            record_outcome(Signal.ACCOUNT_DELETION_SWEEP, Outcome.FAILED, reason)
    return SweepResult(
        finished=finished,
        unfinished=len(unfinished),
        oldest_unfinished_at=min(unfinished, default=None),
    )


def _configured_deleter() -> ClerkUserDeleter | None:
    """Without a key, the images can still go. Each record then stays."""
    try:
        return get_clerk_user_deleter()
    except AccountDeletionNotConfigured:
        return None


def _finish(
    pk: int, *, storage: Storage, deleter: ClerkUserDeleter | None
) -> Reason | None:
    try:
        record = UnfinishedAccountDeletion.objects.filter(pk=pk).first()
        if record is None:
            # An overlapping run finished it.
            return None
        return finish_deletion(record, storage=storage, deleter=deleter)
    except Error:
        return Reason.DATABASE_UNAVAILABLE
