"""Strict request and response serialization for fursuit APIs."""

from __future__ import annotations

from collections.abc import Mapping
from datetime import UTC
from typing import Any, TypedDict, cast

from drf_spectacular.types import OpenApiTypes
from drf_spectacular.utils import (  # pyright: ignore[reportUnknownVariableType]
    extend_schema_field,  # pyright: ignore[reportUnknownVariableType]
)
from rest_framework import serializers
from rest_framework.exceptions import ErrorDetail

from config.openapi_components import component_ref
from fursuits.models import CatchApprovalMode, Fursuit
from fursuits.normalization import FURSUIT_BIO_MAX_LENGTH
from fursuits.stats import FursuitStats
from media import service as media_service
from media.images import ImageRejectionCode

MEDIA_ERROR_MESSAGES = {
    ImageRejectionCode.FILE_TOO_LARGE: "The photo file is too large.",
    ImageRejectionCode.INVALID_IMAGE: "Upload a valid image.",
    ImageRejectionCode.UNSUPPORTED_FORMAT: "Upload a JPEG, PNG, or static WebP image.",
    ImageRejectionCode.ANIMATED_IMAGE: "Animated photos are not supported.",
    ImageRejectionCode.TOO_MANY_PIXELS: "The photo dimensions are too large.",
}

FURSUIT_RESPONSE_SCHEMA: dict[str, object] = {
    "type": "object",
    "additionalProperties": False,
    "properties": {
        "id": {"type": "integer", "readOnly": True},
        "tailtag_id": {"type": "string", "format": "uuid", "readOnly": True},
        "name": {"type": "string"},
        "bio": {"type": "string"},
        "photo_url": {"type": "string", "format": "uri", "readOnly": True},
        "is_enabled": {"type": "boolean", "readOnly": True},
        "catch_approval_mode": component_ref("CatchApprovalMode"),
    },
    "required": [
        "id",
        "tailtag_id",
        "name",
        "bio",
        "photo_url",
        "is_enabled",
        "catch_approval_mode",
    ],
}

FURSUIT_STATS_LIST_SCHEMA: dict[str, object] = {
    "type": "array",
    "items": component_ref("FursuitStats"),
}

FURSUIT_CREATE_REQUEST_SCHEMA: dict[str, object] = {
    "type": "object",
    "additionalProperties": False,
    "properties": {
        "name": {"type": "string"},
        "bio": {"type": "string", "maxLength": FURSUIT_BIO_MAX_LENGTH},
        "photo": {"type": "string", "format": "binary"},
    },
    "required": ["name", "photo"],
}

FURSUIT_PATCH_REQUEST_SCHEMA: dict[str, object] = {
    "type": "object",
    "additionalProperties": False,
    "description": "Send one or more of name, bio, and catch_approval_mode.",
    "properties": {
        "name": {"type": "string"},
        "bio": {"type": "string", "maxLength": FURSUIT_BIO_MAX_LENGTH},
        "catch_approval_mode": component_ref("CatchApprovalMode"),
    },
    "minProperties": 1,
}

FURSUIT_PHOTO_REQUEST_SCHEMA: dict[str, object] = {
    "type": "object",
    "additionalProperties": False,
    "properties": {"photo": {"type": "string", "format": "binary"}},
    "required": ["photo"],
}


@extend_schema_field(OpenApiTypes.BINARY)
class PhotoUploadField(serializers.FileField):
    """Runtime upload field with its multipart binary schema representation."""


class FursuitCreateSerializer(serializers.Serializer[dict[str, object]]):
    name = serializers.CharField(
        allow_blank=False, allow_null=False, trim_whitespace=False
    )
    bio = serializers.CharField(
        allow_blank=True,
        allow_null=False,
        trim_whitespace=False,
        required=False,
        default="",
    )
    photo = PhotoUploadField(allow_empty_file=False)


_PATCH_FIELDS = frozenset({"name", "bio", "catch_approval_mode"})


class FursuitPatchSerializer(serializers.Serializer[dict[str, str]]):
    name = serializers.CharField(
        allow_blank=False, allow_null=False, trim_whitespace=False, required=False
    )
    bio = serializers.CharField(
        allow_blank=True, allow_null=False, trim_whitespace=False, required=False
    )
    catch_approval_mode = serializers.ChoiceField(
        choices=CatchApprovalMode.choices, required=False
    )

    def to_internal_value(self, data: Any) -> dict[str, str]:
        keys: set[str] = (
            set(cast(Mapping[str, object], data))
            if isinstance(data, Mapping)
            else set()
        )
        if not keys or not keys <= _PATCH_FIELDS:
            raise serializers.ValidationError(
                {
                    "non_field_errors": [
                        ErrorDetail(
                            "Provide one or more of name, bio, and catch_approval_mode.",
                            code="invalid",
                        )
                    ]
                }
            )
        return cast(dict[str, str], super().to_internal_value(data))


class FursuitPhotoSerializer(serializers.Serializer[dict[str, object]]):
    photo = PhotoUploadField(allow_empty_file=False)


class FursuitResponseData(TypedDict):
    id: int
    tailtag_id: str
    name: str
    bio: str
    photo_url: str
    is_enabled: bool
    catch_approval_mode: str


def fursuit_response_data(fursuit: Fursuit) -> FursuitResponseData:
    """Project durable state to the exact player-visible representation."""
    return {
        "id": fursuit.pk,
        "tailtag_id": str(fursuit.tailtag_id),
        "name": fursuit.name,
        "bio": fursuit.bio,
        "photo_url": media_service.read_image_url(fursuit.photo_key),
        "is_enabled": fursuit.is_enabled,
        "catch_approval_mode": fursuit.catch_approval_mode,
    }


class FursuitStatsData(TypedDict):
    fursuit_id: int
    catch_count: int
    session_count: int
    last_session_started_at: str | None


def fursuit_stats_data(stats: FursuitStats) -> FursuitStatsData:
    """Project the numbers of one suit for its owner."""
    last = stats.last_session_started_at
    return {
        "fursuit_id": stats.fursuit_id,
        "catch_count": stats.catch_count,
        "session_count": stats.session_count,
        "last_session_started_at": (
            None
            if last is None
            else last.astimezone(UTC).isoformat().replace("+00:00", "Z")
        ),
    }


_ERROR_CODE_SCHEMA: dict[str, object] = {"type": "string"}

FURSUIT_TAG_RESPONSE_SCHEMA: dict[str, object] = {
    "type": "object",
    "additionalProperties": False,
    "properties": {
        "fursuit_id": {"type": "integer"},
        "state": {"type": "string", "enum": ["current", "revoked"]},
        "tag_version": {"type": "integer", "minimum": 0},
        "payload": {
            "type": "string",
            "nullable": True,
            "description": "The printed tag payload. Null when state is revoked.",
        },
    },
    "required": ["fursuit_id", "state", "tag_version", "payload"],
}

FURSUIT_TAG_REPLACE_REQUEST_SCHEMA: dict[str, object] = {
    "type": "object",
    "additionalProperties": False,
    "properties": {"expected_version": {"type": "integer", "minimum": 0}},
    "required": ["expected_version"],
}

FURSUIT_TAG_REPLACE_VALIDATION_ERROR_SCHEMA: dict[str, object] = {
    "type": "object",
    "additionalProperties": False,
    "properties": {
        "expected_version": {"type": "array", "items": {"type": "string"}},
    },
    "required": ["expected_version"],
}

FURSUIT_TAG_ERROR_SCHEMA: dict[str, object] = {
    "type": "object",
    "additionalProperties": False,
    "properties": {"code": _ERROR_CODE_SCHEMA, "detail": {"type": "string"}},
    "required": ["code", "detail"],
}

FURSUIT_TAG_CONFLICT_ERROR_SCHEMA: dict[str, object] = {
    "type": "object",
    "additionalProperties": False,
    "properties": {
        "code": {
            "type": "string",
            "enum": ["fursuit_disabled", "tag_version_conflict"],
        },
        "detail": {"type": "string"},
        "current": {
            "type": "object",
            "additionalProperties": False,
            "description": (
                "Present only for tag_version_conflict. It never carries a payload. "
                "State none means the suit never had a tag."
            ),
            "properties": {
                "fursuit_id": {"type": "integer"},
                "state": {"type": "string", "enum": ["current", "revoked", "none"]},
                "tag_version": {"type": "integer", "minimum": 0},
            },
            "required": ["fursuit_id", "state", "tag_version"],
        },
    },
    "required": ["code", "detail"],
}
