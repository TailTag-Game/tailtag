"""Domain outcome telemetry: the bounded taxonomy and the one recorder.

Every domain outcome is one INFO log line and one Sentry count of 1, both named by
the signal and carrying only the bounded outcome and reason values below. Values are
add-only: dashboards and alerts depend on them. See
`docs/architecture/backend/observability.md`.
"""

from __future__ import annotations

import logging
from enum import StrEnum

import sentry_sdk

_logger = logging.getLogger(__name__)


class Signal(StrEnum):
    CATCH_CONFIRMATION = "tailtag.catches.confirmation"
    CREDENTIAL_RESOLUTION = "tailtag.conventions.credential_resolution"
    CATCH_SESSION = "tailtag.conventions.catch_session"
    AUTHENTICATION_VERIFICATION = "tailtag.authentication.verification"
    REQUEST_CLEANUP = "tailtag.catches.request_cleanup"
    REQUEST_DECISION = "tailtag.catches.request_decision"
    ACCOUNT_DELETION = "tailtag.accounts.deletion"
    ACCOUNT_DELETION_SWEEP = "tailtag.accounts.deletion_sweep"
    APPLE_REVOCATION = "tailtag.accounts.apple_revocation"
    REPORT_CREATED = "tailtag.reports.created"
    NOTIFICATION_ALERT = "tailtag.notifications.alert"


class Outcome(StrEnum):
    CREATED = "created"
    ALREADY_CAUGHT = "already_caught"
    PENDING = "pending"
    ALREADY_PENDING = "already_pending"
    REJECTED = "rejected"
    RESOLVED = "resolved"
    STARTED = "started"
    START_REJECTED = "start_rejected"
    ENDED = "ended"
    # Catch request cleanup runs (#507).
    SUCCEEDED = "succeeded"
    FAILED = "failed"
    DELETED = "deleted"
    # Catch request state changes (#508).
    APPROVED = "approved"
    DECLINED = "declined"
    DECLINE_UNDONE = "decline_undone"
    RESTORED = "restored"
    WITHDRAWN = "withdrawn"
    INVALIDATED = "invalidated"
    # Notification alerts (#689). A failed alert uses `failed` above.
    SENT = "sent"
    SKIPPED = "skipped"


class Reason(StrEnum):
    # Catch confirmation and credential resolution.
    PAYLOAD_INVALID = "payload_invalid"
    CATCHER_INELIGIBLE = "catcher_ineligible"
    CONVENTION_MISMATCH = "convention_mismatch"
    SELF_CATCH = "self_catch"
    CALLER_INELIGIBLE = "caller_ineligible"
    CONVENTION_UNKNOWN = "convention_unknown"
    # Target reasons, in the order catch confirmation checks them.
    CREDENTIAL_UNKNOWN = "credential_unknown"
    CREDENTIAL_REVOKED = "credential_revoked"
    CONVENTION_NOT_PLAYABLE = "convention_not_playable"
    TARGET_INELIGIBLE = "target_ineligible"
    ACTIVATION_INACTIVE = "activation_inactive"
    SESSION_INACTIVE = "session_inactive"
    SESSION_EXPIRED = "session_expired"
    # Reusable tag preview: the convention has no time zone or a closed window.
    REQUESTS_UNAVAILABLE = "requests_unavailable"
    # Catch request protections (#506). A block shares the neutral target 404.
    BLOCKED = "blocked"
    COOLDOWN_ACTIVE = "cooldown_active"
    RATE_LIMITED = "rate_limited"
    # Catch session start rejections.
    OWNER_INELIGIBLE = "owner_ineligible"
    NOT_ENROLLED = "not_enrolled"
    ACTIVATION_INELIGIBLE = "activation_ineligible"
    # Catch session end reasons (`FursuitCatchSessionEndReason` values).
    OWNER = "owner"
    OPERATOR = "operator"
    ELIGIBILITY_LOST = "eligibility_lost"
    EXPIRED = "expired"
    # Authentication.
    MALFORMED_HEADER = "malformed_header"
    TOKEN_EXPIRED = "token_expired"
    TOKEN_NOT_YET_VALID = "token_not_yet_valid"
    TOKEN_INVALID = "token_invalid"
    CLAIMS_MISSING = "claims_missing"
    VERIFIER_MISCONFIGURED = "verifier_misconfigured"
    USER_RESOLUTION_UNAVAILABLE = "user_resolution_unavailable"
    ACCOUNT_DELETED = "account_deleted"
    OTHER = "other"
    # Catch request cleanup: the state of each deleted row (#507). A pending row
    # counts as `expired`, the session end reason above.
    APPROVED = "approved"
    DECLINED = "declined"
    WITHDRAWN = "withdrawn"
    INVALIDATED = "invalidated"
    # Catch request invalidation causes (#508). An operator invalidation of one
    # request uses `operator` above.
    ACTIVATION_REMOVED = "activation_removed"
    ENROLLMENT_REMOVED = "enrollment_removed"
    CONVENTION_CANCELLED = "convention_cancelled"
    # Account deletion failures and unfinished steps (#555, #559). A blocked
    # account uses `blocked` above, and an unexpected failure uses `other`.
    DELETION_NOT_CONFIGURED = "deletion_not_configured"
    STORAGE_UNAVAILABLE = "storage_unavailable"
    CLERK_UNAVAILABLE = "clerk_unavailable"
    DEADLINE_EXCEEDED = "deadline_exceeded"
    DATABASE_UNAVAILABLE = "database_unavailable"
    # Sign in with Apple revocation (#561). `blocked` and `other` are shared.
    REVOCATION_NOT_CONFIGURED = "revocation_not_configured"
    APPLE_CODE_REJECTED = "apple_code_rejected"
    APPLE_CLIENT_REJECTED = "apple_client_rejected"
    APPLE_UNAVAILABLE = "apple_unavailable"
    # Player reports (#567). A created or repeated report carries its report
    # reason, and a refusal carries why. `other`, `rate_limited`, and the
    # target reasons above are shared.
    INAPPROPRIATE_PHOTO = "inappropriate_photo"
    INAPPROPRIATE_NAME = "inappropriate_name"
    INAPPROPRIATE_BIO = "inappropriate_bio"
    HARASSMENT = "harassment"
    IMPERSONATION = "impersonation"
    UNDER_18 = "under_18"
    REPORT_INVALID = "report_invalid"
    SOURCE_UNKNOWN = "source_unknown"
    SELF_REPORT = "self_report"
    # Skipped notification events (#689).
    TOO_OLD = "too_old"
    SWITCH_OFF = "switch_off"
    SETTING_OFF = "setting_off"
    NO_PHONE = "no_phone"
    RECIPIENT_INELIGIBLE = "recipient_ineligible"
    NOTHING_NEW = "nothing_new"
    # Failed notification alerts (#689).
    PHONE_GONE = "phone_gone"
    REFUSED = "refused"
    UNKNOWN_RESULT = "unknown_result"


def record_outcome(
    signal: Signal, outcome: Outcome, reason: Reason | None = None, *, count: int = 1
) -> None:
    """Write one outcome log line and count it; the only domain outcome emitter.

    ``count`` is 1 for one result. Cleanup records how many rows it deleted in
    one call. Log lines carry ``tailtag_count`` only when it is not 1.
    """
    if count < 1:
        raise ValueError("An outcome count must be positive.")
    extra: dict[str, object] = {"event": str(signal), "tailtag_outcome": str(outcome)}
    attributes = {"tailtag.outcome": str(outcome)}
    if reason is not None:
        extra["tailtag_reason"] = str(reason)
        attributes["tailtag.reason"] = str(reason)
    if count != 1:
        extra["tailtag_count"] = count
    _logger.info("Domain outcome recorded", extra=extra)
    sentry_sdk.metrics.count(str(signal), count, attributes=attributes)
