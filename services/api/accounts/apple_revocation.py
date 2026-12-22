"""Revoke a player's Sign in with Apple grant before an account deletion (#561).

It changes no TailTag data. The app calls it first and the deletion second, and a
failure here never blocks the deletion.
"""

from __future__ import annotations

import logging

from django.db import Error

from accounts.apple_tokens import (
    AppleClientRejected,
    AppleCodeRejected,
    AppleRevocationNotConfigured,
    AppleTokenRevoker,
    AppleUnavailable,
    get_apple_token_revoker,
)
from accounts.deletion import AccountDeletionBlocked, is_deletion_blocked
from accounts.models import User
from observability.outcomes import Outcome, Reason, Signal, record_outcome

_LOGGER = logging.getLogger(__name__)


class AppleRevocationUnavailable(Exception):
    """The grant was not confirmed as revoked. The player can still delete."""


def revoke_apple_grant(
    user: User, authorization_code: str, *, revoker: AppleTokenRevoker | None = None
) -> None:
    """Revoke the grant of one fresh authorization code and record one outcome.

    A blocked account is refused before any call to Apple, because it cannot
    delete itself afterwards.
    """
    try:
        blocked = is_deletion_blocked(user)
    except Error:
        record_outcome(
            Signal.APPLE_REVOCATION, Outcome.FAILED, Reason.DATABASE_UNAVAILABLE
        )
        raise AppleRevocationUnavailable() from None
    if blocked:
        record_outcome(Signal.APPLE_REVOCATION, Outcome.REJECTED, Reason.BLOCKED)
        raise AccountDeletionBlocked()
    try:
        (revoker or get_apple_token_revoker()).revoke(authorization_code)
    except AppleCodeRejected:
        record_outcome(
            Signal.APPLE_REVOCATION, Outcome.REJECTED, Reason.APPLE_CODE_REJECTED
        )
        raise
    except Exception as error:  # noqa: BLE001 - every other failure is one 503.
        record_outcome(Signal.APPLE_REVOCATION, Outcome.FAILED, _failure_reason(error))
        raise AppleRevocationUnavailable() from None
    record_outcome(Signal.APPLE_REVOCATION, Outcome.SUCCEEDED)


def _failure_reason(error: Exception) -> Reason:
    if isinstance(error, AppleRevocationNotConfigured):
        return Reason.REVOCATION_NOT_CONFIGURED
    if isinstance(error, AppleClientRejected):
        return Reason.APPLE_CLIENT_REJECTED
    if isinstance(error, AppleUnavailable):
        return Reason.APPLE_UNAVAILABLE
    # No traceback: an exception message can carry key or token material.
    _LOGGER.error(
        "Unexpected Apple revocation failure.",
        extra={"error_type": type(error).__name__},
    )
    return Reason.OTHER
