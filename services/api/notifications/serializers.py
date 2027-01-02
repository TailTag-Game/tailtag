"""Request parsing for the notification endpoints (#688).

No error repeats a value, because an installation ID is private data.
"""

from __future__ import annotations

import re
from typing import Any, Final

from rest_framework import serializers

from notifications.models import INSTALLATION_ID_MAX_LENGTH, CatchRequestAlerts

# Google documents no format. A push token has a colon and is longer, so it fails.
INSTALLATION_ID_PATTERN: Final = rf"[A-Za-z0-9_-]{{1,{INSTALLATION_ID_MAX_LENGTH}}}"


class _InstallationIdField(serializers.Field[str, Any, str, Any]):
    def to_internal_value(self, data: Any) -> str:
        if not isinstance(data, str) or not re.fullmatch(INSTALLATION_ID_PATTERN, data):
            raise serializers.ValidationError("Not a valid installation ID.")
        return data


class _SwitchField(serializers.BooleanField):
    """Only true or false. The base field also accepts 1 and "yes"."""

    def to_internal_value(self, data: Any) -> bool:
        if not isinstance(data, bool):
            self.fail("invalid")
        return data


class _ClosedSerializer(serializers.Serializer[dict[str, object]]):
    """Refuse a body with no field or with an unknown field."""

    def validate(self, attrs: dict[str, object]) -> dict[str, object]:
        unknown = set(self.initial_data) - set(self.fields)  # pyright: ignore[reportUnknownArgumentType]
        if unknown or not attrs:
            raise serializers.ValidationError("Unknown or missing field.")
        return attrs


class PhoneSerializer(_ClosedSerializer):
    """Exactly one field, the installation ID."""

    installation_id = _InstallationIdField()


class SettingsChangeSerializer(_ClosedSerializer):
    """One or more settings."""

    catch_requests = serializers.ChoiceField(
        choices=CatchRequestAlerts.choices, required=False
    )
    catch_results = _SwitchField(required=False)
    session_reminders = _SwitchField(required=False)
