"""The public feature flag read (#548)."""

from __future__ import annotations

from drf_spectacular.utils import (  # pyright: ignore[reportUnknownVariableType]
    OpenApiResponse,
    extend_schema,  # pyright: ignore[reportUnknownVariableType]
)
from rest_framework.permissions import AllowAny
from rest_framework.request import Request
from rest_framework.response import Response
from rest_framework.views import APIView

from .services import PUBLIC_FLAGS, public_flag_values

PUBLIC_FLAGS_RESPONSE_SCHEMA = {
    "type": "object",
    "properties": {key: {"type": "boolean"} for key in PUBLIC_FLAGS},
    "required": list(PUBLIC_FLAGS),
    "additionalProperties": False,
}


class PublicFeatureFlagsView(APIView):
    """Return the public flags. The app reads them before sign-in.

    The view runs no authentication. The app sends its Bearer token whenever
    it has a session, and a stale token must not turn the read into a 401.
    """

    authentication_classes = ()
    permission_classes = (AllowAny,)

    @extend_schema(
        operation_id="feature_flags_retrieve",
        description=(
            "Return the public feature flags. Any caller can read them. "
            "The endpoint ignores credentials."
        ),
        responses={200: OpenApiResponse(response=PUBLIC_FLAGS_RESPONSE_SCHEMA)},
    )
    def get(self, request: Request) -> Response:
        response = Response(public_flag_values())
        response["Cache-Control"] = "no-store"
        return response
