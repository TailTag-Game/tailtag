"""Authenticated HTTP adapter for player text-profile operations."""

from __future__ import annotations

from typing import TYPE_CHECKING, NoReturn, cast

from django.core.exceptions import PermissionDenied
from drf_spectacular.utils import (  # pyright: ignore[reportUnknownVariableType]
    OpenApiResponse,
    extend_schema,  # pyright: ignore[reportUnknownVariableType]
)
from rest_framework import serializers
from rest_framework.exceptions import ErrorDetail, UnsupportedMediaType
from rest_framework.parsers import MultiPartParser
from rest_framework.permissions import IsAuthenticated
from rest_framework.request import Request
from rest_framework.response import Response
from rest_framework.views import APIView

from accounts.models import User
from media.images import ImageValidationError
from profiles.models import PlayerProfile
from profiles.serializers import (
    MEDIA_ERROR_MESSAGES,
    PROFILE_RESPONSE_SCHEMA,
    AvatarPutSerializer,
    ProfilePatchSerializer,
    ProfilePutSerializer,
    ProfileTermsSerializer,
    profile_response_data,
)
from profiles.services import (
    DuplicateHandleError,
    HandleCooldownError,
    ProfileDisabledError,
    ProfileIncompleteError,
    ProfileValueError,
    TermsAcceptanceRequiredError,
    TermsVersionError,
    accept_terms,
    get_or_create_profile,
    patch_text_profile,
    put_text_profile,
    remove_profile_avatar,
    replace_profile_avatar,
)
from profiles.terms import TERMS_ACCEPTANCE_REQUIRED_CODE, terms_acceptance_denied

if TYPE_CHECKING:
    from django.core.files import File


_FORBIDDEN_403 = OpenApiResponse(
    description=(
        "The player profile is disabled, or the terms gate is on and the "
        "player has not accepted the current terms (code "
        f"{TERMS_ACCEPTANCE_REQUIRED_CODE})."
    )
)


class ProfileView(APIView):
    """Read or mutate the authenticated user's private player profile."""

    permission_classes = (IsAuthenticated,)

    @extend_schema(
        responses={
            200: OpenApiResponse(response=PROFILE_RESPONSE_SCHEMA),
            401: OpenApiResponse(
                description="Authentication credentials were not provided."
            ),
            403: OpenApiResponse(
                description="Authentication credentials were not accepted."
            ),
        },
    )
    def get(self, request: Request) -> Response:
        return _profile_response(get_or_create_profile(_user(request)))

    @extend_schema(
        request=ProfilePutSerializer,
        responses={
            200: OpenApiResponse(response=PROFILE_RESPONSE_SCHEMA),
            400: OpenApiResponse(
                description="The supplied profile fields are invalid."
            ),
            401: OpenApiResponse(
                description="Authentication credentials were not provided."
            ),
            403: _FORBIDDEN_403,
        },
        description=(
            "Completely replace handle and display_name while preserving the "
            "independently managed avatar state. A current terms_version "
            "records terms of use acceptance."
        ),
    )
    def put(self, request: Request) -> Response:
        serializer = ProfilePutSerializer(data=request.data)
        serializer.is_valid(raise_exception=True)
        try:
            profile = put_text_profile(_user(request), **serializer.validated_data)
        except (
            DuplicateHandleError,
            HandleCooldownError,
            ProfileValueError,
            ProfileIncompleteError,
            ProfileDisabledError,
            TermsAcceptanceRequiredError,
            TermsVersionError,
        ) as error:
            _raise_domain_error(error)
        return _profile_response(profile)

    @extend_schema(
        request=ProfilePatchSerializer,
        responses={
            200: OpenApiResponse(response=PROFILE_RESPONSE_SCHEMA),
            400: OpenApiResponse(
                description="The supplied profile fields are invalid."
            ),
            401: OpenApiResponse(
                description="Authentication credentials were not provided."
            ),
            403: _FORBIDDEN_403,
        },
    )
    def patch(self, request: Request) -> Response:
        serializer = ProfilePatchSerializer(data=request.data)
        serializer.is_valid(raise_exception=True)
        if not serializer.validated_data:
            raise serializers.ValidationError(
                {
                    "non_field_errors": [
                        ErrorDetail("Provide a profile field.", code="required")
                    ]
                }
            )
        try:
            profile = patch_text_profile(_user(request), **serializer.validated_data)
        except (
            DuplicateHandleError,
            HandleCooldownError,
            ProfileValueError,
            ProfileIncompleteError,
            ProfileDisabledError,
            TermsAcceptanceRequiredError,
            TermsVersionError,
        ) as error:
            _raise_domain_error(error)
        return _profile_response(profile)


class ProfileTermsView(APIView):
    """Record that the authenticated player accepts the current terms of use."""

    permission_classes = (IsAuthenticated,)

    @extend_schema(
        request=ProfileTermsSerializer,
        responses={
            200: OpenApiResponse(response=PROFILE_RESPONSE_SCHEMA),
            400: OpenApiResponse(
                description="The terms version is missing or not current."
            ),
            401: OpenApiResponse(
                description="Authentication credentials were not provided."
            ),
            403: OpenApiResponse(description="The player profile is disabled."),
        },
        description=(
            "Record terms of use acceptance. A repeat keeps the first acceptance time."
        ),
    )
    def post(self, request: Request) -> Response:
        serializer = ProfileTermsSerializer(data=request.data)
        serializer.is_valid(raise_exception=True)
        try:
            profile = accept_terms(
                _user(request),
                terms_version=serializer.validated_data["terms_version"],
            )
        except (ProfileDisabledError, TermsVersionError) as error:
            _raise_domain_error(error)
        return _profile_response(profile)


class ProfileAvatarView(APIView):
    """Mutate the authenticated user's independently managed avatar."""

    permission_classes = (IsAuthenticated,)
    parser_classes = (MultiPartParser,)

    def handle_exception(self, exc: Exception) -> Response:
        if isinstance(exc, UnsupportedMediaType):
            return Response(
                {"avatar": [ErrorDetail("Upload a valid image.", code="invalid")]},
                status=400,
            )
        return super().handle_exception(exc)

    @extend_schema(
        request=AvatarPutSerializer,
        responses={
            200: OpenApiResponse(response=PROFILE_RESPONSE_SCHEMA),
            400: OpenApiResponse(description="The uploaded avatar is invalid."),
            401: OpenApiResponse(
                description="Authentication credentials were not provided."
            ),
            403: _FORBIDDEN_403,
        },
        description="Replace the independently managed avatar using multipart/form-data.",
    )
    def put(self, request: Request) -> Response:
        _require_avatar_mutation_enabled(_user(request))
        serializer = AvatarPutSerializer(data=request.data)
        serializer.is_valid(raise_exception=True)
        try:
            profile = replace_profile_avatar(
                _user(request),
                upload=cast("File[bytes]", serializer.validated_data["avatar"]),
            )
        except ImageValidationError as error:
            raise serializers.ValidationError(
                {
                    "avatar": [
                        ErrorDetail(
                            MEDIA_ERROR_MESSAGES[error.code], code=error.code.value
                        )
                    ]
                }
            ) from None
        except (ProfileDisabledError, TermsAcceptanceRequiredError) as error:
            _raise_domain_error(error)
        return _profile_response(profile)

    @extend_schema(
        responses={
            204: OpenApiResponse(description="The avatar was removed."),
            401: OpenApiResponse(
                description="Authentication credentials were not provided."
            ),
            403: OpenApiResponse(description="The player profile is disabled."),
        },
    )
    def delete(self, request: Request) -> Response:
        try:
            remove_profile_avatar(_user(request))
        except ProfileDisabledError as error:
            _raise_domain_error(error)
        return Response(status=204)


def _user(request: Request) -> User:
    return cast(User, request.user)


def _profile_response(profile: PlayerProfile) -> Response:
    return Response(profile_response_data(profile))


def _require_avatar_mutation_enabled(user: User) -> None:
    """Reject disabled avatar writes before multipart parsing or media work."""
    if not get_or_create_profile(user).is_enabled:
        raise PermissionDenied()


def _raise_domain_error(
    error: DuplicateHandleError
    | HandleCooldownError
    | ProfileValueError
    | ProfileIncompleteError
    | ProfileDisabledError
    | TermsAcceptanceRequiredError
    | TermsVersionError,
) -> NoReturn:
    if isinstance(error, DuplicateHandleError):
        raise serializers.ValidationError(
            {"handle": [ErrorDetail("This handle is already in use.", code="unique")]}
        ) from None
    if isinstance(error, HandleCooldownError):
        raise serializers.ValidationError(
            {
                "handle": [
                    ErrorDetail(
                        "You can change your handle once every 30 days.",
                        code="cooldown",
                    )
                ]
            }
        ) from None
    if isinstance(error, ProfileValueError):
        raise serializers.ValidationError(
            {error.field: [ErrorDetail(error.safe_message, code=error.code)]}
        ) from None
    if isinstance(error, ProfileIncompleteError):
        raise serializers.ValidationError(
            {
                "non_field_errors": [
                    ErrorDetail(
                        "Complete onboarding with PUT before using PATCH.",
                        code="incomplete",
                    )
                ]
            }
        ) from None
    if isinstance(error, TermsVersionError):
        raise serializers.ValidationError(
            {
                "terms_version": [
                    ErrorDetail("Accept the current terms of use.", code=error.code)
                ]
            }
        ) from None
    if isinstance(error, TermsAcceptanceRequiredError):
        raise terms_acceptance_denied() from None
    raise PermissionDenied() from None
