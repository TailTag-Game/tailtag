"""Django REST Framework integration for verified Clerk identities."""

from __future__ import annotations

from typing import TYPE_CHECKING, Final

from django.conf import settings
from drf_spectacular.extensions import OpenApiAuthenticationExtension
from rest_framework import status
from rest_framework.authentication import BaseAuthentication
from rest_framework.exceptions import APIException, AuthenticationFailed

from accounts.models import User
from accounts.resolution import (
    ApplicationUserDeleted,
    ApplicationUserResolutionUnavailable,
    resolve_application_user,
)
from authentication.clerk import ClerkSessionVerifier
from observability.outcomes import Outcome, Reason, Signal, record_outcome

if TYPE_CHECKING:
    from rest_framework.request import Request

# The 401 code for a still-valid token of a deleted account (#555).
ACCOUNT_DELETED_CODE: Final = "account_deleted"


class _ServiceUnavailable(APIException):
    status_code = status.HTTP_503_SERVICE_UNAVAILABLE
    default_detail = "Service temporarily unavailable."
    default_code = "service_unavailable"


class TailTagAuthentication(BaseAuthentication):
    """Expose a resolved TailTag user through DRF's authentication contract."""

    def authenticate(self, request: Request) -> tuple[User, None] | None:
        configuration = settings.CLERK_AUTHENTICATION
        if configuration is None:
            return None

        identity = ClerkSessionVerifier(configuration).verify(request._request)
        if identity is None:
            return None

        try:
            user = resolve_application_user(identity.subject)
        except ApplicationUserDeleted:
            # A still-valid token of a deleted account must not create a new one.
            record_outcome(
                Signal.AUTHENTICATION_VERIFICATION,
                Outcome.REJECTED,
                Reason.ACCOUNT_DELETED,
            )
            # The code lets the app tell this 401 from an expired or missing
            # token, which deletes nothing (#555 F1).
            raise AuthenticationFailed(
                {"detail": "This account was deleted.", "code": ACCOUNT_DELETED_CODE}
            ) from None
        except ApplicationUserResolutionUnavailable:
            record_outcome(
                Signal.AUTHENTICATION_VERIFICATION,
                Outcome.REJECTED,
                Reason.USER_RESOLUTION_UNAVAILABLE,
            )
            raise _ServiceUnavailable() from None
        return user, None

    def authenticate_header(self, request: Request) -> str:
        return "Bearer"


class TailTagAuthenticationScheme(OpenApiAuthenticationExtension):
    """Describe TailTag's configured DRF authentication for OpenAPI consumers."""

    target_class = "authentication.drf.TailTagAuthentication"
    name = "BearerAuth"

    def get_security_definition(self, auto_schema: object) -> dict[str, str]:
        return {
            "type": "http",
            "scheme": "bearer",
        }
