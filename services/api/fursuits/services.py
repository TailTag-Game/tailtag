"""Owner-safe writes for durable fursuit records.

The media module owns object validation, storage and compensating cleanup.  This
module owns the database reference and the lock ordering needed to keep it
authoritative.
"""

from __future__ import annotations

from collections.abc import Generator
from contextlib import contextmanager

from django.core.files import File
from django.db import connection, transaction
from django.utils import timezone

from accounts.models import User
from fursuits.models import Fursuit
from fursuits.normalization import normalize_fursuit_bio, normalize_fursuit_name
from media import service as media_service
from operator_audit.services import OperatorTransition
from profiles.eligibility import is_participation_eligible
from profiles.models import PlayerProfile

__all__ = [
    "FursuitWriteIneligibleError",
    "create_fursuit",
    "fursuit_advisory_lock_key",
    "get_owned_fursuit",
    "replace_fursuit_photo",
    "require_fursuit_write_eligible",
    "set_fursuit_enabled",
    "update_fursuit",
]


class FursuitWriteIneligibleError(Exception):
    """The owner cannot currently perform a fursuit write."""


def require_fursuit_write_eligible(user: User) -> None:
    """Perform the inexpensive, non-creating eligibility pre-check."""
    if not is_participation_eligible(user):
        raise FursuitWriteIneligibleError()


def get_owned_fursuit(user: User, fursuit_id: int) -> Fursuit:
    """Return only a fursuit owned by ``user`` (including 404 concealment)."""
    return Fursuit.objects.get(pk=fursuit_id, owner=user)


def set_fursuit_enabled(
    *, fursuit_id: int, is_enabled: bool
) -> OperatorTransition[Fursuit]:
    """Set operator-controlled fursuit enablement transactionally."""
    with transaction.atomic():
        fursuit = Fursuit.objects.select_for_update().get(pk=fursuit_id)
        if fursuit.is_enabled == is_enabled:
            return OperatorTransition(value=fursuit, changed=False)
        now = timezone.now()
        if not is_enabled:
            # The fursuit lock precedes activations, credentials, and sessions.
            from conventions.catch_credentials import revoke_for_fursuit_disable
            from conventions.catch_sessions import terminate_for_locked_activations

            activations = revoke_for_fursuit_disable(fursuit, now=now)
            terminate_for_locked_activations(activations, now=now)
        fursuit.is_enabled = is_enabled
        fursuit.save(update_fields=["is_enabled", "updated_at"])
        return OperatorTransition(value=fursuit, changed=True)


def create_fursuit(
    user: User, *, name: str, photo: File[bytes], bio: str = ""
) -> Fursuit:
    """Store a required photo then atomically make its new reference durable."""
    require_fursuit_write_eligible(user)
    normalized_name = normalize_fursuit_name(name)
    normalized_bio = normalize_fursuit_bio(bio)
    created: Fursuit | None = None

    def commit_reference(new_key: str) -> None:
        nonlocal created
        created = _commit_created_fursuit(
            user, normalized_name, normalized_bio, new_key
        )

    media_service.replace_image(
        photo,
        old_key=None,
        commit_reference=commit_reference,
    )
    assert created is not None
    return created


def update_fursuit(
    user: User,
    *,
    fursuit_id: int,
    name: str | None = None,
    bio: str | None = None,
    catch_approval_mode: str | None = None,
) -> Fursuit:
    """Update an owned fursuit name, bio, and approval mode, preserving a no-op exactly.

    The Fursuit row lock orders a mode change against catch request submission,
    so the change applies only to submissions that commit after it (#505 AC4).
    """
    require_fursuit_write_eligible(user)
    normalized_name = None if name is None else normalize_fursuit_name(name)
    normalized_bio = None if bio is None else normalize_fursuit_bio(bio)
    with transaction.atomic():
        _locked_eligible_profile(user)
        owned = _locked_owned_fursuit(user, fursuit_id)
        changed: set[str] = set()
        if normalized_name is not None and owned.name != normalized_name:
            owned.name = normalized_name
            changed.add("name")
        if normalized_bio is not None and owned.bio != normalized_bio:
            owned.bio = normalized_bio
            changed.add("bio")
        if (
            catch_approval_mode is not None
            and owned.catch_approval_mode != catch_approval_mode
        ):
            owned.catch_approval_mode = catch_approval_mode
            changed.add("catch_approval_mode")
        if changed:
            owned.save(update_fields={*changed, "updated_at"})
        return owned


def replace_fursuit_photo(
    user: User, *, fursuit_id: int, photo: File[bytes]
) -> Fursuit:
    """Serialize a full same-fursuit media lifecycle with an advisory lock."""
    require_fursuit_write_eligible(user)
    with _fursuit_photo_operation_lock(fursuit_id):
        current = get_owned_fursuit(user, fursuit_id)
        media_service.replace_image(
            photo,
            old_key=current.photo_key,
            commit_reference=lambda new_key: _commit_replaced_fursuit_photo(
                user, fursuit_id, new_key
            ),
        )
        current.refresh_from_db()
        return current


def fursuit_advisory_lock_key(fursuit_id: int) -> int:
    """Map a positive fursuit identity into the avatar-disjoint negative range."""
    if fursuit_id <= 0:
        raise ValueError("fursuit_id must be positive")
    return -fursuit_id


@contextmanager
def _fursuit_photo_operation_lock(fursuit_id: int) -> Generator[None]:
    """Hold a PostgreSQL advisory lock across upload, commit and cleanup."""
    key = fursuit_advisory_lock_key(fursuit_id)
    with connection.cursor() as cursor:
        cursor.execute("SELECT pg_advisory_lock(%s)", [key])
    try:
        yield
    finally:
        with connection.cursor() as cursor:
            cursor.execute("SELECT pg_advisory_unlock(%s)", [key])


def _commit_created_fursuit(user: User, name: str, bio: str, photo_key: str) -> Fursuit:
    """Commit creation only after the authoritative locked eligibility check."""
    with transaction.atomic():
        _locked_eligible_profile(user)
        return Fursuit.objects.create(
            owner=user, name=name, bio=bio, photo_key=photo_key
        )


def _commit_replaced_fursuit_photo(user: User, fursuit_id: int, photo_key: str) -> None:
    """Commit a replacement reference after locking profile before fursuit."""
    with transaction.atomic():
        _locked_eligible_profile(user)
        fursuit = _locked_owned_fursuit(user, fursuit_id)
        fursuit.photo_key = photo_key
        fursuit.save(update_fields={"photo_key", "updated_at"})


def _locked_eligible_profile(user: User) -> PlayerProfile:
    """Lock an already-complete enabled profile, without creating or repairing it."""
    profile = (
        PlayerProfile.objects.select_for_update()
        .filter(
            user=user,
            onboarding_completed_at__isnull=False,
            handle__isnull=False,
            display_name__isnull=False,
            is_enabled=True,
        )
        .exclude(display_name="")
        .first()
    )
    if profile is None:
        raise FursuitWriteIneligibleError()
    return profile


def _locked_owned_fursuit(user: User, fursuit_id: int) -> Fursuit:
    """Acquire the second row lock only after the profile lock."""
    return Fursuit.objects.select_for_update().get(pk=fursuit_id, owner=user)
