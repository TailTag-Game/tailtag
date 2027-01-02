"""Acceptance contract for the public feature flag read (#548)."""

from __future__ import annotations

from collections.abc import Mapping
from typing import Any, cast

import pytest
import yaml
from django.db import DatabaseError
from django.http import HttpRequest
from django.test import Client
from pytest import MonkeyPatch

from authentication.clerk import ClerkSessionVerifier, VerifiedClerkIdentity
from feature_flags.models import FeatureFlag
from tests.authentication_support import TEST_CLERK_CONFIGURATION

URL = "/api/feature-flags/"


def _set_passkeys(*, enabled: bool) -> None:
    FeatureFlag.objects.filter(key="passkeys_enabled").update(enabled=enabled)


@pytest.mark.django_db
@pytest.mark.parametrize(
    "authorization",
    [
        pytest.param(None, id="no-header"),
        # With no authentication class, no Bearer token is ever checked, so
        # one stands for a valid and a stale token alike.
        pytest.param("Bearer any-session", id="bearer"),
        pytest.param("Basic not-a-bearer", id="malformed-header"),
    ],
)
def test_any_caller_reads_only_the_public_flags_without_authentication(
    monkeypatch: MonkeyPatch, authorization: str | None
) -> None:
    """A stale token must not hide passkeys, and Clerk is never consulted."""
    monkeypatch.setattr(
        "django.conf.settings.CLERK_AUTHENTICATION", TEST_CLERK_CONFIGURATION
    )
    verified: list[HttpRequest] = []

    def verify(_: ClerkSessionVerifier, request: HttpRequest) -> VerifiedClerkIdentity:
        verified.append(request)
        return VerifiedClerkIdentity(subject="user_should_not_be_resolved")

    monkeypatch.setattr(ClerkSessionVerifier, "verify", verify)
    _set_passkeys(enabled=True)
    FeatureFlag.objects.create(key="server_only_flag", enabled=True)
    headers = {} if authorization is None else {"Authorization": authorization}

    response = Client().get(URL, headers=headers)

    assert response.status_code == 200
    assert response.json() == {
        "passkeys_enabled": True,
        "terms_required": False,
        "notifications_enabled": False,
    }
    assert response["Cache-Control"] == "no-store"
    assert verified == []


@pytest.mark.django_db
def test_each_read_returns_the_stored_value_and_a_missing_row_reads_as_off() -> None:
    """An admin change shows on the next read, and no row fails closed."""
    client = Client()
    _set_passkeys(enabled=True)
    assert client.get(URL).json() == {
        "passkeys_enabled": True,
        "terms_required": False,
        "notifications_enabled": False,
    }

    _set_passkeys(enabled=False)
    assert client.get(URL).json() == {
        "passkeys_enabled": False,
        "terms_required": False,
        "notifications_enabled": False,
    }

    FeatureFlag.objects.filter(key="passkeys_enabled").delete()
    response = client.get(URL)
    assert response.status_code == 200
    assert response.json() == {
        "passkeys_enabled": False,
        "terms_required": False,
        "notifications_enabled": False,
    }


@pytest.mark.django_db
@pytest.mark.parametrize("method", ["post", "put", "patch", "delete"])
def test_write_methods_are_not_allowed_and_change_no_flag(method: str) -> None:
    _set_passkeys(enabled=False)

    response = getattr(Client(), method)(URL, data={"passkeys_enabled": True})

    assert response.status_code == 405
    assert FeatureFlag.objects.get(key="passkeys_enabled").enabled is False


@pytest.mark.django_db
def test_a_database_error_returns_no_flag_value(monkeypatch: MonkeyPatch) -> None:
    def fail(*_: object, **__: object) -> None:
        raise DatabaseError

    monkeypatch.setattr(FeatureFlag.objects, "filter", fail)

    response = Client(raise_request_exception=False).get(URL)

    assert response.status_code == 500
    assert b"passkeys_enabled" not in response.content


def test_openapi_documents_a_public_closed_flag_response(client: Client) -> None:
    schema = cast(dict[str, Any], yaml.safe_load(client.get("/api/schema/").content))
    path = cast(Mapping[str, Any], schema["paths"][URL])

    assert set(path) == {"get"}
    operation = cast(Mapping[str, Any], path["get"])
    assert operation["operationId"] == "feature_flags_retrieve"
    assert operation["security"] == []
    body = cast(
        Mapping[str, Any], operation["responses"]["200"]["content"]["application/json"]
    )
    response_schema = cast(Mapping[str, Any], body["schema"])
    assert response_schema == {
        "type": "object",
        "properties": {
            "passkeys_enabled": {"type": "boolean"},
            "terms_required": {"type": "boolean"},
            "notifications_enabled": {"type": "boolean"},
        },
        "required": ["passkeys_enabled", "terms_required", "notifications_enabled"],
        "additionalProperties": False,
    }
