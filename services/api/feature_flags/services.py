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
