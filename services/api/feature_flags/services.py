"""Lock-aware flag changes for the operator console (#549 G3)."""

from __future__ import annotations

from django.db import transaction

from operator_audit.services import OperatorTransition

from .models import FeatureFlag


def set_feature_flag(*, flag_id: int, enabled: bool) -> OperatorTransition[FeatureFlag]:
    """Set one flag. A change to the current value reports no change."""
    with transaction.atomic():
        flag = FeatureFlag.objects.select_for_update().get(pk=flag_id)
        if flag.enabled == enabled:
            return OperatorTransition(value=flag, changed=False)
        flag.enabled = enabled
        flag.save(update_fields=["enabled", "updated_at"])
        return OperatorTransition(value=flag, changed=True)


PUBLIC_FLAGS: tuple[str, ...] = (
    "passkeys_enabled",
    "terms_required",
    "notifications_enabled",
)
"""Flags that anyone may read without sign-in (#548 G2).

A flag joins this list only when its value is safe to show before sign-in.
"""


def public_flag_values() -> dict[str, bool]:
    """Return each public flag. A flag with no stored row reads as off (#548 G4)."""
    stored = dict(
        FeatureFlag.objects.filter(key__in=PUBLIC_FLAGS).values_list("key", "enabled")
    )
    return {key: stored.get(key, False) for key in PUBLIC_FLAGS}
