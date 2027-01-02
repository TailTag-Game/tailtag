"""``POST /api/events/read/``: a player marks their own events as read (#687)."""

from __future__ import annotations

from typing import cast

from drf_spectacular.utils import (  # pyright: ignore[reportUnknownVariableType]
    OpenApiResponse,
    extend_schema,  # pyright: ignore[reportUnknownVariableType]
)
from rest_framework import status
from rest_framework.exceptions import (
    ParseError,
    PermissionDenied,
    UnsupportedMediaType,
)
from rest_framework.parsers import JSONParser
from rest_framework.permissions import IsAuthenticated
from rest_framework.request import Request
from rest_framework.response import Response
from rest_framework.views import APIView

from accounts.models import User
from config.openapi_components import component_ref
from player_events.models import PlayerEventKind
from player_events.serializers import EventReadSerializer
from player_events.services import mark_events_read
from profiles.eligibility import is_participation_eligible


class EventReadView(APIView):
    """Mark the caller's visible events of one kind as read."""

    permission_classes = (IsAuthenticated,)
    parser_classes = (JSONParser,)

    @extend_schema(
        operation_id="events_mark_read",
        tags=["events"],
        description=(
            "Mark the caller's own events of one kind as read. An event that is "
            "not visible yet stays unread, for example a decline in its first 10 "
            "seconds. A repeat changes nothing and returns 204 too."
        ),
        request={"application/json": component_ref("EventReadPayload")},
        responses={
            204: OpenApiResponse(description="The events are read."),
            400: OpenApiResponse(
                response=component_ref("EventReadError"), description="invalid_request"
            ),
            401: OpenApiResponse(description="Authentication failed."),
            403: OpenApiResponse(
                response=component_ref("DetailError"),
                description="The caller has no enabled, completed profile.",
            ),
        },
    )
    def post(self, request: Request) -> Response:
        user = cast(User, request.user)
        if not is_participation_eligible(user):
            raise PermissionDenied
        try:
            data = request.data
        except (RecursionError, ParseError, UnsupportedMediaType):
            # A body that is not JSON gets the same answer as an invalid one.
            data = None
        serializer = EventReadSerializer(data=data)
        if not isinstance(data, dict) or not serializer.is_valid():
            return Response(
                {"code": "invalid_request", "detail": "The request body is invalid."},
                status=status.HTTP_400_BAD_REQUEST,
            )
        kind = PlayerEventKind(cast(str, serializer.validated_data["kind"]))
        mark_events_read(user, kind)
        return Response(status=status.HTTP_204_NO_CONTENT)
