"""``/api/notifications/``: a player's own phones and notification settings (#688).

The installation ID is only ever in a request body. Render and Sentry record the
address of a request, so it must never be in one. No response returns it.
"""

from __future__ import annotations

from typing import cast

from drf_spectacular.utils import (  # pyright: ignore[reportUnknownVariableType]
    OpenApiResponse,
    extend_schema,  # pyright: ignore[reportUnknownVariableType]
)
from rest_framework import status
from rest_framework.exceptions import (
    APIException,
    ParseError,
    PermissionDenied,
    UnsupportedMediaType,
)
from rest_framework.parsers import JSONParser
from rest_framework.permissions import IsAuthenticated
from rest_framework.request import Request
from rest_framework.response import Response
from rest_framework.serializers import Serializer
from rest_framework.views import APIView

from accounts.models import User
from config.openapi_components import component_ref
from notifications.models import NotificationSettings
from notifications.serializers import PhoneSerializer, SettingsChangeSerializer
from notifications.services import (
    PlayerNotEligibleError,
    change_settings,
    get_settings,
    register_phone,
    remove_phone,
)

_INVALID_400 = OpenApiResponse(
    response=component_ref("NotificationError"), description="invalid_request"
)
_UNAUTHORIZED_401 = OpenApiResponse(description="Authentication failed.")
_FORBIDDEN_403 = OpenApiResponse(
    response=component_ref("DetailError"),
    description=(
        "The caller has no enabled, completed profile, or must accept the "
        "current terms."
    ),
)
_SETTINGS_200 = OpenApiResponse(
    response=component_ref("NotificationSettings"),
    description="All three settings.",
)


class _InvalidRequest(APIException):
    """The fixed 400 answer. It never repeats a value of the body."""

    status_code = status.HTTP_400_BAD_REQUEST

    def __init__(self) -> None:
        super().__init__(
            {"code": "invalid_request", "detail": "The request body is invalid."}
        )


def _valid_body(
    request: Request, serializer_class: type[Serializer[dict[str, object]]]
) -> dict[str, object]:
    try:
        data = request.data
    except (RecursionError, ParseError, UnsupportedMediaType):
        # A body that is not JSON gets the same answer as an invalid one.
        raise _InvalidRequest from None
    serializer = serializer_class(data=data)
    if not isinstance(data, dict) or not serializer.is_valid():
        raise _InvalidRequest
    return cast("dict[str, object]", serializer.validated_data)


def _installation_id(request: Request) -> str:
    return cast(str, _valid_body(request, PhoneSerializer)["installation_id"])


class PhoneRegisterView(APIView):
    """Register or refresh the caller's own phone."""

    permission_classes = (IsAuthenticated,)
    parser_classes = (JSONParser,)

    @extend_schema(
        operation_id="notifications_register_phone",
        tags=["notifications"],
        description=(
            "Register the caller's own phone, or refresh it. If another player "
            "registered the same phone, then it moves to the caller. A caller with "
            "10 other phones loses the one with the oldest refresh. The answer is "
            "the same in each case."
        ),
        request={"application/json": component_ref("PhonePayload")},
        responses={
            204: OpenApiResponse(description="The phone belongs to the caller."),
            400: _INVALID_400,
            401: _UNAUTHORIZED_401,
            403: _FORBIDDEN_403,
        },
    )
    def post(self, request: Request) -> Response:
        installation_id = _installation_id(request)
        try:
            register_phone(cast(User, request.user), installation_id)
        except PlayerNotEligibleError:
            raise PermissionDenied from None
        return Response(status=status.HTTP_204_NO_CONTENT)


class PhoneRemoveView(APIView):
    """Remove the caller's own phone."""

    permission_classes = (IsAuthenticated,)
    parser_classes = (JSONParser,)

    @extend_schema(
        operation_id="notifications_remove_phone",
        tags=["notifications"],
        description=(
            "Remove the caller's own phone. An unknown phone, or the phone of "
            "another player, changes nothing and returns 204 too. A disabled "
            "player can also do this."
        ),
        request={"application/json": component_ref("PhonePayload")},
        responses={
            204: OpenApiResponse(description="The caller does not have this phone."),
            400: _INVALID_400,
            401: _UNAUTHORIZED_401,
        },
    )
    def post(self, request: Request) -> Response:
        remove_phone(cast(User, request.user), _installation_id(request))
        return Response(status=status.HTTP_204_NO_CONTENT)


class NotificationSettingsView(APIView):
    """Read or change the caller's notification settings."""

    permission_classes = (IsAuthenticated,)
    parser_classes = (JSONParser,)

    @extend_schema(
        operation_id="notifications_settings_retrieve",
        tags=["notifications"],
        description="Return the caller's settings, or the defaults.",
        responses={
            200: _SETTINGS_200,
            401: _UNAUTHORIZED_401,
            403: _FORBIDDEN_403,
        },
    )
    def get(self, request: Request) -> Response:
        try:
            settings = get_settings(cast(User, request.user))
        except PlayerNotEligibleError:
            raise PermissionDenied from None
        return Response(_settings_data(settings))

    @extend_schema(
        operation_id="notifications_settings_update",
        tags=["notifications"],
        description="Change one or more settings. The others stay as they are.",
        request={"application/json": component_ref("NotificationSettingsChange")},
        responses={
            200: _SETTINGS_200,
            400: _INVALID_400,
            401: _UNAUTHORIZED_401,
            403: _FORBIDDEN_403,
        },
    )
    def patch(self, request: Request) -> Response:
        changes = _valid_body(request, SettingsChangeSerializer)
        try:
            settings = change_settings(cast(User, request.user), changes)
        except PlayerNotEligibleError:
            raise PermissionDenied from None
        return Response(_settings_data(settings))


def _settings_data(settings: NotificationSettings) -> dict[str, object]:
    return {
        "catch_requests": settings.catch_requests,
        "catch_results": settings.catch_results,
        "session_reminders": settings.session_reminders,
    }
