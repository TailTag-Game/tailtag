"""Profile-state acquisition and persistence seams."""

from __future__ import annotations

from collections.abc import Generator, Iterator
from contextlib import contextmanager
from datetime import datetime, timedelta
from typing import Final, Literal, cast

import psycopg
from django.core.files import File
from django.db import IntegrityError, connection, transaction
from django.utils import timezone

from accounts.models import User
from media import service as media_service
from operator_audit.services import OperatorTransition
from profiles.models import PlayerProfile
from profiles.normalization import (
    ProfileValueError,
    normalize_display_name,
    normalize_handle,
)
from profiles.terms import (
    CURRENT_TERMS_VERSION,
    TermsAcceptanceRequiredError,
    terms_acceptance_required,
    terms_gate_enabled,
)

HANDLE_UNIQUE_CONSTRAINT: Final[str] = "profiles_player_profile_handle_unique"
HANDLE_CHANGE_COOLDOWN: Final[timedelta] = timedelta(days=30)

__all__ = [
    "HANDLE_CHANGE_COOLDOWN",
    "DuplicateHandleError",
    "HandleCooldownError",
    "ProfileDisabledError",
    "ProfileIncompleteError",
    "ProfileValueError",
    "TermsAcceptanceRequiredError",
    "TermsVersionError",
    "accept_terms",
    "get_or_create_profile",
    "handle_change_available_at",
    "patch_text_profile",
    "put_text_profile",
    "remove_profile_avatar",
    "replace_profile_avatar",
    "set_profile_enabled",
]


class DuplicateHandleError(Exception):
    """The requested normalized handle is already owned."""


class HandleCooldownError(Exception):
    """The player must wait before changing their handle again."""

    def __init__(self, *, available_at: datetime) -> None:
        super().__init__("Handle cooldown active.")
        self.available_at = available_at


class ProfileDisabledError(Exception):
    """The profile is disabled for product mutations."""


class ProfileIncompleteError(Exception):
    """The requested operation requires completed onboarding."""


class TermsVersionError(Exception):
    """The terms version is missing while the gate is on, or is not current."""

    def __init__(self, code: Literal["required", "outdated"]) -> None:
        super().__init__("Terms version not accepted.")
        self.code = code


def get_or_create_profile(user: User) -> PlayerProfile:
    """Idempotently materialize profile state for a profile-surface caller."""
    profile, _ = PlayerProfile.objects.get_or_create(user=user)
    return profile


def set_profile_enabled(
    *, profile_id: int, is_enabled: bool
) -> OperatorTransition[PlayerProfile]:
    """Set operator-controlled eligibility and end live sessions on disable."""
    with transaction.atomic():
        profile = PlayerProfile.objects.select_for_update().get(pk=profile_id)
        if profile.is_enabled == is_enabled:
            return OperatorTransition(value=profile, changed=False)
        now = timezone.now()
        if not is_enabled:
            # The profile lock is the first member of the shared lifecycle order.
            from conventions.catch_credentials import revoke_for_profile_disable
            from conventions.catch_sessions import terminate_for_locked_activations

            activations = revoke_for_profile_disable(profile, now=now)
            terminate_for_locked_activations(activations, now=now)
        profile.is_enabled = is_enabled
        profile.save(update_fields=["is_enabled"])
        return OperatorTransition(value=profile, changed=True)


def handle_change_available_at(
    profile: PlayerProfile, *, now: datetime | None = None
) -> datetime | None:
    """Return when the handle can change next, or None when allowed now."""
    if profile.handle_changed_at is None:
        return None
    available_at = profile.handle_changed_at + HANDLE_CHANGE_COOLDOWN
    current_time = _database_now() if now is None else now
    return available_at if current_time < available_at else None


def put_text_profile(
    user: User,
    *,
    handle: str,
    display_name: str,
    terms_version: int | None = None,
) -> PlayerProfile:
    """Create or fully replace the enabled user's normalized text profile.

    A current ``terms_version`` records terms acceptance in the same
    transaction. While the terms gate is on, onboarding needs it (#567 AC3).
    While the gate is off, a prior version from an older app build still
    completes onboarding and stores that version so it stays distinct from
    the current terms.
    """
    normalized_handle = normalize_handle(handle)
    normalized_display_name = normalize_display_name(display_name)

    with transaction.atomic():
        profile = _locked_profile(user)
        _require_enabled(profile)
        is_onboarding = profile.onboarding_completed_at is None
        accepted_version = _put_terms_version(terms_version)
        if accepted_version != CURRENT_TERMS_VERSION:
            if not is_onboarding:
                _require_terms_accepted(profile)
            elif terms_gate_enabled():
                raise TermsVersionError(
                    "required" if terms_version is None else "outdated"
                )
        handle_changing = not is_onboarding and profile.handle != normalized_handle
        now: datetime | None = None
        if handle_changing:
            now = _database_now()
            _require_handle_change_allowed(profile, now=now)
        if is_onboarding or handle_changing:
            _raise_if_handle_taken(user, normalized_handle)

        profile.handle = normalized_handle
        profile.display_name = normalized_display_name
        update_fields: list[str] = ["handle", "display_name"]
        if is_onboarding:
            profile.onboarding_completed_at = _database_now()
            update_fields.append("onboarding_completed_at")
        elif handle_changing:
            assert now is not None
            profile.handle_changed_at = now
            update_fields.append("handle_changed_at")
        if accepted_version is not None and (
            profile.terms_version is None or profile.terms_version < accepted_version
        ):
            _record_terms_acceptance(profile, version=accepted_version)
            update_fields.extend(("terms_accepted_at", "terms_version"))
        _save_text_profile(profile, update_fields)
    return profile


def patch_text_profile(
    user: User, *, handle: str | None = None, display_name: str | None = None
) -> PlayerProfile:
    """Partially update a completed enabled user's normalized text profile."""
    if handle is None and display_name is None:
        raise ProfileValueError("handle", "required", "Provide a profile field.")

    with transaction.atomic():
        profile = _locked_profile(user)
        _require_enabled(profile)
        if (
            profile.onboarding_completed_at is None
            or profile.handle is None
            or profile.display_name is None
        ):
            raise ProfileIncompleteError()
        _require_terms_accepted(profile)

        normalized_handle = normalize_handle(
            profile.handle if handle is None else handle
        )
        normalized_display_name = normalize_display_name(
            profile.display_name if display_name is None else display_name
        )
        handle_changing = profile.handle != normalized_handle
        now: datetime | None = None
        if handle_changing:
            now = _database_now()
            _require_handle_change_allowed(profile, now=now)
            _raise_if_handle_taken(user, normalized_handle)

        update_fields: list[str] = []
        if handle_changing:
            assert now is not None
            profile.handle = normalized_handle
            profile.handle_changed_at = now
            update_fields.extend(("handle", "handle_changed_at"))
        if profile.display_name != normalized_display_name:
            profile.display_name = normalized_display_name
            update_fields.append("display_name")
        if update_fields:
            _save_text_profile(profile, update_fields)
    return profile


def accept_terms(user: User, *, terms_version: int) -> PlayerProfile:
    """Record that the enabled user accepted the current terms (#567 AC4).

    A repeat keeps the first acceptance time.
    """
    with transaction.atomic():
        profile = _locked_profile(user)
        _require_enabled(profile)
        if not _accepting_terms(terms_version):
            raise TermsVersionError("required")
        if terms_acceptance_required(profile):
            _record_terms_acceptance(profile)
            profile.save(update_fields=["terms_accepted_at", "terms_version"])
    return profile


def replace_profile_avatar(user: User, *, upload: File[bytes]) -> PlayerProfile:
    """Replace the enabled user's optional avatar using the media lifecycle seam."""
    with _avatar_operation_lock(user) as profile:
        _require_enabled(profile)
        if profile.onboarding_complete:
            _require_terms_accepted(profile)
        media_service.replace_image(
            upload,
            old_key=profile.avatar_key,
            commit_reference=lambda new_key: _commit_avatar_reference(user, new_key),
        )
        profile.refresh_from_db()
        return profile


def remove_profile_avatar(user: User) -> None:
    """Remove the enabled user's optional avatar using the media lifecycle seam."""
    with _avatar_operation_lock(user) as profile:
        _require_enabled(profile)
        media_service.remove_optional_image(
            old_key=profile.avatar_key,
            commit_removal=lambda: _commit_avatar_removal(user),
        )


@contextmanager
def _avatar_operation_lock(user: User) -> Generator[PlayerProfile]:
    """Serialize one player's media lifecycle across PostgreSQL processes."""
    with connection.cursor() as cursor:
        cursor.execute("SELECT pg_advisory_lock(%s)", [user.pk])
    try:
        yield get_or_create_profile(user)
    finally:
        with connection.cursor() as cursor:
            cursor.execute("SELECT pg_advisory_unlock(%s)", [user.pk])


def _commit_avatar_reference(user: User, new_key: str) -> None:
    """Durably save an avatar key after checking enabled state under a row lock."""
    with transaction.atomic():
        profile = PlayerProfile.objects.select_for_update().get(user=user)
        _require_enabled(profile)
        profile.avatar_key = new_key
        profile.save(update_fields={"avatar_key"})


def _commit_avatar_removal(user: User) -> None:
    """Durably clear an avatar key after checking enabled state under a row lock."""
    with transaction.atomic():
        profile = PlayerProfile.objects.select_for_update().get(user=user)
        _require_enabled(profile)
        profile.avatar_key = None
        profile.save(update_fields={"avatar_key"})


def _locked_profile(user: User) -> PlayerProfile:
    get_or_create_profile(user)
    return PlayerProfile.objects.select_for_update().get(user=user)


def _database_now() -> datetime:
    """Return the PostgreSQL clock after taking row locks."""
    with connection.cursor() as cursor:
        cursor.execute("SELECT clock_timestamp()")
        row = cursor.fetchone()
    assert row is not None
    return cast(datetime, row[0])


def _require_handle_change_allowed(profile: PlayerProfile, *, now: datetime) -> None:
    available_at = handle_change_available_at(profile, now=now)
    if available_at is not None:
        raise HandleCooldownError(available_at=available_at)


def _require_enabled(profile: PlayerProfile) -> None:
    if not profile.is_enabled:
        raise ProfileDisabledError()


def _put_terms_version(terms_version: int | None) -> int | None:
    """Validate a terms version sent with PUT /api/profile/."""
    if terms_version is None:
        return None
    if terms_version < 1 or terms_version > CURRENT_TERMS_VERSION:
        raise TermsVersionError("outdated")
    if terms_version < CURRENT_TERMS_VERSION and terms_gate_enabled():
        raise TermsVersionError("outdated")
    return terms_version


def _accepting_terms(terms_version: int | None) -> bool:
    """Return whether a supplied version accepts the current terms."""
    if terms_version is None:
        return False
    if terms_version != CURRENT_TERMS_VERSION:
        raise TermsVersionError("outdated")
    return True


def _require_terms_accepted(profile: PlayerProfile) -> None:
    if terms_acceptance_required(profile) and terms_gate_enabled():
        raise TermsAcceptanceRequiredError()


def _record_terms_acceptance(
    profile: PlayerProfile, *, version: int = CURRENT_TERMS_VERSION
) -> None:
    profile.terms_accepted_at = _database_now()
    profile.terms_version = version


def _raise_if_handle_taken(user: User, handle: str) -> None:
    if PlayerProfile.objects.exclude(user=user).filter(handle=handle).exists():
        raise DuplicateHandleError()


def _save_text_profile(profile: PlayerProfile, update_fields: list[str]) -> None:
    try:
        with transaction.atomic():
            profile.save(update_fields=update_fields)
    except IntegrityError as error:
        if _is_handle_unique_violation(error):
            raise DuplicateHandleError() from None
        raise


def _is_handle_unique_violation(error: IntegrityError) -> bool:
    """Recognize only the exact structured PostgreSQL handle conflict."""
    driver_error = _psycopg_error_in_chain(error)
    return (
        driver_error is not None
        and driver_error.diag.sqlstate == "23505"
        and driver_error.diag.constraint_name == HANDLE_UNIQUE_CONSTRAINT
    )


def _psycopg_error_in_chain(error: BaseException) -> psycopg.Error | None:
    for cause in _cause_chain(error):
        if isinstance(cause, psycopg.Error):
            return cause
    return None


def _cause_chain(error: BaseException) -> Iterator[BaseException]:
    """Yield explicit exception causes without inspecting their messages."""
    current: BaseException | None = error
    seen: set[int] = set()
    while current is not None and id(current) not in seen:
        seen.add(id(current))
        yield current
        current = current.__cause__
