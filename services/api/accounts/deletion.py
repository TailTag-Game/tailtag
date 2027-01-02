"""Delete one player account: TailTag rows, the Clerk user, and stored images (#555).

Postgres, R2, and Clerk share no transaction. The deletion commit comes first: one
transaction deletes the rows, writes the tombstone, and saves an unfinished record
(#559). A failure before that commit changes nothing. After it, the deletion is
accepted and cannot be undone.

The outside steps then delete the Clerk user and the images, and remove the record.
A step that fails, or a process that dies, leaves the record. The daily sweep in
``accounts.deletion_sweep`` finishes it. Every outside step is safe to repeat: a
missing image and a Clerk 404 both count as already deleted.
"""

from __future__ import annotations

import logging
import time
from collections.abc import Callable
from dataclasses import dataclass
from enum import StrEnum
from typing import Final

from django.core.files.storage import Storage, default_storage
from django.db import Error, transaction
from django.db.models import Q

from accounts.clerk_users import (
    CLERK_DELETE_MAX_SECONDS,
    AccountDeletionNotConfigured,
    ClerkUserDeleter,
    ClerkUserDeletionFailed,
    get_clerk_user_deleter,
)
from accounts.deleted_identities import is_deleted_subject, record_deleted_subject
from accounts.models import UnfinishedAccountDeletion, User
from catches.models import Catch, CatchBlock, CatchRequest
from conventions.models import (
    FursuitActivation,
    FursuitCatchCredential,
    FursuitCatchSession,
)
from fursuits.models import Fursuit, FursuitTag
from notifications.services import delete_player_notifications
from observability.outcomes import Outcome, Reason, Signal, record_outcome
from operator_audit.models import OperatorAuditEvent
from player_events.services import delete_account_events
from profiles.models import PlayerProfile
from rehearsal.models import StagingResetIdentity
from reports.services import delete_account_reports

_LOGGER = logging.getLogger(__name__)

# Gunicorn sync workers stop after 30 s. A request starts no outside step that can
# run past this many seconds, and leaves the rest to the sweep.
OUTSIDE_STEPS_SECONDS: Final = 28.0
# One R2 delete: two attempts of 2 s connect and 5 s read, plus the retry delay of
# up to 1 s (see ``media.storage``).
IMAGE_DELETE_MAX_SECONDS: Final = 15.0


class AccountDeletionResult(StrEnum):
    DELETED = "deleted"
    # The rows are gone for good. The sweep finishes the outside steps.
    UNFINISHED = "unfinished"
    ALREADY_DELETED = "already_deleted"


@dataclass(frozen=True)
class AccountDeletion:
    """An accepted deletion. ``unfinished_reason`` says which step is left."""

    result: AccountDeletionResult
    unfinished_reason: Reason | None = None


class AccountNotFound(Exception):
    """No TailTag account and no tombstone exist for the Clerk user ID."""


class AccountDeletionBlocked(Exception):
    """Operator or rehearsal records protect this account. Nothing changed."""


class AccountDeletionUnavailable(Exception):
    """No outside step ran, and a retry is safe.

    Nothing was committed either, with one exception. If the connection breaks
    during the commit, the server cannot know whether the commit succeeded.
    """

    def __init__(self, reason: Reason) -> None:
        super().__init__(str(reason))
        self.reason = reason


def delete_account(
    clerk_user_id: str,
    *,
    storage: Storage | None = None,
    deleter: ClerkUserDeleter | None = None,
    monotonic: Callable[[], float] = time.monotonic,
) -> AccountDeletion:
    """Delete the account of one Clerk user. A repeat call is safe.

    A repeat call for a deleted account finishes the steps that are left.
    """
    started = monotonic()
    try:
        # Check the key first: without it, the deletion could not finish.
        deleter = deleter or get_clerk_user_deleter()
        record = _commit_deletion(clerk_user_id)
    except AccountDeletionBlocked:
        record_outcome(Signal.ACCOUNT_DELETION, Outcome.REJECTED, Reason.BLOCKED)
        raise
    except AccountNotFound:
        raise
    except Exception as error:  # noqa: BLE001 - every rollback maps to one bounded 503.
        reason = _rollback_reason(error)
        record_outcome(Signal.ACCOUNT_DELETION, Outcome.FAILED, reason)
        raise AccountDeletionUnavailable(reason) from None
    if record is None:
        return AccountDeletion(AccountDeletionResult.ALREADY_DELETED)

    def has_time(seconds: float) -> bool:
        return monotonic() - started + seconds <= OUTSIDE_STEPS_SECONDS

    reason = finish_deletion(
        record,
        storage=storage or default_storage,
        deleter=deleter,
        has_time=has_time,
    )
    if reason is not None:
        record_outcome(Signal.ACCOUNT_DELETION, Outcome.PENDING, reason)
        return AccountDeletion(AccountDeletionResult.UNFINISHED, reason)
    record_outcome(Signal.ACCOUNT_DELETION, Outcome.SUCCEEDED)
    return AccountDeletion(AccountDeletionResult.DELETED)


def finish_deletion(
    record: UnfinishedAccountDeletion,
    *,
    storage: Storage,
    deleter: ClerkUserDeleter | None,
    has_time: Callable[[float], bool] = lambda _seconds: True,
) -> Reason | None:
    """Run the outside steps of one accepted deletion and remove its record.

    Returns None when everything is gone, or the reason of the first step that is
    left. It never raises: the deletion is already accepted. One failed step does
    not stop the others. ``has_time`` says whether a step of that length can start.
    """
    reasons = [_delete_clerk_user(record.clerk_user_id, deleter, has_time)]
    reasons += [_delete_image(key, storage, has_time) for key in record.image_keys]
    for reason in reasons:
        if reason is not None:
            return reason
    try:
        # An overlapping run can remove the row first. That is not a failure.
        UnfinishedAccountDeletion.objects.filter(pk=record.pk).delete()
    except Error:
        return Reason.DATABASE_UNAVAILABLE
    return None


def _delete_clerk_user(
    clerk_user_id: str,
    deleter: ClerkUserDeleter | None,
    has_time: Callable[[float], bool],
) -> Reason | None:
    if deleter is None:
        return Reason.DELETION_NOT_CONFIGURED
    if not has_time(CLERK_DELETE_MAX_SECONDS):
        return Reason.DEADLINE_EXCEEDED
    try:
        deleter.delete(clerk_user_id)
    except ClerkUserDeletionFailed:
        return Reason.CLERK_UNAVAILABLE
    except Exception as error:  # noqa: BLE001 - an accepted deletion never fails here.
        _log_unexpected(error)
        return Reason.OTHER
    return None


def _delete_image(
    key: str, storage: Storage, has_time: Callable[[float], bool]
) -> Reason | None:
    if not has_time(IMAGE_DELETE_MAX_SECONDS):
        return Reason.DEADLINE_EXCEEDED
    try:
        storage.delete(key)
    except Exception:  # noqa: BLE001 - the storage backend records its own failure.
        return Reason.STORAGE_UNAVAILABLE
    return None


def _rollback_reason(error: Exception) -> Reason:
    if isinstance(error, AccountDeletionNotConfigured):
        return Reason.DELETION_NOT_CONFIGURED
    if isinstance(error, Error):
        # Covers lost connections, deadlocks, and late constraint failures.
        return Reason.DATABASE_UNAVAILABLE
    _log_unexpected(error)
    return Reason.OTHER


def _log_unexpected(error: Exception) -> None:
    # No traceback: an exception message can carry row values.
    _LOGGER.error(
        "Unexpected account deletion failure.",
        extra={"error_type": type(error).__name__},
    )


class _ProfileAppeared(Exception):
    """A profile was created after the deletion looked for one to lock."""


def _commit_deletion(clerk_user_id: str) -> UnfinishedAccountDeletion | None:
    """Delete the rows and save what is left to do, in one transaction.

    Returns the unfinished record, or None when nothing is left to do.
    """
    while True:
        try:
            return _commit_deletion_once(clerk_user_id)
        except _ProfileAppeared:
            # The next pass finds the committed profile and locks it first.
            continue


def _commit_deletion_once(clerk_user_id: str) -> UnfinishedAccountDeletion | None:
    """Run one deletion transaction.

    ``durable`` makes sure that the commit happened before any outside step starts.
    Foreign keys are deferred, so a row that a concurrent request added fails the
    commit.

    The profile lock comes before the user lock (#663). An action that adds a
    catch, request, block, enrollment, or suit locks the player's profile first and
    needs the user row at commit, for the foreign key check. The other order makes
    a deadlock with that action.
    """
    with transaction.atomic(durable=True):
        # Only the profile row: the join must not lock the user row here.
        profile = (
            PlayerProfile.objects.select_for_update(of=("self",))
            .filter(user__clerk_user_id=clerk_user_id)
            .first()
        )
        user = (
            User.objects.select_for_update().filter(clerk_user_id=clerk_user_id).first()
        )
        if user is None:
            if not is_deleted_subject(clerk_user_id):
                raise AccountNotFound()
            return UnfinishedAccountDeletion.objects.filter(
                clerk_user_id=clerk_user_id
            ).first()
        if is_deletion_blocked(user):
            raise AccountDeletionBlocked()
        # The user lock stops a new profile, so this answer stays true.
        if profile is None and PlayerProfile.objects.filter(user=user).exists():
            raise _ProfileAppeared()

        # An avatar replacement commits its new key under the profile lock. One
        # that commits first is read here. One that commits later finds no profile
        # and removes its own new object.
        avatar_key = None if profile is None else profile.avatar_key
        image_keys = _delete_rows(user, avatar_key=avatar_key)
        record_deleted_subject(clerk_user_id)
        return UnfinishedAccountDeletion.objects.create(
            clerk_user_id=clerk_user_id, image_keys=image_keys
        )


def is_deletion_blocked(user: User) -> bool:
    """Whether operator or rehearsal records protect the account (#555 G6)."""
    if user.is_staff:
        return True
    if OperatorAuditEvent.objects.filter(actor=user).exists():
        return True
    return StagingResetIdentity.objects.filter(Q(owner=user) | Q(catcher=user)).exists()


def _delete_rows(user: User, *, avatar_key: str | None) -> list[str]:
    """Delete every row that the account owns and return its image keys.

    Rows of other players that point at the account's suits go too: their
    catches, requests, blocks, and events of those suits (#555 G4, G5, #687). The
    caller holds the profile and user locks.
    """
    # Plain FOR UPDATE, not FOR NO KEY UPDATE: it stops a new session,
    # credential, or request that references these rows during the purge.
    # Suit photo keys are read from these locked rows.
    suits = list(Fursuit.objects.select_for_update().filter(owner=user))
    suit_ids = [suit.pk for suit in suits]
    activation_ids = list(
        FursuitActivation.objects.select_for_update()
        .filter(fursuit_id__in=suit_ids)
        .values_list("pk", flat=True)
    )

    image_keys = [suit.photo_key for suit in suits]
    if avatar_key is not None:
        image_keys.append(avatar_key)

    # Reports made by the player and about the player or the suits (#567 G11).
    delete_account_reports(user, suit_ids=suit_ids)
    touches_account = Q(fursuit_id__in=suit_ids)
    for queryset in (
        Catch.objects.filter(touches_account | Q(catcher_user=user)),
        CatchRequest.objects.filter(touches_account | Q(player=user)),
        CatchBlock.objects.filter(touches_account | Q(player=user)),
    ):
        queryset.delete()
    # After the catches, which is the lock order of an operator's catch removal.
    delete_account_events(user, suit_ids=suit_ids)
    delete_player_notifications([user.pk])
    FursuitCatchCredential.objects.filter(activation_id__in=activation_ids).delete()
    FursuitCatchSession.objects.filter(activation_id__in=activation_ids).delete()
    FursuitActivation.objects.filter(pk__in=activation_ids).delete()
    FursuitTag.objects.filter(fursuit_id__in=suit_ids).delete()
    Fursuit.objects.filter(pk__in=suit_ids).delete()
    # CASCADE removes the profile, convention enrollments, and admin log rows.
    user.delete()
    return image_keys
