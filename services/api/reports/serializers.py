"""Request parsing for ``POST /api/reports/`` (#567)."""

from __future__ import annotations

from typing import Final, cast

from rest_framework import serializers

from reports.models import NOTE_MAX_LENGTH, ReportReason, ReportTarget
from reports.services import ReportInput, Source

_SOURCES: Final[tuple[Source, ...]] = ("tag_payload", "catch_request_id", "catch_id")
# The sources that each target takes (#567 AC13).
_ALLOWED: Final = {
    ReportTarget.SUIT: frozenset(_SOURCES),
    ReportTarget.PLAYER: frozenset({"catch_request_id"}),
}


class ReportPayloadSerializer(serializers.Serializer[dict[str, object]]):
    """Exactly one source, a target, a reason, and an optional note."""

    target = serializers.ChoiceField(choices=ReportTarget.choices)
    tag_payload = serializers.CharField(required=False, trim_whitespace=False)
    catch_request_id = serializers.IntegerField(
        required=False, min_value=1, max_value=9_223_372_036_854_775_807
    )
    catch_id = serializers.IntegerField(
        required=False, min_value=1, max_value=9_223_372_036_854_775_807
    )
    reason = serializers.ChoiceField(choices=ReportReason.choices)
    note = serializers.CharField(
        required=False,
        allow_blank=True,
        trim_whitespace=True,
        max_length=NOTE_MAX_LENGTH,
    )

    def validate(self, attrs: dict[str, object]) -> dict[str, object]:
        unknown = set(self.initial_data) - set(self.fields)  # pyright: ignore[reportUnknownArgumentType]
        if unknown:
            raise serializers.ValidationError("Unknown field.")
        sources = [source for source in _SOURCES if source in attrs]
        target = ReportTarget(cast(str, attrs["target"]))
        if len(sources) != 1 or sources[0] not in _ALLOWED[target]:
            raise serializers.ValidationError("Send exactly one allowed source.")
        return attrs

    def to_input(self) -> ReportInput:
        data = self.validated_data
        source = next(source for source in _SOURCES if source in data)
        tag_payload = data.get("tag_payload")
        source_id = data.get(source) if source != "tag_payload" else None
        return ReportInput(
            target=ReportTarget(cast(str, data["target"])),
            source=source,
            tag_payload=cast(str, tag_payload) if tag_payload is not None else None,
            source_id=cast(int, source_id) if source_id is not None else None,
            reason=ReportReason(cast(str, data["reason"])),
            note=cast(str, data.get("note", "")),
        )
