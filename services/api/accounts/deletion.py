"""Delete one player account: TailTag rows, stored images, and the Clerk user (#555).

Postgres, R2, and Clerk share no transaction. The purge keeps one database
transaction open, writes the tombstone, deletes the images, calls Clerk last, and
then commits. Any failure before the commit rolls the rows back, so the account
stays usable, and a later run finishes the job: a missing image and a Clerk 404
both count as already deleted.

If the commit fails after Clerk deleted the user, the rows come back but nobody
can sign in. ``delete_player_account`` runs the purge again for that case.
"""

from __future__ import annotations

import logging
import time
from collections.abc import Callable
from enum import StrEnum
from typing import Final

from django.core.files.storage import Storage, default_storage
from django.db import DatabaseError, connection, transaction
from django.db.models import Q

from accounts.clerk_users import (
    CLERK_DELETE_MAX_SECONDS,
    AccountDeletionNotConfigured,
    ClerkUserDeleter,
    ClerkUserDeletionFailed,
    get_clerk_user_deleter,
)
from accounts.deleted_identities import is_deleted_subject, record_deleted_subject
from accounts.models import User
from catches.models import Catch, CatchBlock, CatchRequest
from conventions.models import (
    FursuitActivation,
    FursuitCatchCredential,
    FursuitCatchSession,
)
from fursuits.models import Fursuit, FursuitTag
from observability.outcomes import Outcome, Reason, Signal, record_outcome
from operator_audit.models import OperatorAuditEvent
from profiles.models import PlayerProfile
from rehearsal.models import StagingResetIdentity

_LOGGER = logging.getLogger(__name__)

# Gunicorn sync workers stop after 30 s. A worker killed before the Clerk call
# only rolls back. A worker killed after it leaves the AC5a state, so the Clerk
# call (about 8 s, see CLERK_DELETE_MAX_SECONDS) never starts after this many seconds.
DELETION_DEADLINE_SECONDS: Final = 30.0 - CLERK_DELETE_MAX_SECONDS - 2.0


class AccountDeletionResult(StrEnum):
    DELETED = "deleted"
    ALREADY_DELETED = "already_deleted"


class AccountNotFound(Exception):
    """No TailTag account and no tombstone exist for the Clerk user ID."""


class AccountDeletionBlocked(Exception):
    """Operator or rehearsal records protect this account. Nothing changed."""


class AccountDeletionUnavailable(Exception):
    """The purge rolled back its rows, and a retry is safe.

    Images, and in a rare case the Clerk user, can already be gone.
    """

    def __init__(self, reason: Reason) -> None:
        super().__init__(str(reason))
        self.reason = reason


class _Step(StrEnum):
    DATABASE = "database"
    STORAGE = "storage"
    CLERK = "clerk"


def delete_account(
    clerk_user_id: str,
    *,
    storage: Storage | None = None,
    deleter: ClerkUserDeleter | None = None,
    monotonic: Callable[[], float] = time.monotonic,
) -> AccountDeletionResult:
    """Delete the account of one Clerk user. A repeat call is safe."""
    try:
        result = _purge(
            clerk_user_id,
            storage=storage or default_storage,
            deleter=deleter,
            monotonic=monotonic,
        )
    except AccountDeletionBlocked:
        record_outcome(Signal.ACCOUNT_DELETION, Outcome.REJECTED, Reason.BLOCKED)
        raise
    except AccountNotFound:
        raise
    except AccountDeletionUnavailable as error:
        record_outcome(Signal.ACCOUNT_DELETION, Outcome.FAILED, error.reason)
        raise
    if result is AccountDeletionResult.DELETED:
        record_outcome(Signal.ACCOUNT_DELETION, Outcome.SUCCEEDED)
    return result


def _purge(
    clerk_user_id: str,
    *,
    storage: Storage,
    deleter: ClerkUserDeleter | None,
    monotonic: Callable[[], float],
) -> AccountDeletionResult:
    step = _Step.DATABASE
    try:
        if deleter is None:
            deleter = get_clerk_user_deleter()
        with transaction.atomic():
            started = monotonic()
            user = (
                User.objects.select_for_update()
                .filter(clerk_user_id=clerk_user_id)
                .first()
            )
            if user is None:
                if is_deleted_subject(clerk_user_id):
                    return AccountDeletionResult.ALREADY_DELETED
                raise AccountNotFound()
            if _is_blocked(user):
                raise AccountDeletionBlocked()

            image_keys = _delete_rows(user)
            record_deleted_subject(clerk_user_id)
            # Foreign keys are deferred to the commit. Check them now, so a row
            # that a concurrent request added fails before any external call.
            connection.check_constraints()

            step = _Step.STORAGE
            for key in image_keys:
                storage.delete(key)

            step = _Step.CLERK
            if monotonic() - started > DELETION_DEADLINE_SECONDS:
                raise AccountDeletionUnavailable(Reason.DEADLINE_EXCEEDED)
            deleter.delete(clerk_user_id)
    except (AccountDeletionBlocked, AccountNotFound, AccountDeletionUnavailable):
        raise
    except AccountDeletionNotConfigured:
        raise AccountDeletionUnavailable(Reason.DELETION_NOT_CONFIGURED) from None
    except ClerkUserDeletionFailed:
        raise AccountDeletionUnavailable(Reason.CLERK_UNAVAILABLE) from None
    except DatabaseError:
        # Covers lost connections, deadlocks, and late constraint failures,
        # including a failed commit after the Clerk call.
        raise AccountDeletionUnavailable(Reason.DATABASE_UNAVAILABLE) from None
    except Exception as error:  # noqa: BLE001 - every rollback maps to one bounded 503.
        if step is _Step.STORAGE:
            raise AccountDeletionUnavailable(Reason.STORAGE_UNAVAILABLE) from None
        _LOGGER.error(
            "Unexpected account deletion failure.",
            extra={"stage": step, "error_type": type(error).__name__},
        )
        raise AccountDeletionUnavailable(Reason.OTHER) from None
    return AccountDeletionResult.DELETED


def _is_blocked(user: User) -> bool:
    if user.is_staff:
        return True
    if OperatorAuditEvent.objects.filter(actor=user).exists():
        return True
    return StagingResetIdentity.objects.filter(Q(owner=user) | Q(catcher=user)).exists()


def _delete_rows(user: User) -> list[str]:
    """Delete every row that the account owns and return its image keys.

    Rows of other players that point at the account's suits go too: their
    catches, requests, and blocks of those suits (#555 G4, G5).
    """
    # Read the avatar key under the profile row lock. An avatar replacement
    # commits its new key under the same lock, so a replacement that commits
    # first is read here, and one that commits later finds no profile and
    # removes its own new object.
    avatar_key = (
        PlayerProfile.objects.select_for_update()
        .filter(user=user)
        .values_list("avatar_key", flat=True)
        .first()
    )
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

    touches_account = Q(fursuit_id__in=suit_ids)
    for queryset in (
        Catch.objects.filter(touches_account | Q(catcher_user=user)),
        CatchRequest.objects.filter(touches_account | Q(player=user)),
        CatchBlock.objects.filter(touches_account | Q(player=user)),
    ):
        queryset.delete()
    FursuitCatchCredential.objects.filter(activation_id__in=activation_ids).delete()
    FursuitCatchSession.objects.filter(activation_id__in=activation_ids).delete()
    FursuitActivation.objects.filter(pk__in=activation_ids).delete()
    FursuitTag.objects.filter(fursuit_id__in=suit_ids).delete()
    Fursuit.objects.filter(pk__in=suit_ids).delete()
    # CASCADE removes the profile, convention enrollments, and admin log rows.
    user.delete()
    return image_keys
