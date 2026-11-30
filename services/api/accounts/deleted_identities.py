"""Tombstones for deleted accounts, keyed by a digest of the Clerk subject (#555)."""

from __future__ import annotations

import hashlib

from accounts.models import DeletedClerkIdentity


def subject_digest(clerk_user_id: str) -> str:
    """Return the lowercase hex SHA-256 digest of a Clerk user ID.

    Clerk IDs are random, and the digest only has to match an exact subject, so
    no salt is used.
    """
    return hashlib.sha256(clerk_user_id.encode()).hexdigest()


def is_deleted_subject(clerk_user_id: str) -> bool:
    """Return whether a deleted account used this Clerk subject."""
    return DeletedClerkIdentity.objects.filter(
        subject_digest=subject_digest(clerk_user_id)
    ).exists()


def record_deleted_subject(clerk_user_id: str) -> None:
    """Store the tombstone for a Clerk subject. A repeat call changes nothing."""
    DeletedClerkIdentity.objects.get_or_create(
        subject_digest=subject_digest(clerk_user_id)
    )
