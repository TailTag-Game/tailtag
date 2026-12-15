"""Health endpoint behavior."""

from __future__ import annotations

import json
import os
from pathlib import Path
from typing import NoReturn, Self, cast

import pytest
from django.conf import settings
from django.core.exceptions import ImproperlyConfigured
from django.db import DatabaseError
from django.test import Client, RequestFactory, override_settings
from pytest import MonkeyPatch

from authentication.clerk import ClerkVerificationConfiguration
from config import build_identity, replacement_target_binding
from config.settings.media import S3MediaConfiguration
from health.configuration import validate_configuration
from health.views import ready as readiness_view
from tests.clerk_settings_contract import (
    valid_clerk_public_key as _valid_clerk_public_key,  # noqa: F401  # pyright: ignore[reportUnusedImport]
)

SOURCE_SHA = "c070f413eec1518459f1fef21b471642765a54e9"
DEPLOYMENT_ID = "93de11d6-714f-405a-b931-a9b567d5ec1e"
SECOND_SOURCE_SHA = "d" * 40
SECOND_DEPLOYMENT_ID = "1b6a4b35-4e94-4775-a4b9-304205c75786"
SENSITIVE_DIAGNOSTIC = "health-private-diagnostic-secret"
REBUILD_PROJECT = "a1111111-1111-4111-8111-111111111111"
REBUILD_DEVELOPMENT = "22222222-2222-4222-8222-222222222222"
REBUILD_STAGING = "33333333-3333-4333-8333-333333333333"
REBUILD_API = "d4444444-4444-4444-8444-444444444444"
REBUILD_POSTGRES = "55555555-5555-4555-8555-555555555555"
OLD_PROJECT = "66666666-6666-4666-8666-666666666666"
RENDER_DEVELOPMENT_CUSTOM_HOST = "dev.tailtag.app"
DEVELOPMENT_CANDIDATE_ORIGIN = f"https://{RENDER_DEVELOPMENT_CUSTOM_HOST}"
RAILWAY_DEVELOPMENT_HOST_EXAMPLE = "synthetic-development-api.up.railway.app"
DEVELOPMENT_CLERK_PORTAL_ORIGIN = "https://holy-lioness-3896.accounts.dev"

DEPLOYED_MEDIA_CONFIGURATION = S3MediaConfiguration(
    endpoint_url="https://media.example.test",
    bucket_name="test-media-bucket",
    region="auto",
    access_key_id="test-access-key",
    secret_access_key="test-secret-key",
)
DEPLOYED_STORAGE_OPTIONS: dict[str, object] = {
    "endpoint_url": DEPLOYED_MEDIA_CONFIGURATION.endpoint_url,
    "bucket_name": DEPLOYED_MEDIA_CONFIGURATION.bucket_name,
    "region": DEPLOYED_MEDIA_CONFIGURATION.region,
    "access_key_id": DEPLOYED_MEDIA_CONFIGURATION.access_key_id,
    "secret_access_key": DEPLOYED_MEDIA_CONFIGURATION.secret_access_key,
    "url_expiry_seconds": 600,
}
DEPLOYED_STORAGES: dict[str, dict[str, object]] = {
    "default": {
        "BACKEND": "media.storage.S3MediaStorage",
        "OPTIONS": DEPLOYED_STORAGE_OPTIONS,
    },
    "staticfiles": {
        "BACKEND": "whitenoise.storage.CompressedManifestStaticFilesStorage",
    },
}
LOCAL_STORAGES: dict[str, dict[str, object]] = {
    "default": {
        "BACKEND": "django.core.files.storage.FileSystemStorage",
        "OPTIONS": {"location": "/tmp/tailtag-test-media", "base_url": "/media/"},
    },
    "staticfiles": {
        "BACKEND": "django.contrib.staticfiles.storage.StaticFilesStorage",
    },
}
LOCAL_STORAGE_WITHOUT_OPTIONS: dict[str, dict[str, object]] = {
    "default": {"BACKEND": "django.core.files.storage.InMemoryStorage"},
    "staticfiles": {
        "BACKEND": "django.contrib.staticfiles.storage.StaticFilesStorage",
    },
}


def write_build_identity(path: Path, source_sha: str = SOURCE_SHA) -> None:
    """Create the immutable artifact consumed through the canonical #201 loader."""
    path.write_text(json.dumps({"source_sha": source_sha}))


def configure_replacement_runtime(
    monkeypatch: MonkeyPatch, *, environment: str
) -> None:
    """Pin synthetic Render services and hosts for actual deployed readiness."""
    for name in list(os.environ):
        if name.startswith("RAILWAY_"):
            monkeypatch.delenv(name)
    monkeypatch.setattr(
        replacement_target_binding,
        "_EXPECTED_RENDER_DIGESTS",
        {
            "development": replacement_target_binding.fingerprint_render_service(
                "development", RENDER_DEVELOPMENT_SERVICE
            ),
            "staging": replacement_target_binding.fingerprint_render_service(
                "staging", RENDER_STAGING_SERVICE
            ),
        },
    )
    monkeypatch.setattr(
        replacement_target_binding,
        "_EXPECTED_RENDER_HOST_DIGESTS",
        {
            "development": replacement_target_binding.fingerprint_render_hostname(
                "development", RENDER_DEVELOPMENT_CUSTOM_HOST
            ),
            "staging": replacement_target_binding.fingerprint_render_hostname(
                "staging", RENDER_STAGING_HOST
            ),
        },
    )
    monkeypatch.setenv("RENDER", "true")
    monkeypatch.setenv(
        "RENDER_SERVICE_ID",
        RENDER_STAGING_SERVICE
        if environment == "staging"
        else RENDER_DEVELOPMENT_SERVICE,
    )


def configure_staging_identity(monkeypatch: MonkeyPatch, tmp_path: Path) -> None:
    """Provide the baked artifact and the pinned Render Staging runtime."""
    metadata_path = tmp_path / "build-identity.json"
    write_build_identity(metadata_path)
    monkeypatch.setattr(build_identity, "_METADATA_PATH", metadata_path)
    monkeypatch.setenv("TAILTAG_STAGING_TARGET_PHASE", "canonical")
    configure_replacement_runtime(monkeypatch, environment="staging")


def configure_development_identity(monkeypatch: MonkeyPatch, tmp_path: Path) -> None:
    """Provide the pinned Render Development runtime with no baked artifact."""
    monkeypatch.setattr(build_identity, "_METADATA_PATH", tmp_path / "absent.json")
    configure_replacement_runtime(monkeypatch, environment="development")


def configured_development_candidate_settings(
    clerk_public_key: str,
) -> dict[str, object]:
    """Return the exact Render Development effective settings profile."""
    return {
        **configured_deployed_settings(clerk_public_key),
        "ALLOWED_HOSTS": [RENDER_DEVELOPMENT_CUSTOM_HOST],
        "CSRF_TRUSTED_ORIGINS": [f"https://{RENDER_DEVELOPMENT_CUSTOM_HOST}"],
        "CLERK_AUTHENTICATION": ClerkVerificationConfiguration(
            jwt_key=clerk_public_key,
            authorized_parties=(
                "http://localhost:3000",
                DEVELOPMENT_CLERK_PORTAL_ORIGIN,
            ),
        ),
    }


def configure_development_candidate_identity(
    monkeypatch: MonkeyPatch, tmp_path: Path
) -> None:
    """Provide the complete synthetic Render Development runtime and pin."""
    configure_development_identity(monkeypatch, tmp_path)
    write_build_identity(tmp_path / "absent.json")


def configure_local_profile(monkeypatch: MonkeyPatch) -> None:
    """Explicitly select the preserved local profile without Railway runtime data."""
    monkeypatch.setattr(settings, "SETTINGS_MODULE", "config.settings.local")
    monkeypatch.delenv("RAILWAY_ENVIRONMENT_NAME", raising=False)
    monkeypatch.delenv("RAILWAY_DEPLOYMENT_ID", raising=False)
    monkeypatch.delenv("RAILWAY_SERVICE_NAME", raising=False)


def configured_deployed_settings(clerk_public_key: str) -> dict[str, object]:
    """Return a complete effective deployed profile without contacting vendors."""
    return {
        "DEBUG": False,
        "SECRET_KEY": "test-deployed-secret-key",
        "ALLOWED_HOSTS": ["staging.tailtag.app", RENDER_STAGING_HOST],
        "CSRF_TRUSTED_ORIGINS": ["https://staging.tailtag.app"],
        "SESSION_COOKIE_SECURE": True,
        "CSRF_COOKIE_SECURE": True,
        "CLERK_AUTHENTICATION": ClerkVerificationConfiguration(
            jwt_key=clerk_public_key,
            authorized_parties=(
                "https://accounts.staging.tailtag.app",
                "https://simulator.staging.tailtag.app",
            ),
        ),
        "MEDIA_STORAGE_CONFIGURATION": DEPLOYED_MEDIA_CONFIGURATION,
        "STORAGES": DEPLOYED_STORAGES,
    }


def storage_options(**overrides: object) -> dict[str, dict[str, object]]:
    """Return deployed S3 storage with one effective-options variation."""
    return {
        **DEPLOYED_STORAGES,
        "default": {
            "BACKEND": "media.storage.S3MediaStorage",
            "OPTIONS": {**DEPLOYED_STORAGE_OPTIONS, **overrides},
        },
    }


def fail_if_called() -> NoReturn:
    """Fail when liveness attempts to reach the database."""
    message = "liveness must not access the database"
    raise AssertionError(message)


def fail_vendor_call(*_: object, **__: object) -> NoReturn:
    """Fail if a health endpoint attempts an out-of-process vendor operation."""
    raise AssertionError("health readiness must not contact a vendor")


def test_liveness_does_not_access_database(
    client: Client, monkeypatch: MonkeyPatch
) -> None:
    """Liveness is available without a database connection."""
    monkeypatch.setattr("django.db.connection.ensure_connection", fail_if_called)

    response = client.get("/health/live")

    assert response.status_code == 200
    assert response.json() == {"status": "ok"}
    assert response["Cache-Control"] == "no-store"


def test_liveness_ignores_invalid_build_identity_and_configuration(
    client: Client, monkeypatch: MonkeyPatch
) -> None:
    """AC-1/4: process liveness has no identity or configuration dependency."""

    def unavailable_identity() -> NoReturn:
        raise ValueError(SENSITIVE_DIAGNOSTIC)

    monkeypatch.setattr(build_identity, "get_identity", unavailable_identity)
    monkeypatch.setattr("django.db.connection.ensure_connection", fail_if_called)

    with override_settings(DEBUG=False, CLERK_AUTHENTICATION=None):
        response = client.get("/health/live")

    assert response.status_code == 200
    assert response.json() == {"status": "ok"}
    assert response["Cache-Control"] == "no-store"


@pytest.mark.django_db
def test_readiness_preserves_healthy_local_development_profile(
    client: Client, monkeypatch: MonkeyPatch
) -> None:
    """AC-2/3: local Development remains ready with disabled Clerk and filesystem media."""
    configure_local_profile(monkeypatch)

    with override_settings(
        DEBUG=True,
        CLERK_AUTHENTICATION=None,
        STORAGES=LOCAL_STORAGES,
    ):
        response = client.get("/health/ready")

    assert response.status_code == 200
    assert response.json() == {"status": "ok"}
    assert response["Cache-Control"] == "no-store"


@pytest.mark.django_db
@pytest.mark.parametrize(
    "storage_backend",
    (
        "django.core.files.storage.InMemoryStorage",
        "django.core.files.storage.FileSystemStorage",
    ),
    ids=("in-memory-default-options", "filesystem-default-options"),
)
def test_readiness_preserves_local_builtin_storage_defaults(
    client: Client, monkeypatch: MonkeyPatch, storage_backend: str
) -> None:
    """AC-2/3: valid local Django storage constructors need no explicit options."""
    configure_local_profile(monkeypatch)
    local_storages = {
        **LOCAL_STORAGE_WITHOUT_OPTIONS,
        "default": {"BACKEND": storage_backend},
    }

    with override_settings(
        DEBUG=True,
        CLERK_AUTHENTICATION=None,
        STORAGES=local_storages,
    ):
        response = client.get("/health/ready")

    assert response.status_code == 200
    assert response.json() == {"status": "ok"}
    assert response["Cache-Control"] == "no-store"


@pytest.mark.django_db
def test_readiness_rejects_staging_runtime_claim_from_local_settings_profile(
    client: Client,
    monkeypatch: MonkeyPatch,
    tmp_path: Path,
    valid_clerk_public_key: str,
) -> None:
    """AC-3/6: local settings cannot qualify as deployed Staging by metadata alone."""
    configure_staging_identity(monkeypatch, tmp_path)

    monkeypatch.setattr(settings, "SETTINGS_MODULE", "config.settings.local")
    with override_settings(**configured_deployed_settings(valid_clerk_public_key)):
        response = client.get("/health/ready", HTTP_HOST="staging.tailtag.app")

    assert response.status_code == 503
    assert response.json() == {"status": "unavailable"}
    assert response["Cache-Control"] == "no-store"


@pytest.mark.django_db
def test_readiness_rejects_unknown_settings_profile_even_without_runtime(
    client: Client, monkeypatch: MonkeyPatch
) -> None:
    """AC-3: an unrecognized profile cannot inherit local-development readiness."""
    monkeypatch.setattr(settings, "SETTINGS_MODULE", "config.settings.unknown")
    monkeypatch.delenv("RAILWAY_ENVIRONMENT_NAME", raising=False)
    monkeypatch.delenv("RAILWAY_DEPLOYMENT_ID", raising=False)
    monkeypatch.delenv("RAILWAY_SERVICE_NAME", raising=False)

    with override_settings(
        DEBUG=True,
        CLERK_AUTHENTICATION=None,
        STORAGES=LOCAL_STORAGES,
    ):
        response = client.get("/health/ready")

    assert response.status_code == 503
    assert response.json() == {"status": "unavailable"}
    assert response["Cache-Control"] == "no-store"


@pytest.mark.django_db
def test_readiness_rejects_malformed_enabled_clerk_configuration_in_local_profile(
    client: Client, monkeypatch: MonkeyPatch
) -> None:
    """AC-3/4: local disabled Clerk is intentional, malformed enabled Clerk is not."""
    configure_local_profile(monkeypatch)
    malformed_clerk = ClerkVerificationConfiguration(
        jwt_key="not-a-public-key",
        authorized_parties=("not-an-origin",),
    )

    with override_settings(
        DEBUG=True,
        CLERK_AUTHENTICATION=malformed_clerk,
        STORAGES=LOCAL_STORAGES,
    ):
        response = client.get("/health/ready")

    assert response.status_code == 503
    assert response.json() == {"status": "unavailable"}
    assert response["Cache-Control"] == "no-store"


@pytest.mark.django_db
def test_readiness_accepts_complete_effective_staging_configuration(
    client: Client,
    monkeypatch: MonkeyPatch,
    tmp_path: Path,
    valid_clerk_public_key: str,
) -> None:
    """AC-2/3/4: valid deployed settings use local validation plus PostgreSQL only."""
    configure_staging_identity(monkeypatch, tmp_path)
    monkeypatch.setattr(settings, "SETTINGS_MODULE", "config.settings.production")
    monkeypatch.setattr("media.storage.boto3.client", fail_vendor_call)
    monkeypatch.setattr("authentication.clerk.authenticate_request", fail_vendor_call)

    with override_settings(**configured_deployed_settings(valid_clerk_public_key)):
        response = client.get("/health/ready", HTTP_HOST="staging.tailtag.app")

    assert response.status_code == 200
    assert response.json() == {"status": "ok"}
    assert response["Cache-Control"] == "no-store"


def test_deployed_configuration_joins_actual_runtime_to_replacement_pin(
    monkeypatch: MonkeyPatch,
    tmp_path: Path,
    valid_clerk_public_key: str,
) -> None:
    """T-3: valid source/settings cannot make an unpinned runtime ready."""
    configure_staging_identity(monkeypatch, tmp_path)
    monkeypatch.setattr(settings, "SETTINGS_MODULE", "config.settings.production")

    with override_settings(**configured_deployed_settings(valid_clerk_public_key)):
        assert validate_configuration() is None

        monkeypatch.setenv("RENDER_SERVICE_ID", "srv-d0unpinned00000000000")
        with pytest.raises(ImproperlyConfigured) as caught:
            validate_configuration()

    assert str(caught.value) == "Health configuration unavailable"
    assert "srv-d0unpinned00000000000" not in str(caught.value)


@pytest.mark.django_db
def test_readiness_rejects_development_deployment_without_baked_source_sha(
    client: Client,
    monkeypatch: MonkeyPatch,
    tmp_path: Path,
    valid_clerk_public_key: str,
) -> None:
    """D-2 supersedes the prior Development exemption from baked source identity."""
    configure_development_candidate_identity(monkeypatch, tmp_path)
    (tmp_path / "absent.json").unlink()
    monkeypatch.setattr(settings, "SETTINGS_MODULE", "config.settings.production")

    with override_settings(
        **configured_development_candidate_settings(valid_clerk_public_key)
    ):
        response = client.get("/health/ready", HTTP_HOST=RENDER_DEVELOPMENT_CUSTOM_HOST)

    assert response.status_code == 503
    assert response.json() == {"status": "unavailable"}
    assert response["Cache-Control"] == "no-store"


@pytest.mark.django_db
def test_readiness_accepts_complete_replacement_development_profile(
    client: Client,
    monkeypatch: MonkeyPatch,
    tmp_path: Path,
    valid_clerk_public_key: str,
) -> None:
    """D-2: exact runtime, source, deployment and origins jointly pass."""
    configure_development_candidate_identity(monkeypatch, tmp_path)
    monkeypatch.setattr(settings, "SETTINGS_MODULE", "config.settings.production")

    with override_settings(
        **configured_development_candidate_settings(valid_clerk_public_key)
    ):
        response = client.get("/health/ready", HTTP_HOST=RENDER_DEVELOPMENT_CUSTOM_HOST)

    assert response.status_code == 200
    assert response.json() == {"status": "ok"}
    assert response["Cache-Control"] == "no-store"


@pytest.mark.django_db
@pytest.mark.parametrize(
    "overrides",
    (
        {"CLERK_AUTHENTICATION": None},
        {
            "CLERK_AUTHENTICATION": ClerkVerificationConfiguration(
                jwt_key="malformed-clerk-public-key",
                authorized_parties=("https://staging.tailtag.app",),
            )
        },
        {"STORAGES": LOCAL_STORAGES},
        {"STORAGES": storage_options(region_name="unexpected-region")},
        {"STORAGES": storage_options(url_expiry_seconds=1)},
        {"STORAGES": storage_options(unexpected_option="not-a-constructor-argument")},
        {"MEDIA_STORAGE_CONFIGURATION": None},
        {
            "MEDIA_STORAGE_CONFIGURATION": S3MediaConfiguration(
                endpoint_url="http://media.example.test",
                bucket_name="test-media-bucket",
                region="auto",
                access_key_id="test-access-key",
                secret_access_key="test-secret-key",
            )
        },
        {
            "MEDIA_STORAGE_CONFIGURATION": S3MediaConfiguration(
                endpoint_url="https://media.example.test",
                bucket_name="contradictory-bucket",
                region="auto",
                access_key_id="test-access-key",
                secret_access_key="test-secret-key",
            )
        },
        {"DEBUG": True},
        {"ALLOWED_HOSTS": ["*"]},
        {"ALLOWED_HOSTS": ["staging.tailtag.app", "https://malformed.example"]},
        {"ALLOWED_HOSTS": ["staging.tailtag.app", "bad_host.example"]},
        {"CSRF_TRUSTED_ORIGINS": ["http://staging.tailtag.app"]},
    ),
    ids=(
        "disabled-clerk",
        "malformed-clerk-key",
        "filesystem-storage",
        "contradictory-region-name",
        "invalid-read-url-expiry",
        "unexpected-storage-option",
        "missing-media-configuration",
        "malformed-media-endpoint",
        "contradictory-media-options",
        "debug-enabled",
        "wildcard-host",
        "url-like-host",
        "invalid-dns-host",
        "insecure-csrf-origin",
    ),
)
def test_readiness_fails_closed_for_unsafe_effective_deployed_settings(
    client: Client,
    monkeypatch: MonkeyPatch,
    tmp_path: Path,
    overrides: dict[str, object],
    valid_clerk_public_key: str,
) -> None:
    """AC-2/3/4: one unsafe deployed setting denies ordinary API readiness."""
    configure_staging_identity(monkeypatch, tmp_path)
    monkeypatch.setattr(settings, "SETTINGS_MODULE", "config.settings.production")
    configured = configured_deployed_settings(valid_clerk_public_key)
    configured.update(overrides)

    with override_settings(**configured):
        response = client.get("/health/ready", HTTP_HOST="staging.tailtag.app")

    assert response.status_code == 503
    assert response.json() == {"status": "unavailable"}
    assert response["Cache-Control"] == "no-store"


def test_direct_readiness_hides_empty_effective_secret_key(
    monkeypatch: MonkeyPatch,
    tmp_path: Path,
    valid_clerk_public_key: str,
) -> None:
    """AC-3/9: invalid settings deny readiness before middleware can sign a response."""
    configure_staging_identity(monkeypatch, tmp_path)
    monkeypatch.setattr(settings, "SETTINGS_MODULE", "config.settings.production")
    configured = configured_deployed_settings(valid_clerk_public_key)
    configured["SECRET_KEY"] = ""

    with override_settings(**configured):
        response = readiness_view(RequestFactory().get("/health/ready"))

    assert response.status_code == 503
    assert json.loads(response.content) == {"status": "unavailable"}
    assert response["Cache-Control"] == "no-store"


@pytest.mark.django_db
def test_readiness_rejects_malformed_effective_clerk_authorized_party(
    client: Client,
    monkeypatch: MonkeyPatch,
    tmp_path: Path,
    valid_clerk_public_key: str,
) -> None:
    """AC-3/4: deployed Clerk validation reuses the existing origin parser."""
    configure_staging_identity(monkeypatch, tmp_path)
    monkeypatch.setattr(settings, "SETTINGS_MODULE", "config.settings.production")
    configured = configured_deployed_settings(valid_clerk_public_key)
    configured["CLERK_AUTHENTICATION"] = ClerkVerificationConfiguration(
        jwt_key=valid_clerk_public_key,
        authorized_parties=("not an origin",),
    )

    with override_settings(**configured):
        response = client.get("/health/ready", HTTP_HOST="staging.tailtag.app")

    assert response.status_code == 503
    assert response.json() == {"status": "unavailable"}
    assert response["Cache-Control"] == "no-store"


@pytest.mark.django_db
@pytest.mark.parametrize(
    ("field", "value"),
    (
        ("ENGINE", "django.db.backends.sqlite3"),
        ("NAME", ""),
        ("HOST", ""),
    ),
    ids=("wrong-engine", "missing-name", "missing-host"),
)
def test_readiness_rejects_invalid_effective_postgresql_configuration(
    client: Client,
    monkeypatch: MonkeyPatch,
    field: str,
    value: str,
) -> None:
    """AC-2/3: readiness validates the PostgreSQL configuration it will use."""
    configure_local_profile(monkeypatch)
    database = {**settings.DATABASES["default"], field: value}

    with override_settings(
        DEBUG=True,
        CLERK_AUTHENTICATION=None,
        STORAGES=LOCAL_STORAGES,
        DATABASES={"default": database},
    ):
        response = client.get("/health/ready")

    assert response.status_code == 503
    assert response.json() == {"status": "unavailable"}
    assert response["Cache-Control"] == "no-store"


@pytest.mark.django_db
def test_readiness_returns_success_when_postgresql_is_available(
    client: Client, monkeypatch: MonkeyPatch
) -> None:
    """Readiness succeeds after Django connects to PostgreSQL."""
    # CI imports production settings; this regression case intentionally exercises
    # the preserved local profile rather than inheriting that global selection.
    configure_local_profile(monkeypatch)
    with override_settings(
        DEBUG=True,
        CLERK_AUTHENTICATION=None,
        STORAGES=LOCAL_STORAGES,
    ):
        response = client.get("/health/ready")

    assert response.status_code == 200
    assert response.json() == {"status": "ok"}
    assert response["Cache-Control"] == "no-store"


@pytest.mark.django_db
def test_readiness_hides_database_failure(
    client: Client, monkeypatch: MonkeyPatch
) -> None:
    """Readiness returns a generic unavailable response when its query fails."""

    class FailingCursor:
        """Minimal cursor context that fails only when executing the health query."""

        def __enter__(self) -> Self:
            return self

        def __exit__(self, *_: object) -> None:
            return None

        def execute(self, _: str) -> NoReturn:
            raise DatabaseError("health query failed")

    monkeypatch.setattr("django.db.connection.cursor", FailingCursor)
    configure_local_profile(monkeypatch)
    with override_settings(
        DEBUG=True,
        CLERK_AUTHENTICATION=None,
        STORAGES=LOCAL_STORAGES,
    ):
        response = client.get("/health/ready")

    assert response.status_code == 503
    assert response.json() == {"status": "unavailable"}
    assert response["Cache-Control"] == "no-store"


@pytest.mark.django_db
def test_readiness_hides_database_connection_failure(
    client: Client, monkeypatch: MonkeyPatch
) -> None:
    """AC-2/9: connection establishment errors stay a fixed unavailable response."""

    def unavailable_connection() -> NoReturn:
        raise DatabaseError(SENSITIVE_DIAGNOSTIC)

    monkeypatch.setattr(
        "django.db.connection.ensure_connection", unavailable_connection
    )
    configure_local_profile(monkeypatch)
    with override_settings(
        DEBUG=True,
        CLERK_AUTHENTICATION=None,
        STORAGES=LOCAL_STORAGES,
    ):
        response = client.get("/health/ready")

    assert response.status_code == 503
    assert response.json() == {"status": "unavailable"}
    assert response["Cache-Control"] == "no-store"
    assert SENSITIVE_DIAGNOSTIC not in response.content.decode()


@pytest.mark.parametrize(
    ("source_sha", "deployment_id"),
    (
        (SOURCE_SHA, DEPLOYMENT_ID),
        (SECOND_SOURCE_SHA, SECOND_DEPLOYMENT_ID),
    ),
)
def test_identity_returns_only_the_canonical_safe_tuple(
    client: Client,
    monkeypatch: MonkeyPatch,
    source_sha: str,
    deployment_id: str,
) -> None:
    """AC-6/7/9: identity mirrors #201's live tuple without extra metadata."""
    observed_calls: list[object] = []

    def identity() -> dict[str, str]:
        observed_calls.append(None)
        return {
            "source_sha": source_sha,
            "deployment_id": deployment_id,
            "environment": "staging",
        }

    monkeypatch.setattr(build_identity, "get_identity", identity)
    monkeypatch.setattr("django.db.connection.ensure_connection", fail_if_called)

    response = client.get("/health/identity")

    assert response.status_code == 200
    assert response.json() == {
        "source_sha": source_sha,
        "deployment_id": deployment_id,
        "environment": "staging",
    }
    assert set(response.json()) == {"source_sha", "deployment_id", "environment"}
    assert "deployment_timestamp" not in response.json()
    assert response["Cache-Control"] == "no-store"
    assert observed_calls == [None]


def test_identity_hides_invalid_canonical_component_failure(
    client: Client, monkeypatch: MonkeyPatch
) -> None:
    """AC-6/9: an unreadable #201 artifact cannot expose its diagnostic publicly."""

    def unavailable_identity() -> NoReturn:
        raise ValueError(SENSITIVE_DIAGNOSTIC)

    monkeypatch.setattr(build_identity, "get_identity", unavailable_identity)
    monkeypatch.setattr("django.db.connection.ensure_connection", fail_if_called)

    response = client.get("/health/identity")

    assert response.status_code == 503
    assert response.json() == {"status": "unavailable"}
    assert response["Cache-Control"] == "no-store"
    assert SENSITIVE_DIAGNOSTIC not in response.content.decode()


def test_identity_hides_unreadable_canonical_component_failure(
    client: Client, monkeypatch: MonkeyPatch
) -> None:
    """AC-6/9: identity file access errors have the same fixed public denial."""

    def unreadable_identity() -> NoReturn:
        raise OSError(SENSITIVE_DIAGNOSTIC)

    monkeypatch.setattr(build_identity, "get_identity", unreadable_identity)

    response = client.get("/health/identity")

    assert response.status_code == 503
    assert response.json() == {"status": "unavailable"}
    assert response["Cache-Control"] == "no-store"
    assert SENSITIVE_DIAGNOSTIC not in response.content.decode()


RENDER_DEVELOPMENT_SERVICE = "srv-d0development00000000"
RENDER_STAGING_SERVICE = "srv-d0staging000000000000"
RENDER_DEVELOPMENT_HOST = "tailtag-api-development.onrender.com"
RENDER_STAGING_HOST = "tailtag-api-staging.onrender.com"
CANONICAL_STAGING_PARTIES = (
    "https://accounts.staging.tailtag.app",
    "https://simulator.staging.tailtag.app",
)


def configure_render_identity(
    monkeypatch: MonkeyPatch, tmp_path: Path, *, environment: str
) -> None:
    """Provide the baked SHA and a pinned synthetic Render service."""
    metadata_path = tmp_path / "build-identity.json"
    write_build_identity(metadata_path)
    monkeypatch.setattr(build_identity, "_METADATA_PATH", metadata_path)
    for name in (
        "RAILWAY_ENVIRONMENT_NAME",
        "RAILWAY_DEPLOYMENT_ID",
        "RAILWAY_SERVICE_NAME",
    ):
        monkeypatch.delenv(name, raising=False)
    monkeypatch.setattr(
        replacement_target_binding,
        "_EXPECTED_RENDER_DIGESTS",
        {
            "development": replacement_target_binding.fingerprint_render_service(
                "development", RENDER_DEVELOPMENT_SERVICE
            ),
            "staging": replacement_target_binding.fingerprint_render_service(
                "staging", RENDER_STAGING_SERVICE
            ),
        },
    )
    monkeypatch.setattr(
        replacement_target_binding,
        "_EXPECTED_RENDER_HOST_DIGESTS",
        {
            "development": replacement_target_binding.fingerprint_render_hostname(
                "development", RENDER_DEVELOPMENT_HOST
            ),
            "staging": replacement_target_binding.fingerprint_render_hostname(
                "staging", RENDER_STAGING_HOST
            ),
        },
    )
    monkeypatch.setenv("RENDER", "true")
    monkeypatch.setenv(
        "RENDER_SERVICE_ID",
        RENDER_STAGING_SERVICE
        if environment == "staging"
        else RENDER_DEVELOPMENT_SERVICE,
    )
    monkeypatch.setattr(settings, "SETTINGS_MODULE", "config.settings.production")


def render_settings(
    clerk_public_key: str, *, environment: str, phase: str = "candidate"
) -> dict[str, object]:
    """Return the exact effective profile for one Render environment."""
    if environment == "development":
        host = "dev.tailtag.app" if phase == "canonical" else RENDER_DEVELOPMENT_HOST
        render_host = RENDER_DEVELOPMENT_HOST
        parties: tuple[str, ...] = (
            "http://localhost:3000",
            DEVELOPMENT_CLERK_PORTAL_ORIGIN,
        )
    else:
        host = RENDER_STAGING_HOST if phase == "candidate" else "staging.tailtag.app"
        render_host = RENDER_STAGING_HOST
        parties = CANONICAL_STAGING_PARTIES
    # Render health checks send the onrender host until the custom domain is
    # verified, so canonical Render profiles allow both hosts (#409 AC14, #580 AC1).
    allowed_hosts = [host, render_host] if phase == "canonical" else [host]
    return {
        **configured_deployed_settings(clerk_public_key),
        "ALLOWED_HOSTS": allowed_hosts,
        "CSRF_TRUSTED_ORIGINS": [f"https://{host}"],
        "CLERK_AUTHENTICATION": ClerkVerificationConfiguration(
            jwt_key=clerk_public_key, authorized_parties=parties
        ),
    }


@pytest.mark.django_db
@pytest.mark.parametrize(
    ("environment", "phase", "host"),
    (
        ("development", None, RENDER_DEVELOPMENT_HOST),
        ("development", "candidate", RENDER_DEVELOPMENT_HOST),
        ("development", "canonical", "dev.tailtag.app"),
        ("development", "canonical", RENDER_DEVELOPMENT_HOST),
        ("staging", "candidate", RENDER_STAGING_HOST),
        ("staging", "canonical", "staging.tailtag.app"),
        ("staging", "canonical", RENDER_STAGING_HOST),
    ),
)
def test_readiness_accepts_complete_render_profiles(
    client: Client,
    monkeypatch: MonkeyPatch,
    tmp_path: Path,
    valid_clerk_public_key: str,
    environment: str,
    phase: str | None,
    host: str,
) -> None:
    """AC5/AC12/AC13/G14/#580: pinned service and host pass with no healthcheck host."""
    configure_render_identity(monkeypatch, tmp_path, environment=environment)
    monkeypatch.delenv("TAILTAG_STAGING_TARGET_PHASE", raising=False)
    monkeypatch.delenv("TAILTAG_DEVELOPMENT_TARGET_PHASE", raising=False)
    if phase is not None:
        env_var = (
            "TAILTAG_STAGING_TARGET_PHASE"
            if environment == "staging"
            else "TAILTAG_DEVELOPMENT_TARGET_PHASE"
        )
        monkeypatch.setenv(env_var, phase)
    monkeypatch.setattr("media.storage.boto3.client", fail_vendor_call)
    monkeypatch.setattr("authentication.clerk.authenticate_request", fail_vendor_call)

    with override_settings(
        **render_settings(
            valid_clerk_public_key,
            environment=environment,
            phase=phase or "candidate",
        )
    ):
        response = client.get("/health/ready", HTTP_HOST=host)

    assert response.status_code == 200
    assert response.json() == {"status": "ok"}


@pytest.mark.django_db
@pytest.mark.parametrize(
    "marker",
    (
        "RAILWAY_ENVIRONMENT_NAME",
        "RAILWAY_DEPLOYMENT_ID",
        "RAILWAY_SERVICE_NAME",
        "RAILWAY_PROJECT_ID",
    ),
)
def test_readiness_fails_closed_when_a_retired_host_marker_is_present(
    client: Client,
    monkeypatch: MonkeyPatch,
    tmp_path: Path,
    valid_clerk_public_key: str,
    marker: str,
) -> None:
    """#412 AC11: a valid Render profile is refused once any Railway marker exists."""
    configure_render_identity(monkeypatch, tmp_path, environment="development")
    monkeypatch.setattr("media.storage.boto3.client", fail_vendor_call)
    monkeypatch.setattr("authentication.clerk.authenticate_request", fail_vendor_call)
    profile = render_settings(valid_clerk_public_key, environment="development")

    with override_settings(**profile):
        healthy = client.get("/health/ready", HTTP_HOST=RENDER_DEVELOPMENT_HOST)
        monkeypatch.setenv(marker, "retired")
        refused = client.get("/health/ready", HTTP_HOST=RENDER_DEVELOPMENT_HOST)

    assert healthy.status_code == 200
    assert refused.status_code == 503


@pytest.mark.parametrize(
    ("environment", "runtime_override", "settings_override", "write_sha"),
    (
        (
            "development",
            {},
            {"ALLOWED_HOSTS": [RENDER_DEVELOPMENT_HOST, "healthcheck.railway.app"]},
            True,
        ),
        (
            "development",
            {},
            {"ALLOWED_HOSTS": ["other-api.onrender.com"]},
            True,
        ),
        ("development", {"RENDER_SERVICE_ID": RENDER_STAGING_SERVICE}, {}, True),
        ("development", {"RENDER_SERVICE_ID": "srv-d0unpinned00000000000"}, {}, True),
        ("development", {"TAILTAG_DEVELOPMENT_TARGET_PHASE": "preview"}, {}, True),
        ("development", {"TAILTAG_DEVELOPMENT_TARGET_PHASE": ""}, {}, True),
        ("development", {}, {}, False),
        ("staging", {}, {}, False),
        (
            "staging",
            {},
            {"authorized_parties": ("https://accounts.staging-next.tailtag.app",)},
            True,
        ),
        ("staging", {"TAILTAG_STAGING_TARGET_PHASE": "preview"}, {}, True),
    ),
    ids=(
        "railway-healthcheck-host",
        "unpinned-host",
        "other-environment-service",
        "unpinned-service",
        "development-unknown-phase",
        "development-empty-phase",
        "development-without-sha",
        "staging-without-sha",
        "staging-next-parties",
        "unknown-phase",
    ),
)
def test_readiness_denies_render_profiles_outside_the_pins(
    monkeypatch: MonkeyPatch,
    tmp_path: Path,
    valid_clerk_public_key: str,
    environment: str,
    runtime_override: dict[str, str],
    settings_override: dict[str, object],
    write_sha: bool,
) -> None:
    """AC10/AC11/AC12/AC13/G14: each Render mismatch returns the fixed failure."""
    configure_render_identity(monkeypatch, tmp_path, environment=environment)
    monkeypatch.delenv("TAILTAG_DEVELOPMENT_TARGET_PHASE", raising=False)
    monkeypatch.setenv("TAILTAG_STAGING_TARGET_PHASE", "candidate")
    if not write_sha:
        (tmp_path / "build-identity.json").unlink()
    for name, value in runtime_override.items():
        monkeypatch.setenv(name, value)
    overrides = dict(settings_override)
    effective = render_settings(valid_clerk_public_key, environment=environment)
    if "authorized_parties" in overrides:
        effective["CLERK_AUTHENTICATION"] = ClerkVerificationConfiguration(
            jwt_key=valid_clerk_public_key,
            authorized_parties=cast(
                tuple[str, ...], overrides.pop("authorized_parties")
            ),
        )
    effective.update(overrides)

    with override_settings(**effective), pytest.raises(ImproperlyConfigured) as caught:
        validate_configuration()

    assert str(caught.value) == "Health configuration unavailable"


@pytest.mark.parametrize(
    "settings_override",
    (
        {"ALLOWED_HOSTS": ["staging.tailtag.app"]},
        {"ALLOWED_HOSTS": ["staging.tailtag.app", "other-api.onrender.com"]},
        {"ALLOWED_HOSTS": ["staging.tailtag.app", RENDER_DEVELOPMENT_HOST]},
        {
            "ALLOWED_HOSTS": [
                "staging.tailtag.app",
                RENDER_STAGING_HOST,
                "other-api.onrender.com",
            ]
        },
        {"CSRF_TRUSTED_ORIGINS": [f"https://{RENDER_STAGING_HOST}"]},
    ),
    ids=(
        "staging-host-only",
        "unpinned-render-host",
        "development-render-host",
        "extra-host",
        "render-csrf-origin",
    ),
)
def test_readiness_denies_render_canonical_profiles_outside_the_pins(
    monkeypatch: MonkeyPatch,
    tmp_path: Path,
    valid_clerk_public_key: str,
    settings_override: dict[str, object],
) -> None:
    """#409 AC14: canonical Render allows exactly the public and pinned hosts."""
    configure_render_identity(monkeypatch, tmp_path, environment="staging")
    monkeypatch.setenv("TAILTAG_STAGING_TARGET_PHASE", "canonical")
    effective = render_settings(
        valid_clerk_public_key, environment="staging", phase="canonical"
    )
    effective.update(settings_override)

    with override_settings(**effective), pytest.raises(ImproperlyConfigured) as caught:
        validate_configuration()

    assert str(caught.value) == "Health configuration unavailable"


@pytest.mark.parametrize(
    "settings_override",
    (
        {"ALLOWED_HOSTS": ["dev.tailtag.app"]},
        {"ALLOWED_HOSTS": [RENDER_DEVELOPMENT_HOST]},
        {"ALLOWED_HOSTS": ["dev.tailtag.app", "other-api.onrender.com"]},
        {"ALLOWED_HOSTS": ["dev.tailtag.app", RENDER_STAGING_HOST]},
        {
            "ALLOWED_HOSTS": [
                "dev.tailtag.app",
                RENDER_DEVELOPMENT_HOST,
                "other-api.onrender.com",
            ]
        },
        {"ALLOWED_HOSTS": ["dev.tailtag.app", "dev.tailtag.app"]},
        {"CSRF_TRUSTED_ORIGINS": [f"https://{RENDER_DEVELOPMENT_HOST}"]},
        {
            "CSRF_TRUSTED_ORIGINS": [
                "https://dev.tailtag.app",
                f"https://{RENDER_DEVELOPMENT_HOST}",
            ]
        },
    ),
    ids=(
        "development-host-only",
        "render-host-only",
        "unpinned-render-host",
        "staging-render-host",
        "extra-host",
        "duplicate-development-host",
        "render-csrf-origin",
        "extra-csrf-origin",
    ),
)
def test_readiness_denies_render_development_canonical_profiles_outside_the_pins(
    monkeypatch: MonkeyPatch,
    tmp_path: Path,
    valid_clerk_public_key: str,
    settings_override: dict[str, object],
) -> None:
    """#580 AC1: canonical Render Development allows exactly dev.tailtag.app and pinned host."""
    configure_render_identity(monkeypatch, tmp_path, environment="development")
    monkeypatch.setenv("TAILTAG_DEVELOPMENT_TARGET_PHASE", "canonical")
    effective = render_settings(
        valid_clerk_public_key, environment="development", phase="canonical"
    )
    effective.update(settings_override)

    with override_settings(**effective), pytest.raises(ImproperlyConfigured) as caught:
        validate_configuration()

    assert str(caught.value) == "Health configuration unavailable"


@pytest.mark.django_db
@pytest.mark.parametrize(
    "marker",
    (("RENDER", "true"), ("RENDER_SERVICE_ID", RENDER_DEVELOPMENT_SERVICE)),
    ids=("render-flag", "render-service-id"),
)
def test_readiness_treats_render_markers_under_local_settings_as_deployed(
    client: Client, monkeypatch: MonkeyPatch, marker: tuple[str, str]
) -> None:
    """AC15: a Render instance cannot pass the local-only checks."""
    configure_local_profile(monkeypatch)
    monkeypatch.setenv(*marker)

    with override_settings(
        DEBUG=True,
        CLERK_AUTHENTICATION=None,
        STORAGES=LOCAL_STORAGES,
    ):
        response = client.get("/health/ready")

    assert response.status_code == 503
