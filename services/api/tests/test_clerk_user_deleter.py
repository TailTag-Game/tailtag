"""The Clerk Backend API boundary used by account deletion (#555, AC1)."""

from __future__ import annotations

import httpx
import pytest
from django.core.exceptions import ImproperlyConfigured
from pytest_django.fixtures import SettingsWrapper

from accounts.clerk_users import (
    CLERK_DELETE_MAX_SECONDS,
    CLERK_DELETE_TIMEOUT,
    AccountDeletionNotConfigured,
    ClerkBackendUserDeleter,
    ClerkUserDeletionFailed,
    get_clerk_user_deleter,
)
from config.settings.clerk import load_clerk_secret_key

SECRET = "sk_test_secret_sentinel"
SUBJECT = "user_subject_sentinel"


def _deleter(handler: httpx.MockTransport) -> ClerkBackendUserDeleter:
    client = httpx.Client(transport=handler, timeout=CLERK_DELETE_TIMEOUT)
    return ClerkBackendUserDeleter(SECRET, client=client)


def test_the_clerk_call_is_bounded_well_inside_the_worker_timeout() -> None:
    phases = CLERK_DELETE_TIMEOUT.as_dict().values()
    assert all(isinstance(limit, float) for limit in phases)
    assert (
        sum(limit for limit in phases if limit is not None) <= CLERK_DELETE_MAX_SECONDS
    )


def test_delete_calls_the_user_endpoint_once_with_the_secret() -> None:
    seen: list[httpx.Request] = []

    def handler(request: httpx.Request) -> httpx.Response:
        seen.append(request)
        return httpx.Response(
            200, json={"id": SUBJECT, "deleted": True, "object": "user"}
        )

    _deleter(httpx.MockTransport(handler)).delete(SUBJECT)

    assert len(seen) == 1
    assert seen[0].method == "DELETE"
    assert seen[0].url.path == f"/v1/users/{SUBJECT}"
    assert seen[0].headers["authorization"] == f"Bearer {SECRET}"
    assert seen[0].extensions["timeout"] == CLERK_DELETE_TIMEOUT.as_dict()


def test_a_user_that_is_already_gone_counts_as_deleted() -> None:
    def handler(_request: httpx.Request) -> httpx.Response:
        return httpx.Response(
            404,
            json={"errors": [{"code": "resource_not_found", "message": "Not found"}]},
        )

    _deleter(httpx.MockTransport(handler)).delete(SUBJECT)


@pytest.mark.parametrize("status", [401, 422, 429, 500, 503])
def test_other_statuses_fail_once_without_retry_or_secrets(status: int) -> None:
    calls: list[httpx.Request] = []

    def handler(request: httpx.Request) -> httpx.Response:
        calls.append(request)
        return httpx.Response(
            status, json={"errors": [{"code": "x", "message": f"{SECRET} {SUBJECT}"}]}
        )

    with pytest.raises(ClerkUserDeletionFailed) as raised:
        _deleter(httpx.MockTransport(handler)).delete(SUBJECT)

    assert len(calls) == 1
    assert raised.value.__cause__ is None
    for secret in (SECRET, SUBJECT):
        assert secret not in str(raised.value)
        assert secret not in repr(raised.value)


def test_a_network_failure_fails_without_the_url() -> None:
    def handler(request: httpx.Request) -> httpx.Response:
        raise httpx.ConnectError(f"cannot reach {request.url}", request=request)

    with pytest.raises(ClerkUserDeletionFailed) as raised:
        _deleter(httpx.MockTransport(handler)).delete(SUBJECT)

    assert SUBJECT not in str(raised.value)
    assert raised.value.__cause__ is None


def test_the_deleter_repr_hides_the_secret() -> None:
    assert SECRET not in repr(ClerkBackendUserDeleter(SECRET))


def test_no_configured_key_makes_deletion_unavailable(
    settings: SettingsWrapper,
) -> None:
    settings.CLERK_SECRET_KEY = None
    with pytest.raises(AccountDeletionNotConfigured):
        get_clerk_user_deleter()


@pytest.mark.parametrize(
    ("environment", "expected"),
    [
        ({}, None),
        ({"CLERK_AUTHENTICATION_ENABLED": "true"}, None),
        ({"CLERK_AUTHENTICATION_ENABLED": "true", "CLERK_SECRET_KEY": SECRET}, SECRET),
    ],
    ids=["disabled", "enabled-without-key", "enabled-with-key"],
)
def test_the_secret_key_loader_accepts(
    environment: dict[str, str], expected: str | None
) -> None:
    assert load_clerk_secret_key(environment) == expected


@pytest.mark.parametrize(
    "environment",
    [
        {"CLERK_SECRET_KEY": SECRET},
        {"CLERK_AUTHENTICATION_ENABLED": "false", "CLERK_SECRET_KEY": SECRET},
        {"CLERK_AUTHENTICATION_ENABLED": "true", "CLERK_SECRET_KEY": ""},
        {"CLERK_AUTHENTICATION_ENABLED": "true", "CLERK_SECRET_KEY": "pk_test_public"},
        {"CLERK_AUTHENTICATION_ENABLED": "true", "CLERK_SECRET_KEY": "sk_test_ bad"},
    ],
    ids=["implicitly-disabled", "disabled", "empty", "publishable-key", "whitespace"],
)
def test_the_secret_key_loader_rejects_without_echoing(
    environment: dict[str, str],
) -> None:
    with pytest.raises(ImproperlyConfigured) as raised:
        load_clerk_secret_key(environment)

    assert str(raised.value) == "Invalid environment variable: CLERK_SECRET_KEY"
