"""TailTag application-identity views: the current user and account deletion."""

from __future__ import annotations

from typing import TYPE_CHECKING, cast

from django.views.generic import TemplateView
from drf_spectacular.utils import (  # pyright: ignore[reportUnknownVariableType]
    OpenApiResponse,
    extend_schema,  # pyright: ignore[reportUnknownVariableType]
)
from rest_framework import status
from rest_framework.permissions import IsAuthenticated
from rest_framework.request import Request
from rest_framework.response import Response
from rest_framework.views import APIView

from accounts.deletion import (
    AccountDeletionBlocked,
    AccountDeletionUnavailable,
    AccountNotFound,
    delete_account,
)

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
                description="The account, its data, and its Clerk user are deleted."
            ),
            401: OpenApiResponse(
                response=AUTHENTICATION_ERROR_RESPONSE_SCHEMA,
                description=(
                    "code account_deleted: the account was already deleted, so "
                    "the deletion is done. Any other 401 deleted nothing."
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
                    "The database rows are unchanged, but some images, and in "
                    "a rare case the Clerk user, can already be gone. The "
                    "player can try again, and a retry finishes the job."
                ),
            ),
        },
        description=(
            "Deletes the authenticated player's TailTag data, stored images, and "
            "Clerk user. Catches, catch requests, and blocks that involve the "
            "player's suits are deleted too. After deletion the same session "
            "token gets 401."
        ),
    )
    def delete(self, request: Request) -> Response:
        user = cast("User", request.user)
        try:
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


class AccountDeletionPageView(TemplateView):
    """The public page that explains how to delete a TailTag account (#555)."""

    template_name = "accounts/account_deletion.html"


class PrivacyPolicyPageView(TemplateView):
    """The public privacy policy page for players (#562)."""

    template_name = "accounts/privacy.html"
