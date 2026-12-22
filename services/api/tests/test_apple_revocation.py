"""Sign in with Apple revocation before an account deletion (#561).

Apple is faked at the HTTP boundary. Every key and token here is synthetic.
"""

from __future__ import annotations

import json
import time
from collections.abc import Callable
from types import SimpleNamespace
from urllib.parse import parse_qs

import httpx
import jwt
import pytest
import sentry_sdk
from cryptography.hazmat.primitives import serialization
from cryptography.hazmat.primitives.asymmetric import ec, rsa
from django.conf import settings as django_settings
from django.core.exceptions import ImproperlyConfigured
from django.db import OperationalError
from django.test import Client
from pytest_django.fixtures import SettingsWrapper

from accounts import apple_tokens
from accounts.apple_tokens import (
    APPLE_CALL_MAX_SECONDS,
    APPLE_RETRY_LATEST_START_SECONDS,
    APPLE_TIMEOUT,
    AppleRestTokenRevoker,
    AppleSignInConfiguration,
    AppleUnavailable,
)
from accounts.models import UnfinishedAccountDeletion, User
from config.settings.apple import load_apple_sign_in_configuration
from observability.outcomes import Outcome, Reason, Signal
from tests.authentication_support import create_test_user, force_authenticated_client
from tests.observability_test_support import (
    capture_json_stdout,
    identity,
    sentry_capturing,
)

PATH = "/api/account/apple-revocation/"
CODE = "code-sentinel.0.synthetic"
REFRESH = "refresh-sentinel"
ACCESS = "access-sentinel"
APPLE_TEXT = "apple-text-sentinel"
KEY_ID = "KEYID00001"
TEAM_ID = "TEAMID0001"

type Reply = httpx.Response | type[Exception]


def _pem(key: ec.EllipticCurvePrivateKey | rsa.RSAPrivateKey) -> str:
    return key.private_bytes(
        serialization.Encoding.PEM,
        serialization.PrivateFormat.PKCS8,
        serialization.NoEncryption(),
    ).decode()


KEY = ec.generate_private_key(ec.SECP256R1())
PRIVATE_KEY = _pem(KEY)
ENVIRONMENT = {
    "APPLE_SIGN_IN_PRIVATE_KEY": PRIVATE_KEY,
    "APPLE_SIGN_IN_KEY_ID": KEY_ID,
    "APPLE_SIGN_IN_TEAM_ID": TEAM_ID,
}


class FakeApple:
    """Apple's two endpoints. Each call takes the next scripted reply."""

    def __init__(self) -> None:
        self.exchange: list[Reply] = [
            httpx.Response(200, json={"refresh_token": REFRESH, "access_token": ACCESS})
        ]
        self.revoke: list[Reply] = [httpx.Response(200)]
        self.calls: list[tuple[str, dict[str, str]]] = []
        self.timeouts: list[object] = []

    def __call__(self, request: httpx.Request) -> httpx.Response:
        form = {k: v[0] for k, v in parse_qs(request.content.decode()).items()}
        self.calls.append((f"{request.method} {request.url}", form))
        self.timeouts.append(request.extensions["timeout"])
        replies = self.exchange if request.url.path == "/auth/token" else self.revoke
        reply = replies.pop(0)
        if isinstance(reply, httpx.Response):
            return reply
        raise reply(f"cannot send {request.content.decode()}")

    @property
    def paths(self) -> list[str]:
        return [url.rsplit("/", 1)[1] for url, _form in self.calls]


@pytest.fixture
def apple(monkeypatch: pytest.MonkeyPatch, settings: SettingsWrapper) -> FakeApple:
    fake = FakeApple()
    settings.APPLE_SIGN_IN = load_apple_sign_in_configuration(ENVIRONMENT)
    mock = httpx.MockTransport(fake)
    monkeypatch.setattr(
        httpx.HTTPTransport,
        "handle_request",
        lambda _self, request: mock.handle_request(request),  # pyright: ignore[reportUnknownLambdaType, reportUnknownArgumentType]
    )
    return fake


def _post(user: User, body: object = None) -> tuple[int, str]:
    response = force_authenticated_client(user=user).post(
        PATH, {"authorization_code": CODE} if body is None else body, format="json"
    )
    code = response.json()["code"] if response.content else ""
    return response.status_code, code


@pytest.mark.django_db
def test_a_revocation_exchanges_the_code_and_revokes_the_refresh_token(
    apple: FakeApple,
) -> None:
    """AC7, AC8, AC10."""
    user = create_test_user()

    assert _post(user) == (204, "")

    [(exchange_url, exchange), (revoke_url, revoke)] = apple.calls
    assert exchange_url == "POST https://appleid.apple.com/auth/token"
    assert revoke_url == "POST https://appleid.apple.com/auth/revoke"
    secret = exchange.pop("client_secret")
    assert revoke.pop("client_secret") == secret
    assert exchange == {
        "client_id": "app.tailtag",
        "code": CODE,
        "grant_type": "authorization_code",
    }
    assert revoke == {
        "client_id": "app.tailtag",
        "token": REFRESH,
        "token_type_hint": "refresh_token",
    }
    claims = jwt.decode(
        secret,
        KEY.public_key(),
        algorithms=["ES256"],
        audience="https://appleid.apple.com",
    )
    assert jwt.get_unverified_header(secret)["kid"] == KEY_ID
    assert (claims["iss"], claims["sub"]) == (TEAM_ID, "app.tailtag")
    assert 0 < claims["exp"] - claims["iat"] <= 600
    # The account stays, and nothing about Apple is stored.
    assert User.objects.filter(pk=user.pk).exists()
    assert not UnfinishedAccountDeletion.objects.exists()


@pytest.mark.django_db
def test_the_access_token_is_revoked_when_apple_returns_no_refresh_token(
    apple: FakeApple,
) -> None:
    apple.exchange = [httpx.Response(200, json={"access_token": ACCESS})]

    assert _post(create_test_user()) == (204, "")

    form = apple.calls[1][1]
    assert (form["token"], form["token_type_hint"]) == (ACCESS, "access_token")


def _error(status: int, error: str) -> httpx.Response:
    return httpx.Response(status, json={"error": error, "detail": APPLE_TEXT})


@pytest.mark.django_db
@pytest.mark.parametrize(
    ("exchange", "expected"),
    [
        (_error(400, "invalid_grant"), (400, "apple_code_invalid")),
        # TailTag's own fault, so another code cannot help the player.
        (_error(400, "invalid_client"), (503, "apple_revocation_unavailable")),
        (_error(500, "server_error"), (503, "apple_revocation_unavailable")),
        (httpx.ReadTimeout, (503, "apple_revocation_unavailable")),
        (httpx.Response(200, text="x"), (503, "apple_revocation_unavailable")),
    ],
    ids=["rejected-code", "rejected-client", "apple-error", "timeout", "no-token"],
)
def test_a_failed_exchange_is_not_repeated(
    apple: FakeApple, exchange: Reply, expected: tuple[int, str]
) -> None:
    """AC9, AC11."""
    apple.exchange = [exchange]

    assert _post(create_test_user()) == expected
    assert apple.paths == ["token"]


@pytest.mark.django_db
@pytest.mark.parametrize(
    ("replies", "status"),
    [
        ([httpx.ReadTimeout, httpx.Response(200)], 204),
        ([httpx.Response(500), httpx.Response(503)], 503),
    ],
    ids=["second-try-works", "both-fail"],
)
def test_a_failed_revocation_is_tried_one_more_time(
    apple: FakeApple, replies: list[Reply], status: int
) -> None:
    """AC9."""
    apple.revoke = replies

    assert _post(create_test_user())[0] == status
    assert apple.paths == ["token", "revoke", "revoke"]


def test_a_late_retry_is_skipped_to_fit_inside_the_app_deadline(
    apple: FakeApple, monkeypatch: pytest.MonkeyPatch
) -> None:
    """The app aborts a JSON request after 15 s, before the 30 s worker limit."""
    configuration = AppleSignInConfiguration(PRIVATE_KEY, KEY_ID, TEAM_ID)
    apple.revoke = [httpx.Response(500), httpx.Response(200)]
    clock = iter([100.0, 100.1 + APPLE_RETRY_LATEST_START_SECONDS])
    monkeypatch.setattr(
        apple_tokens,
        "time",
        SimpleNamespace(time=time.time, monotonic=lambda: next(clock)),
    )

    with pytest.raises(AppleUnavailable):
        AppleRestTokenRevoker(configuration).revoke(CODE)

    limits = APPLE_TIMEOUT.as_dict()
    assert apple.paths == ["token", "revoke"]
    assert apple.timeouts == [limits] * 2
    # TCP and TLS each get the connect limit; headers and body the write limit.
    phases = [*limits.values(), limits["connect"], limits["write"]]
    assert sum(phase or 1000 for phase in phases) == APPLE_CALL_MAX_SECONDS
    assert APPLE_RETRY_LATEST_START_SECONDS + APPLE_CALL_MAX_SECONDS < 15
    assert 2 * APPLE_CALL_MAX_SECONDS < 15


@pytest.mark.django_db
def test_a_blocked_account_reaches_no_apple_call(apple: FakeApple) -> None:
    """AC12."""
    staff = create_test_user()
    User.objects.filter(pk=staff.pk).update(is_staff=True)
    staff.refresh_from_db()

    assert _post(staff) == (409, "account_deletion_blocked")
    assert apple.calls == []


@pytest.mark.django_db
def test_a_database_failure_before_the_call_is_unavailable(
    apple: FakeApple, monkeypatch: pytest.MonkeyPatch
) -> None:
    """AC11, AC31: it is the documented 503 with one outcome, not a 500."""
    outcomes: list[tuple[object, ...]] = []

    def fail(_user: User) -> bool:
        raise OperationalError("connection-sentinel")

    def record(*outcome: object) -> None:
        outcomes.append(outcome)

    monkeypatch.setattr("accounts.apple_revocation.is_deletion_blocked", fail)
    monkeypatch.setattr("accounts.apple_revocation.record_outcome", record)

    assert _post(create_test_user()) == (503, "apple_revocation_unavailable")
    assert apple.calls == []
    assert outcomes == [
        (Signal.APPLE_REVOCATION, Outcome.FAILED, Reason.DATABASE_UNAVAILABLE)
    ]


@pytest.mark.django_db
def test_an_anonymous_request_reaches_no_apple_call(apple: FakeApple) -> None:
    response = Client().post(
        PATH, {"authorization_code": CODE}, content_type="application/json"
    )

    assert response.status_code == 401
    assert apple.calls == []


@pytest.mark.django_db
@pytest.mark.parametrize(
    "body", [{}, [], {"authorization_code": ""}, {"authorization_code": "x" * 1025}]
)
def test_a_malformed_body_reaches_no_apple_call(apple: FakeApple, body: object) -> None:
    assert _post(create_test_user(), body) == (400, "apple_code_invalid")
    assert apple.calls == []


@pytest.mark.django_db
def test_without_a_key_revocation_is_unavailable(settings: SettingsWrapper) -> None:
    """AC16. The deletion code never reads the Apple key."""
    settings.APPLE_SIGN_IN = None

    assert _post(create_test_user()) == (503, "apple_revocation_unavailable")


def _succeed(_apple: FakeApple) -> None: ...


def _reject_code(apple: FakeApple) -> None:
    apple.exchange = [_error(400, "invalid_grant")]


def _reject_client(apple: FakeApple) -> None:
    apple.exchange = [_error(400, "invalid_client")]


def _block(apple: FakeApple) -> None:
    User.objects.update(is_staff=True)


def _remove_key(apple: FakeApple) -> None:
    django_settings.APPLE_SIGN_IN = None


def _fail_unexpectedly(apple: FakeApple) -> None:
    # An error that no code expects, with the whole request in its message.
    apple.exchange = [RuntimeError]


def _break_connection(apple: FakeApple) -> None:
    apple.revoke = [httpx.ConnectError, httpx.ConnectError]


@pytest.mark.django_db
@pytest.mark.parametrize(
    ("prepare", "outcome"),
    [
        (_succeed, ("succeeded", None)),
        (_reject_code, ("rejected", "apple_code_rejected")),
        (_reject_client, ("failed", "apple_client_rejected")),
        (_break_connection, ("failed", "apple_unavailable")),
        (_block, ("rejected", "blocked")),
        (_remove_key, ("failed", "revocation_not_configured")),
        (_fail_unexpectedly, ("failed", "other")),
    ],
)
def test_one_outcome_and_no_secret_reaches_logs_sentry_or_the_response(
    apple: FakeApple,
    prepare: Callable[[FakeApple], None],
    outcome: tuple[str, str | None],
) -> None:
    """AC13, AC31."""
    user = create_test_user()
    prepare(apple)
    user.refresh_from_db()
    with (
        sentry_capturing(identity(), traces_sample_rate=1.0) as transport,
        capture_json_stdout() as stdout,
    ):
        with sentry_sdk.start_transaction(name="synthetic-revocation"):
            response = force_authenticated_client(user=user).post(
                PATH, {"authorization_code": CODE}, format="json"
            )
        sentry_sdk.capture_message("synthetic-event-after-the-call")
        sentry_sdk.flush()

    records = [json.loads(line) for line in stdout.text.splitlines() if line]
    signals = [
        (record["tailtag_outcome"], record.get("tailtag_reason"))
        for record in records
        if record.get("event") == "tailtag.accounts.apple_revocation"
    ]
    assert signals == [outcome]
    emitted = transport.serialized() + stdout.text + response.content.decode()
    client_secret = "no-call-was-made"
    if apple.calls:
        # Sentry saw the calls, so the checks below mean something.
        assert "appleid.apple.com" in emitted
        client_secret = apple.calls[0][1]["client_secret"]
    for secret in (
        CODE,
        REFRESH,
        ACCESS,
        APPLE_TEXT,
        client_secret,
        PRIVATE_KEY.splitlines()[1],
        KEY_ID,
        TEAM_ID,
        user.clerk_user_id,
    ):
        assert secret not in emitted


def test_the_configuration_loads_whole_or_not_at_all() -> None:
    """AC15, AC16."""
    assert load_apple_sign_in_configuration({}) is None
    assert load_apple_sign_in_configuration(dict.fromkeys(ENVIRONMENT, "")) is None
    configuration = load_apple_sign_in_configuration(ENVIRONMENT)
    assert configuration is not None
    assert configuration == AppleSignInConfiguration(PRIVATE_KEY, KEY_ID, TEAM_ID)
    shown = repr(configuration) + repr(AppleRestTokenRevoker(configuration))
    for secret in (PRIVATE_KEY.splitlines()[1], KEY_ID, TEAM_ID):
        assert secret not in shown


@pytest.mark.parametrize(
    ("name", "value"),
    [
        ("APPLE_SIGN_IN_PRIVATE_KEY", None),
        ("APPLE_SIGN_IN_KEY_ID", None),
        ("APPLE_SIGN_IN_TEAM_ID", ""),
        ("APPLE_SIGN_IN_KEY_ID", "short-sentinel"),
        ("APPLE_SIGN_IN_PRIVATE_KEY", "pem-sentinel"),
        (
            "APPLE_SIGN_IN_PRIVATE_KEY",
            _pem(rsa.generate_private_key(public_exponent=65537, key_size=2048)),
        ),
        (
            "APPLE_SIGN_IN_PRIVATE_KEY",
            _pem(ec.generate_private_key(ec.SECP384R1())),
        ),
    ],
    ids=[
        "no-key",
        "no-key-id",
        "empty-team",
        "bad-id",
        "not-pem",
        "rsa",
        "wrong-curve",
    ],
)
def test_a_partial_or_malformed_configuration_stops_startup(
    name: str, value: str | None
) -> None:
    """AC16."""
    environment = {key: item for key, item in ENVIRONMENT.items() if key != name}
    if value is not None:
        environment[name] = value

    with pytest.raises(ImproperlyConfigured) as raised:
        load_apple_sign_in_configuration(environment)

    assert str(raised.value) == f"Invalid environment variable: {name}"
