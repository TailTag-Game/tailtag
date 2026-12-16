"""The only caller of the Clerk Backend API: delete one Clerk user (#555).

The Clerk secret key has full admin power over its Clerk instance. Only this
module reads ``settings.CLERK_SECRET_KEY``, and no error message carries the key
or the Clerk user ID.
"""

from __future__ import annotations

from typing import Final, Protocol

import httpx
from clerk_backend_api import Clerk, models
from django.conf import settings

# A request has little time left for this call after the deletion commit, so it
# gets short per-phase limits and no SDK retries. The phases add up to 8 s. That
# is not a hard wall-clock limit: each socket read gets its own limit, and DNS
# lookup time is not covered. The daily sweep retries a failed call (#559).
CLERK_DELETE_TIMEOUT: Final = httpx.Timeout(connect=2.0, read=4.0, write=1.0, pool=1.0)
CLERK_DELETE_MAX_SECONDS: Final = 8.0
_NOT_FOUND: Final = 404


class AccountDeletionNotConfigured(Exception):
    """No Clerk secret key is configured, so account deletion is unavailable."""


class ClerkUserDeletionFailed(Exception):
    """Clerk did not confirm the user deletion."""


class ClerkUserDeleter(Protocol):
    """Delete one Clerk user. A user that is already gone counts as deleted."""

    def delete(self, clerk_user_id: str) -> None: ...


class ClerkBackendUserDeleter:
    """Delete Clerk users through the Clerk Backend API."""

    def __init__(self, secret_key: str, *, client: httpx.Client | None = None) -> None:
        # ``client`` is the HTTP transport seam for tests; production passes none.
        self._secret_key = secret_key
        self._client = client

    def __repr__(self) -> str:
        return "ClerkBackendUserDeleter()"

    def delete(self, clerk_user_id: str) -> None:
        # With no per-call timeout, the SDK uses the client's own limits.
        client = self._client or httpx.Client(timeout=CLERK_DELETE_TIMEOUT)
        try:
            with Clerk(bearer_auth=self._secret_key, client=client) as clerk:
                clerk.users.delete(user_id=clerk_user_id, retries=None)
        except models.ClerkBaseError as error:
            if error.status_code == _NOT_FOUND:
                return
            raise ClerkUserDeletionFailed(
                f"Clerk returned HTTP {error.status_code}."
            ) from None
        except httpx.HTTPError:
            raise ClerkUserDeletionFailed("Clerk could not be reached.") from None
        finally:
            if self._client is None:
                client.close()


def get_clerk_user_deleter() -> ClerkUserDeleter:
    """Return the configured deleter, or raise when no key is configured."""
    secret_key: str | None = getattr(settings, "CLERK_SECRET_KEY", None)
    if not secret_key:
        raise AccountDeletionNotConfigured()
    return ClerkBackendUserDeleter(secret_key)
