"""``POST /api/reports/``: a player reports a suit or a player (#567)."""

from __future__ import annotations

from typing import cast

from drf_spectacular.utils import OpenApiParameter, OpenApiResponse, extend_schema
from rest_framework import status
from rest_framework.exceptions import ParseError
from rest_framework.permissions import IsAuthenticated
from rest_framework.request import Request
from rest_framework.response import Response
from rest_framework.views import APIView

from accounts.models import User
from config.openapi_components import component_ref
from reports.serializers import ReportPayloadSerializer
from reports.services import (
    ReportError,
    ReportLimitError,
    ReportTargetUnavailableError,
    SelfReportError,
    create_report,
    record_invalid_report,
)

_REPORT_ERROR = component_ref("ReportError")
_RETRY_AFTER_HEADER = OpenApiParameter(
    name="Retry-After",
    type=int,
    location=OpenApiParameter.HEADER,
    description="Seconds until the next report can succeed.",
    response=[429],
)


class ReportView(APIView):
    """Store one report about a suit or a player."""

    permission_classes = (IsAuthenticated,)

    @extend_schema(
        operation_id="reports_create",
        tags=["reports"],
        description=(
            "Report a suit or a player from a scanned tag, a catch request, or a "
            "catch. The server finds the target from the source. A repeat of an "
            "open report returns 200 and stores nothing."
        ),
        request={"application/json": component_ref("ReportPayload")},
        parameters=[_RETRY_AFTER_HEADER],
        responses={
            201: OpenApiResponse(
                response=component_ref("ReportReceived"),
                description="The server stored the report.",
            ),
            200: OpenApiResponse(
                response=component_ref("ReportReceived"),
                description="The caller already has an open report on the target.",
            ),
            400: OpenApiResponse(response=_REPORT_ERROR, description="invalid_report"),
            401: OpenApiResponse(description="Authentication failed."),
            404: OpenApiResponse(
                response=_REPORT_ERROR, description="report_target_unavailable"
            ),
            409: OpenApiResponse(
                response=_REPORT_ERROR, description="self_report_not_allowed"
            ),
            429: OpenApiResponse(
                response=component_ref("ReportRefusal"), description="rate_limited"
            ),
        },
    )
    def post(self, request: Request) -> Response:
        try:
            data = request.data
        except ParseError:
            # A body that is not JSON gets the same answer as an invalid one.
            data = None
        serializer = ReportPayloadSerializer(data=data)
        if not isinstance(data, dict) or not serializer.is_valid():
            record_invalid_report()
            return _error(
                "invalid_report", "The report is invalid.", status.HTTP_400_BAD_REQUEST
            )
        try:
            result = create_report(cast(User, request.user), serializer.to_input())
        except ReportLimitError as error:
            seconds = error.retry_after_seconds
            response = Response(
                {
                    "code": "rate_limited",
                    "detail": "Try again later.",
                    "retry_after_seconds": seconds,
                },
                status=status.HTTP_429_TOO_MANY_REQUESTS,
            )
            response["Retry-After"] = str(seconds)
            return response
        except ReportTargetUnavailableError:
            return _error(
                "report_target_unavailable",
                "This content is no longer available.",
                status.HTTP_404_NOT_FOUND,
            )
        except SelfReportError:
            return _error(
                "self_report_not_allowed",
                "You cannot report your own content.",
                status.HTTP_409_CONFLICT,
            )
        except ReportError:
            return _error(
                "invalid_report", "The report is invalid.", status.HTTP_400_BAD_REQUEST
            )
        return Response(
            {"status": "received"},
            status=status.HTTP_201_CREATED if result.created else status.HTTP_200_OK,
        )


def _error(code: str, detail: str, response_status: int) -> Response:
    return Response({"code": code, "detail": detail}, status=response_status)
