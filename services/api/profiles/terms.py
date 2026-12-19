"""Terms of use acceptance and the flagged terms gate (#567 G19 to G23).

A player accepts one numbered terms version. The terms gate applies only
while the ``terms_required`` flag is on, so an operator can turn it on after
players have an app build that can accept the terms.
"""

from __future__ import annotations

from typing import Final

from django.db.models import Exists, Q
from rest_framework.exceptions import PermissionDenied

from feature_flags.models import FeatureFlag
from profiles.models import PlayerProfile

CURRENT_TERMS_VERSION: Final[int] = 1
"""The terms version that players must accept. Raise it when the terms change."""

TERMS_REQUIRED_FLAG: Final[str] = "terms_required"

TERMS_ACCEPTANCE_REQUIRED_CODE: Final[str] = "terms_acceptance_required"
TERMS_ACCEPTANCE_REQUIRED_DETAIL: Final[str] = "Accept the current terms of use."


class TermsAcceptanceRequiredError(Exception):
    """The terms gate is on, and the player has not accepted the current terms."""


def terms_acceptance_denied() -> PermissionDenied:
    """Return the HTTP 403 for a write that the terms gate refuses."""
    return PermissionDenied(
        {
            "code": TERMS_ACCEPTANCE_REQUIRED_CODE,
            "detail": TERMS_ACCEPTANCE_REQUIRED_DETAIL,
        }
    )


def terms_gate_enabled() -> bool:
    """Return whether the terms gate is on. A missing flag row reads as off."""
    return FeatureFlag.objects.filter(key=TERMS_REQUIRED_FLAG, enabled=True).exists()


def terms_satisfied() -> Q:
    """Return the profile condition that the terms gate allows, as one query."""
    gate_on = FeatureFlag.objects.filter(key=TERMS_REQUIRED_FLAG, enabled=True)
    return Q(terms_version=CURRENT_TERMS_VERSION) | ~Q(Exists(gate_on))


def terms_acceptance_required(profile: PlayerProfile) -> bool:
    """Return whether the player has not accepted the current terms version."""
    return profile.terms_version != CURRENT_TERMS_VERSION
