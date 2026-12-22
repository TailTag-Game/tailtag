"""The only caller of the Sign in with Apple REST API: revoke one grant (#561).

The app sends a fresh authorization code just before an account deletion. This
module exchanges it for tokens and revokes them at once. Nothing here is stored,
and no error or log carries the code, a token, the client secret, or Apple's text.

Only this module reads ``settings.APPLE_SIGN_IN``.
"""

from __future__ import annotations

import time
from dataclasses import dataclass, field
from typing import Final, Protocol, cast

import httpx
import jwt
from django.conf import settings

APPLE_CLIENT_ID: Final = "app.tailtag"
APPLE_AUDIENCE: Final = "https://appleid.apple.com"
APPLE_TOKEN_URL: Final = f"{APPLE_AUDIENCE}/auth/token"
APPLE_REVOKE_URL: Final = f"{APPLE_AUDIENCE}/auth/revoke"

# The app gives up on a JSON request after 15 s. One call takes at most about
# 5.75 s: httpx applies the connect limit to TCP and again to TLS, and the write
# limit to the headers and again to the body. That is not a hard wall-clock limit:
# each socket read gets its own limit, and DNS lookup time is not covered.
APPLE_TIMEOUT: Final = httpx.Timeout(connect=1.0, read=3.0, write=0.25, pool=0.25)
APPLE_CALL_MAX_SECONDS: Final = 5.75
# The second revocation attempt starts only while it can still end in time.
APPLE_RETRY_LATEST_START_SECONDS: Final = 8.0
_REVOKE_ATTEMPTS: Final = 2
_CLIENT_SECRET_SECONDS: Final = 300
_OK: Final = 200
_BAD_REQUEST: Final = 400


@dataclass(frozen=True, slots=True)
class AppleSignInConfiguration:
    """The Sign in with Apple key of the TailTag developer team."""

    private_key: str = field(repr=False)
    key_id: str = field(repr=False)
    team_id: str = field(repr=False)


class AppleRevocationNotConfigured(Exception):
    """No Apple key is configured, so revocation is unavailable."""


class AppleCodeRejected(Exception):
    """Apple refused the authorization code: it is wrong, used, or expired."""


class AppleClientRejected(Exception):
    """Apple refused TailTag's own client ID, key, or request."""


class AppleUnavailable(Exception):
    """Apple could not be reached or did not confirm the call."""


class AppleTokenRevoker(Protocol):
    """Revoke the Apple grant that one authorization code belongs to."""

    def revoke(self, authorization_code: str) -> None: ...


class AppleRestTokenRevoker:
    """Revoke grants through the Sign in with Apple REST API."""

    def __init__(
        self,
        configuration: AppleSignInConfiguration,
        *,
        client: httpx.Client | None = None,
    ) -> None:
        # ``client`` is the HTTP transport seam for tests; production passes none.
        self._configuration = configuration
        self._client = client

    def __repr__(self) -> str:
        return "AppleRestTokenRevoker()"

    def revoke(self, authorization_code: str) -> None:
        started = time.monotonic()
        client = self._client or httpx.Client(timeout=APPLE_TIMEOUT)
        try:
            credentials = {
                "client_id": APPLE_CLIENT_ID,
                "client_secret": self._client_secret(),
            }
            token, hint = _exchange(client, credentials, authorization_code)
            _revoke(
                client,
                {**credentials, "token": token, "token_type_hint": hint},
                retry_until=started + APPLE_RETRY_LATEST_START_SECONDS,
            )
        finally:
            if self._client is None:
                client.close()

    def _client_secret(self) -> str:
        now = int(time.time())
        return jwt.encode(
            {
                "iss": self._configuration.team_id,
                "iat": now,
                "exp": now + _CLIENT_SECRET_SECONDS,
                "aud": APPLE_AUDIENCE,
                "sub": APPLE_CLIENT_ID,
            },
            self._configuration.private_key,
            algorithm="ES256",
            headers={"kid": self._configuration.key_id},
        )


def get_apple_token_revoker() -> AppleTokenRevoker:
    """Return the configured revoker, or raise when no key is configured."""
    configuration: AppleSignInConfiguration | None = getattr(
        settings, "APPLE_SIGN_IN", None
    )
    if configuration is None:
        raise AppleRevocationNotConfigured()
    return AppleRestTokenRevoker(configuration)


def _exchange(
    client: httpx.Client, credentials: dict[str, str], code: str
) -> tuple[str, str]:
    """Return the token to revoke and its type hint.

    A code works once, so a failed exchange is never repeated. The refresh token
    comes first, because it stands for the whole grant.
    """
    response = _post(
        client,
        APPLE_TOKEN_URL,
        {**credentials, "code": code, "grant_type": "authorization_code"},
    )
    body = _json_object(response)
    if response.status_code != _OK:
        if response.status_code == _BAD_REQUEST:
            if body.get("error") == "invalid_grant":
                raise AppleCodeRejected()
            raise AppleClientRejected()
        raise AppleUnavailable()
    for hint in ("refresh_token", "access_token"):
        token = body.get(hint)
        if isinstance(token, str) and token:
            return token, hint
    raise AppleUnavailable()


def _revoke(client: httpx.Client, form: dict[str, str], *, retry_until: float) -> None:
    """Revoke the token. A repeat is safe: Apple answers 200 for a revoked token."""
    failure: Exception = AppleUnavailable()
    for attempt in range(_REVOKE_ATTEMPTS):
        if attempt and time.monotonic() > retry_until:
            break
        try:
            response = _post(client, APPLE_REVOKE_URL, form)
        except AppleUnavailable as error:
            failure = error
            continue
        if response.status_code == _OK:
            return
        failure = (
            AppleClientRejected()
            if response.status_code == _BAD_REQUEST
            else AppleUnavailable()
        )
    raise failure


def _post(client: httpx.Client, url: str, form: dict[str, str]) -> httpx.Response:
    try:
        return client.post(url, data=form)
    except httpx.HTTPError:
        raise AppleUnavailable() from None


def _json_object(response: httpx.Response) -> dict[str, object]:
    try:
        body: object = response.json()
    except ValueError:
        return {}
    return cast("dict[str, object]", body) if isinstance(body, dict) else {}
