"""HTTP serialization for the player text-profile surface."""

from __future__ import annotations

from datetime import UTC, datetime
from typing import TypedDict

from drf_spectacular.types import OpenApiTypes
from drf_spectacular.utils import (  # pyright: ignore[reportUnknownVariableType]
    extend_schema_field,  # pyright: ignore[reportUnknownVariableType]
)
from rest_framework import serializers

from media import service as media_service
from media.images import ImageRejectionCode
from profiles.models import PlayerProfile
from profiles.services import handle_change_available_at
from profiles.terms import terms_acceptance_required

MEDIA_ERROR_MESSAGES = {
    ImageRejectionCode.FILE_TOO_LARGE: "The avatar file is too large.",
    ImageRejectionCode.INVALID_IMAGE: "Upload a valid image.",
    ImageRejectionCode.UNSUPPORTED_FORMAT: "Upload a JPEG, PNG, or static WebP image.",
    ImageRejectionCode.ANIMATED_IMAGE: "Animated avatars are not supported.",
    ImageRejectionCode.TOO_MANY_PIXELS: "The avatar dimensions are too large.",
}

PROFILE_RESPONSE_SCHEMA: dict[str, object] = {
    "type": "object",
    "additionalProperties": False,
    "properties": {
        "handle": {"type": "string", "nullable": True, "readOnly": True},
        "display_name": {"type": "string", "nullable": True, "readOnly": True},
        "avatar_url": {
            "type": "string",
            "format": "uri",
            "nullable": True,
            "readOnly": True,
        },
        "onboarding_complete": {"type": "boolean", "readOnly": True},
        "is_enabled": {"type": "boolean", "readOnly": True},
        "handle_change_available_at": {
            "type": "string",
            "format": "date-time",
            "nullable": True,
            "readOnly": True,
        },
        "terms_acceptance_required": {"type": "boolean", "readOnly": True},
    },
    "required": [
        "handle",
        "display_name",
        "avatar_url",
        "onboarding_complete",
        "is_enabled",
        "handle_change_available_at",
        "terms_acceptance_required",
    ],
}


class ProfilePutSerializer(serializers.Serializer[dict[str, object]]):
    handle = serializers.CharField(
        allow_blank=False, allow_null=False, trim_whitespace=False
    )
    display_name = serializers.CharField(
        allow_blank=False, allow_null=False, trim_whitespace=False
    )
    terms_version = serializers.IntegerField(
        required=False,
        help_text=(
            "The terms of use version that the player accepts. While the "
            "terms gate is on, onboarding needs the current version."
        ),
        min_value=1,
        max_value=32767,
    )


class ProfileTermsSerializer(serializers.Serializer[dict[str, int]]):
    terms_version = serializers.IntegerField(
        help_text="The terms of use version that the player accepts.",
        min_value=1,
        max_value=32767,
    )


class ProfilePatchSerializer(serializers.Serializer[dict[str, str]]):
    handle = serializers.CharField(
        required=False, allow_blank=False, allow_null=False, trim_whitespace=False
    )
    display_name = serializers.CharField(
        required=False, allow_blank=False, allow_null=False, trim_whitespace=False
    )


@extend_schema_field(OpenApiTypes.BINARY)
class AvatarUploadField(serializers.FileField):
    """Runtime upload field with its multipart binary schema representation."""


class AvatarPutSerializer(serializers.Serializer[dict[str, object]]):
    avatar = AvatarUploadField(allow_empty_file=False)


class ProfileResponseData(TypedDict):
    handle: str | None
    display_name: str | None
    avatar_url: str | None
    onboarding_complete: bool
    is_enabled: bool
    handle_change_available_at: str | None
    terms_acceptance_required: bool


def profile_response_data(profile: PlayerProfile) -> ProfileResponseData:
    """Project durable state to the exact player-visible representation."""
    avatar_url = (
        None
        if profile.avatar_key is None
        else media_service.read_image_url(profile.avatar_key)
    )
    available_at = handle_change_available_at(profile)
    return {
        "handle": profile.handle,
        "display_name": profile.display_name,
        "avatar_url": avatar_url,
        "onboarding_complete": profile.onboarding_complete,
        "is_enabled": profile.is_enabled,
        "handle_change_available_at": None
        if available_at is None
        else _utc(available_at),
        "terms_acceptance_required": terms_acceptance_required(profile),
    }


def _utc(value: datetime) -> str:
    return value.astimezone(UTC).isoformat().replace("+00:00", "Z")
