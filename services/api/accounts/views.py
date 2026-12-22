"""TailTag application-identity views: the current user and account deletion."""

from __future__ import annotations

from typing import TYPE_CHECKING, cast

from django.views.generic import TemplateView
from drf_spectacular.utils import (  # pyright: ignore[reportUnknownVariableType]
    OpenApiResponse,
    extend_schema,  # pyright: ignore[reportUnknownVariableType]
)
from rest_framework import serializers, status
from rest_framework.exceptions import ParseError
from rest_framework.permissions import IsAuthenticated
from rest_framework.request import Request
from rest_framework.response import Response
from rest_framework.views import APIView

from accounts.apple_revocation import AppleRevocationUnavailable, revoke_apple_grant
from accounts.apple_tokens import AppleCodeRejected
from accounts.deletion import (
    AccountDeletionBlocked,
    AccountDeletionUnavailable,
    AccountNotFound,
    delete_account,
)
from config.openapi_components import APPLE_CODE_MAX_LENGTH, component_ref
from profiles.terms import CURRENT_TERMS_VERSION

if TYPE_CHECKING:
    from accounts.models import User

CURRENT_USER_RESPONSE_SCHEMA = {
    "type": "object",
    "properties": {
        "id": {
            "type": "integer",
        },
    },
    "required": ["id"],
    "additionalProperties": False,
}

AUTHENTICATION_ERROR_RESPONSE_SCHEMA = {
    "type": "object",
    "additionalProperties": False,
    "properties": {
        "detail": {
            "type": "string",
        },
        "code": {"type": "string"},
    },
    "required": ["detail"],
}


class CurrentUserView(APIView):
    """Return the authenticated TailTag application-user identity."""

    permission_classes = (IsAuthenticated,)

    @extend_schema(
        responses={
            200: OpenApiResponse(response=CURRENT_USER_RESPONSE_SCHEMA),
            401: OpenApiResponse(response=AUTHENTICATION_ERROR_RESPONSE_SCHEMA),
        },
    )
    def get(self, request: Request) -> Response:
        return Response({"id": request.user.pk})


ACCOUNT_DELETION_ERROR_RESPONSE_SCHEMA = {
    "type": "object",
    "additionalProperties": False,
    "properties": {
        "code": {"type": "string"},
        "detail": {"type": "string"},
    },
    "required": ["code", "detail"],
}


class AccountDeletionView(APIView):
    """Delete the signed-in player's account, sign-in identity, and data (#555)."""

    permission_classes = (IsAuthenticated,)

    @extend_schema(
        operation_id="account_destroy",
        request=None,
        responses={
            204: OpenApiResponse(
                description=(
                    "The deletion is accepted and cannot be undone. The account "
                    "and its TailTag data are deleted. The Clerk user and the "
                    "stored images are usually gone too, but they can take about "
                    "a day longer."
                )
            ),
            401: OpenApiResponse(
                response=AUTHENTICATION_ERROR_RESPONSE_SCHEMA,
                description=(
                    "code account_deleted: the account was already deleted. Any "
                    "other 401 deleted nothing."
                ),
            ),
            409: OpenApiResponse(
                response=ACCOUNT_DELETION_ERROR_RESPONSE_SCHEMA,
                description=(
                    "account_deletion_blocked: operator records protect this "
                    "account. Nothing changed."
                ),
            ),
            503: OpenApiResponse(
                response=ACCOUNT_DELETION_ERROR_RESPONSE_SCHEMA,
                description=(
                    "account_deletion_unavailable: the deletion did not finish. "
                    "Nothing changed, unless the database connection broke "
                    "during the commit. A retry is safe in both cases."
                ),
            ),
        },
        description=(
            "Deletes the authenticated player's TailTag data, Clerk user, and "
            "stored images. Catches, catch requests, and blocks that involve the "
            "player's suits are deleted too. After a 204 the same session token "
            "gets 401 with code account_deleted, and no request can cancel the "
            "deletion."
        ),
    )
    def delete(self, request: Request) -> Response:
        user = cast("User", request.user)
        try:
            # An unfinished deletion is accepted too. The sweep finishes it (#559).
            delete_account(user.clerk_user_id)
        except AccountDeletionBlocked:
            return Response(
                {
                    "code": "account_deletion_blocked",
                    "detail": "This account cannot be deleted in the app.",
                },
                status=status.HTTP_409_CONFLICT,
            )
        except (AccountDeletionUnavailable, AccountNotFound):
            return Response(
                {
                    "code": "account_deletion_unavailable",
                    "detail": "The account deletion did not finish. Try again.",
                },
                status=status.HTTP_503_SERVICE_UNAVAILABLE,
            )
        return Response(status=status.HTTP_204_NO_CONTENT)


class AppleRevocationSerializer(serializers.Serializer[dict[str, object]]):
    """One authorization code from a fresh Sign in with Apple sheet."""

    authorization_code = serializers.CharField(
        max_length=APPLE_CODE_MAX_LENGTH, trim_whitespace=False
    )


class AppleRevocationView(APIView):
    """Revoke the player's Sign in with Apple grant before a deletion (#561)."""

    permission_classes = (IsAuthenticated,)

    @extend_schema(
        operation_id="account_apple_revocation_create",
        request={"application/json": component_ref("AppleRevocationPayload")},
        responses={
            204: OpenApiResponse(
                description="Apple confirmed the revocation. No TailTag data changed."
            ),
            400: OpenApiResponse(
                response=component_ref("AppleRevocationError"),
                description=(
                    "apple_code_invalid: the code is malformed, used, or expired. "
                    "Get a new code before another try."
                ),
            ),
            401: OpenApiResponse(
                response=AUTHENTICATION_ERROR_RESPONSE_SCHEMA,
                description="Authentication failed.",
            ),
            409: OpenApiResponse(
                response=component_ref("AppleRevocationError"),
                description=(
                    "account_deletion_blocked: operator records protect this "
                    "account. Nothing was sent to Apple."
                ),
            ),
            503: OpenApiResponse(
                response=component_ref("AppleRevocationError"),
                description=(
                    "apple_revocation_unavailable: Apple did not confirm the "
                    "revocation. Account deletion still works without it."
                ),
            ),
        },
        description=(
            "Exchanges a fresh Sign in with Apple authorization code and revokes "
            "the grant, so that TailTag leaves the player's Apple Account. The app "
            "calls it just before DELETE /api/account/. The server stores no Apple "
            "token."
        ),
    )
    def post(self, request: Request) -> Response:
        try:
            data = request.data
        except ParseError:
            # A body that is not JSON gets the same answer as an invalid one.
            data = None
        serializer = AppleRevocationSerializer(data=data)
        if not serializer.is_valid():
            return _apple_code_invalid()
        code = cast("str", serializer.validated_data["authorization_code"])
        try:
            revoke_apple_grant(cast("User", request.user), code)
        except AppleCodeRejected:
            return _apple_code_invalid()
        except AccountDeletionBlocked:
            return Response(
                {
                    "code": "account_deletion_blocked",
                    "detail": "This account cannot be deleted in the app.",
                },
                status=status.HTTP_409_CONFLICT,
            )
        except AppleRevocationUnavailable:
            return Response(
                {
                    "code": "apple_revocation_unavailable",
                    "detail": "Apple did not confirm the revocation.",
                },
                status=status.HTTP_503_SERVICE_UNAVAILABLE,
            )
        return Response(status=status.HTTP_204_NO_CONTENT)


def _apple_code_invalid() -> Response:
    return Response(
        {
            "code": "apple_code_invalid",
            "detail": "The Apple authorization code is not valid.",
        },
        status=status.HTTP_400_BAD_REQUEST,
    )


class AccountDeletionPageView(TemplateView):
    """The public page that explains how to delete a TailTag account (#555)."""

    template_name = "accounts/account_deletion.html"


class PrivacyPolicyPageView(TemplateView):
    """The public privacy policy page for players (#562)."""

    template_name = "accounts/privacy.html"


class TermsOfUsePageView(TemplateView):
    """The public terms of use page for players (#567 AC1)."""

    template_name = "accounts/terms.html"

    def get_context_data(self, **kwargs: object) -> dict[str, object]:
        return {
            **super().get_context_data(**kwargs),
            "terms_version": CURRENT_TERMS_VERSION,
        }
