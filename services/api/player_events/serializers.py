"""Request parsing for ``POST /api/events/read/`` (#687)."""

from __future__ import annotations

from rest_framework import serializers

from player_events.models import PlayerEventKind


class EventReadSerializer(serializers.Serializer[dict[str, object]]):
    """Exactly one field, the kind."""

    kind = serializers.ChoiceField(choices=PlayerEventKind.choices)

    def validate(self, attrs: dict[str, object]) -> dict[str, object]:
        unknown = set(self.initial_data) - set(self.fields)  # pyright: ignore[reportUnknownArgumentType]
        if unknown:
            raise serializers.ValidationError("Unknown field.")
        return attrs
