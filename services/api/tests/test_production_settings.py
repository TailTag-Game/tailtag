"""Production settings startup validation tests."""

from __future__ import annotations

import subprocess
import sys
from collections.abc import Mapping

import pytest
from cryptography.hazmat.primitives import serialization
from cryptography.hazmat.primitives.asymmetric import ec

from tests.clerk_settings_contract import (
    INVALID_AUTHORIZED_PARTY_ORIGIN_IDS,
    INVALID_AUTHORIZED_PARTY_ORIGINS,
    UNSUPPORTED_ALGORITHM_JWT_KEY_SENTINEL,
    UNSUPPORTED_ALGORITHM_PRE_IMPORT_PATCH,
    UNSUPPORTED_ALGORITHM_REASON,
    capture_improperly_configured_subprocess_script,
)
from tests.clerk_settings_contract import (
    assert_sanitized_configuration_error as _assert_sanitized_configuration_error,
)
from tests.clerk_settings_contract import (
    non_rsa_public_key as _non_rsa_public_key,  # noqa: F401  # pyright: ignore[reportUnusedImport]
)
from tests.clerk_settings_contract import (
    valid_clerk_public_key as _valid_clerk_public_key,  # noqa: F401  # pyright: ignore[reportUnusedImport]
)
from tests.process_support import minimal_environment

REQUIRED_SETTINGS = (
    "DATABASE_URL",
    "DJANGO_SECRET_KEY",
    "DJANGO_ALLOWED_HOSTS",
    "DJANGO_CSRF_TRUSTED_ORIGINS",
    "MEDIA_STORAGE_ENDPOINT_URL",
    "MEDIA_STORAGE_BUCKET_NAME",
    "MEDIA_STORAGE_REGION",
    "MEDIA_STORAGE_ACCESS_KEY_ID",
    "MEDIA_STORAGE_SECRET_ACCESS_KEY",
)

VALID_ENVIRONMENT = {
    "DATABASE_URL": "postgresql://tailtag:password@localhost:5432/tailtag",
    "DJANGO_SECRET_KEY": "test-secret-key",
    "DJANGO_ALLOWED_HOSTS": "api.example.test,admin.example.test",
    "DJANGO_CSRF_TRUSTED_ORIGINS": "https://api.example.test,https://admin.example.test",
    "MEDIA_STORAGE_ENDPOINT_URL": "https://media.example.test",
    "MEDIA_STORAGE_BUCKET_NAME": "development-media",
    "MEDIA_STORAGE_REGION": "auto",
    "MEDIA_STORAGE_ACCESS_KEY_ID": "test-media-access-key",
    "MEDIA_STORAGE_SECRET_ACCESS_KEY": "test-" + "media-" + "secret-value",
}

MEDIA_CONFIGURATION_VALUES = tuple(
    value for name, value in VALID_ENVIRONMENT.items() if name.startswith("MEDIA_")
)


def assert_sanitized_configuration_error(
    completed: subprocess.CompletedProcess[str],
    name: str | tuple[str, ...],
    supplied_value: str,
    *additional_non_disclosable_values: str,
) -> None:
    """Also keep the supplied media configuration sentinels out of old error tests."""
    _assert_sanitized_configuration_error(
        completed,
        name,
        supplied_value,
        *additional_non_disclosable_values,
        *MEDIA_CONFIGURATION_VALUES,
    )


def run_settings_import(
    environment: Mapping[str, str],
    *,
    inspect_clerk_configuration: bool = False,
    inspect_static_configuration: bool = False,
    inspect_tracing: bool = False,
    inspect_database: bool = False,
    inspect_clerk_secret_key: bool = False,
    inspect_apple_sign_in: bool = False,
    pre_import_patch: str = "",
    capture_improperly_configured: bool = False,
) -> subprocess.CompletedProcess[str]:
    """Import production settings in a new process with the supplied environment."""
    inspection = (
        "from dataclasses import is_dataclass; "
        "from django.conf import settings; "
        "configuration = settings.CLERK_AUTHENTICATION; "
        "print('none' if configuration is None else '|'.join(("
        "type(configuration).__name__, "
        "repr(configuration.authorized_parties), "
        "str(is_dataclass(configuration)), "
        "str(configuration.__dataclass_params__.frozen), "
        "str(not hasattr(configuration, '__dict__')), "
        "repr(configuration)"
        ")))"
    )
    static_inspection = (
        "from django.conf import settings; "
        "assert settings.DEBUG is False; "
        "assert settings.MIDDLEWARE[2] == "
        "'whitenoise.middleware.WhiteNoiseMiddleware'; "
        "assert settings.STORAGES['staticfiles']['BACKEND'] == "
        "'whitenoise.storage.CompressedManifestStaticFilesStorage'; "
        "assert settings.STORAGES['default']['BACKEND'] == "
        "'media.storage.S3MediaStorage'; "
        "print('production-static-configuration-validated')"
    )
    tracing_inspection = (
        "import sentry_sdk; "
        "print(sentry_sdk.get_client().options.get('traces_sampler') is not None)"
    )
    database_inspection = (
        "from django.conf import settings; "
        "database = settings.DATABASES['default']; "
        "print(database['CONN_MAX_AGE'], database['CONN_HEALTH_CHECKS'])"
    )
    secret_key_inspection = (
        "import os; "
        "from django.conf import settings; "
        "print(settings.CLERK_SECRET_KEY == os.environ['CLERK_SECRET_KEY'])"
    )
    apple_inspection = (
        "import os; "
        "from django.conf import settings; "
        "print(settings.APPLE_SIGN_IN.key_id == os.environ['APPLE_SIGN_IN_KEY_ID'])"
    )
    command = pre_import_patch + (
        apple_inspection
        if inspect_apple_sign_in
        else inspection
        if inspect_clerk_configuration
        else secret_key_inspection
        if inspect_clerk_secret_key
        else database_inspection
        if inspect_database
        else static_inspection
        if inspect_static_configuration
        else "import config.settings.production; " + tracing_inspection
        if inspect_tracing
        else "import config.settings.production"
    )
    if capture_improperly_configured:
        command = capture_improperly_configured_subprocess_script(command)

    return subprocess.run(
        [
            sys.executable,
            "-c",
            command,
        ],
        cwd=".",
        env={
            **minimal_environment(),
            "DJANGO_SETTINGS_MODULE": "config.settings.production",
            **environment,
        },
        capture_output=True,
        text=True,
        check=False,
    )


@pytest.mark.parametrize("missing_variable", REQUIRED_SETTINGS)
def test_production_settings_reject_each_missing_required_value(
    missing_variable: str,
) -> None:
    """A production process must not boot without a required configuration value."""
    environment = {
        key: value
        for key, value in VALID_ENVIRONMENT.items()
        if key != missing_variable
    }

    completed = run_settings_import(environment)

    assert completed.returncode != 0
    assert missing_variable in completed.stderr


@pytest.mark.parametrize(
    ("rate", "tracing_enabled"), [(None, "False"), ("", "False"), ("0.25", "True")]
)
def test_production_settings_enable_tracing_only_when_a_sample_rate_is_configured(
    rate: str | None, tracing_enabled: str
) -> None:
    """#212 AC-1: SENTRY_TRACES_SAMPLE_RATE reaches Sentry initialization."""
    environment = {
        **VALID_ENVIRONMENT,
        "SENTRY_DSN": "https://public@example.invalid/1",
    }
    if rate is not None:
        environment["SENTRY_TRACES_SAMPLE_RATE"] = rate

    completed = run_settings_import(environment, inspect_tracing=True)

    assert completed.returncode == 0, completed.stderr
    assert completed.stdout.strip().splitlines()[-1] == tracing_enabled


def test_production_settings_reject_invalid_traces_sample_rate_without_echoing_value() -> (
    None
):
    """#212 AC-1: a typo stops startup, even without a DSN, and is never echoed."""
    invalid_value = "synthetic-invalid-rate-sentinel"

    completed = run_settings_import(
        {**VALID_ENVIRONMENT, "SENTRY_TRACES_SAMPLE_RATE": invalid_value}
    )

    assert completed.returncode != 0
    assert "RuntimeError" in completed.stderr
    assert invalid_value not in completed.stderr + completed.stdout


def test_production_settings_accept_all_required_values() -> None:
    """A complete non-secret production configuration can initialize settings."""
    completed = run_settings_import(VALID_ENVIRONMENT)

    assert completed.returncode == 0, completed.stderr


def test_production_settings_reuse_health_checked_database_connections() -> None:
    """#448 AC1: a worker keeps its connection for 60 seconds and checks it first."""
    completed = run_settings_import(VALID_ENVIRONMENT, inspect_database=True)

    assert completed.returncode == 0, completed.stderr
    assert completed.stdout == "60 True\n"


def test_production_settings_configure_production_static_delivery_without_media_leakage() -> (
    None
):
    """Production enables WhiteNoise while retaining the private media backend."""
    completed = run_settings_import(
        VALID_ENVIRONMENT, inspect_static_configuration=True
    )

    output_contains_media_configuration = any(
        media_value in completed.stdout or media_value in completed.stderr
        for media_value in MEDIA_CONFIGURATION_VALUES
    )
    assert not output_contains_media_configuration, (
        "production settings emitted a media configuration value"
    )
    static_configuration_validated = (
        completed.returncode == 0
        and completed.stdout == "production-static-configuration-validated\n"
    )
    assert static_configuration_validated, (
        "production static delivery configuration did not validate"
    )


@pytest.mark.parametrize("invalid_value", (",", "   "))
@pytest.mark.parametrize(
    "setting_name", ("DJANGO_ALLOWED_HOSTS", "DJANGO_CSRF_TRUSTED_ORIGINS")
)
def test_production_settings_reject_required_lists_without_values(
    setting_name: str, invalid_value: str
) -> None:
    """Required comma-separated settings must contain at least one value."""
    environment = {**VALID_ENVIRONMENT, setting_name: invalid_value}

    completed = run_settings_import(environment)

    assert completed.returncode != 0
    assert setting_name in completed.stderr


@pytest.mark.parametrize(
    "environment",
    (
        VALID_ENVIRONMENT,
        {**VALID_ENVIRONMENT, "CLERK_AUTHENTICATION_ENABLED": "false"},
        {**VALID_ENVIRONMENT, "CLERK_AUTHENTICATION_ENABLED": "FALSE"},
    ),
    ids=(
        "missing-defaults-disabled",
        "explicitly-disabled",
        "case-insensitive-disabled",
    ),
)
def test_production_settings_disable_clerk_authentication_by_default(
    environment: Mapping[str, str],
) -> None:
    """Production keeps Clerk request authentication off until explicitly enabled."""
    completed = run_settings_import(environment, inspect_clerk_configuration=True)

    assert completed.returncode == 0, completed.stderr
    assert completed.stdout == "none\n"


def test_production_settings_reject_invalid_clerk_enabled_flag_without_echoing_value() -> (
    None
):
    """An unrecognized enabled flag cannot silently select a security posture."""
    invalid_value = "not-a-clerk-boolean-sentinel"
    completed = run_settings_import(
        {**VALID_ENVIRONMENT, "CLERK_AUTHENTICATION_ENABLED": invalid_value},
        inspect_clerk_configuration=True,
    )

    assert_sanitized_configuration_error(
        completed, "CLERK_AUTHENTICATION_ENABLED", invalid_value
    )


@pytest.mark.parametrize(
    "additional_value",
    (
        ("CLERK_JWT_KEY", "ignored-key-sentinel"),
        ("CLERK_AUTHORIZED_PARTIES", "https://ignored-origin.invalid"),
    ),
)
def test_production_settings_reject_clerk_values_when_authentication_is_disabled(
    additional_value: tuple[str, str],
) -> None:
    """Disabled production authentication refuses Clerk values rather than ignoring them."""
    variable_name, supplied_value = additional_value
    completed = run_settings_import(
        {
            **VALID_ENVIRONMENT,
            "CLERK_AUTHENTICATION_ENABLED": "false",
            variable_name: supplied_value,
        },
        inspect_clerk_configuration=True,
    )

    assert_sanitized_configuration_error(
        completed,
        (
            "CLERK_AUTHENTICATION_ENABLED",
            "CLERK_JWT_KEY",
            "CLERK_AUTHORIZED_PARTIES",
        ),
        supplied_value,
    )


@pytest.mark.parametrize(
    "missing_name, additional_environment",
    (
        (
            "CLERK_JWT_KEY",
            {
                "CLERK_AUTHENTICATION_ENABLED": "true",
                "CLERK_AUTHORIZED_PARTIES": "https://app.example.test",
            },
        ),
        (
            "CLERK_AUTHORIZED_PARTIES",
            {"CLERK_AUTHENTICATION_ENABLED": "true"},
        ),
    ),
    ids=("jwt-key", "authorized-parties"),
)
def test_production_settings_require_each_enabled_clerk_value(
    missing_name: str,
    additional_environment: Mapping[str, str],
    valid_clerk_public_key: str,
) -> None:
    """Enabled production configuration fails closed until both inputs are present."""
    required_inputs = dict(additional_environment)
    if missing_name == "CLERK_AUTHORIZED_PARTIES":
        required_inputs["CLERK_JWT_KEY"] = valid_clerk_public_key

    completed = run_settings_import(
        {**VALID_ENVIRONMENT, **required_inputs},
        inspect_clerk_configuration=True,
    )

    assert_sanitized_configuration_error(completed, missing_name, "")


@pytest.mark.parametrize("key_fixture_name", ("malformed", "non-rsa"))
def test_production_settings_reject_malformed_or_non_rsa_jwt_public_key(
    key_fixture_name: str, non_rsa_public_key: str
) -> None:
    """Production accepts only a parseable RSA public key as an offline trust anchor."""
    supplied_key = (
        "malformed-public-key-sentinel"
        if key_fixture_name == "malformed"
        else non_rsa_public_key
    )
    completed = run_settings_import(
        {
            **VALID_ENVIRONMENT,
            "CLERK_AUTHENTICATION_ENABLED": "TrUe",
            "CLERK_JWT_KEY": supplied_key,
            "CLERK_AUTHORIZED_PARTIES": "https://app.example.test",
        },
        inspect_clerk_configuration=True,
    )

    assert_sanitized_configuration_error(completed, "CLERK_JWT_KEY", supplied_key)


@pytest.mark.parametrize(
    "origins",
    INVALID_AUTHORIZED_PARTY_ORIGINS,
    ids=INVALID_AUTHORIZED_PARTY_ORIGIN_IDS,
)
def test_production_settings_reject_empty_or_invalid_authorized_party_origins(
    valid_clerk_public_key: str, origins: str
) -> None:
    """An authorized party must be a plain HTTP(S) origin with no hidden parts."""
    completed = run_settings_import(
        {
            **VALID_ENVIRONMENT,
            "CLERK_AUTHENTICATION_ENABLED": "TrUe",
            "CLERK_JWT_KEY": valid_clerk_public_key,
            "CLERK_AUTHORIZED_PARTIES": origins,
        },
        inspect_clerk_configuration=True,
    )

    assert_sanitized_configuration_error(completed, "CLERK_AUTHORIZED_PARTIES", origins)


def test_production_settings_sanitize_unsupported_public_key_loader() -> None:
    """Production startup maps loader-specific crypto errors to the JWT key."""
    completed = run_settings_import(
        {
            **VALID_ENVIRONMENT,
            "CLERK_AUTHENTICATION_ENABLED": "true",
            "CLERK_JWT_KEY": UNSUPPORTED_ALGORITHM_JWT_KEY_SENTINEL,
            "CLERK_AUTHORIZED_PARTIES": "https://app.example.test",
        },
        inspect_clerk_configuration=True,
        pre_import_patch=UNSUPPORTED_ALGORITHM_PRE_IMPORT_PATCH,
        capture_improperly_configured=True,
    )

    assert_sanitized_configuration_error(
        completed,
        "CLERK_JWT_KEY",
        UNSUPPORTED_ALGORITHM_JWT_KEY_SENTINEL,
        UNSUPPORTED_ALGORITHM_REASON,
    )


def test_production_settings_expose_immutable_clerk_configuration_when_enabled(
    valid_clerk_public_key: str,
) -> None:
    """Complete production inputs create a frozen configuration without key repr leakage."""
    completed = run_settings_import(
        {
            **VALID_ENVIRONMENT,
            "CLERK_AUTHENTICATION_ENABLED": "TrUe",
            "CLERK_JWT_KEY": valid_clerk_public_key,
            "CLERK_AUTHORIZED_PARTIES": "https://app.example.test,http://localhost:3000",
        },
        inspect_clerk_configuration=True,
    )

    assert completed.returncode == 0, completed.stderr
    assert completed.stdout.startswith(
        "ClerkVerificationConfiguration|('https://app.example.test', "
        "'http://localhost:3000')|True|True|True|"
    )
    assert valid_clerk_public_key.splitlines()[1] not in completed.stdout


def test_production_settings_load_the_clerk_secret_key_for_account_deletion(
    valid_clerk_public_key: str,
) -> None:
    """#555 AC1: the deployed web service reads the key from its environment."""
    completed = run_settings_import(
        {
            **VALID_ENVIRONMENT,
            "CLERK_AUTHENTICATION_ENABLED": "true",
            "CLERK_JWT_KEY": valid_clerk_public_key,
            "CLERK_AUTHORIZED_PARTIES": "https://app.example.test",
            "CLERK_SECRET_KEY": "sk_test_settings_sentinel",
        },
        inspect_clerk_secret_key=True,
    )

    assert completed.returncode == 0, completed.stderr
    assert completed.stdout.strip() == "True"


@pytest.mark.parametrize("complete", [True, False], ids=["whole-set", "partial-set"])
def test_production_settings_load_the_apple_key_whole_or_stop(
    complete: bool,
) -> None:
    """#561 AC16: the deployed web service reads the key from its environment."""
    pem = (
        ec.generate_private_key(ec.SECP256R1())
        .private_bytes(
            serialization.Encoding.PEM,
            serialization.PrivateFormat.PKCS8,
            serialization.NoEncryption(),
        )
        .decode()
    )
    apple = {"APPLE_SIGN_IN_PRIVATE_KEY": pem, "APPLE_SIGN_IN_KEY_ID": "KEYID00001"}
    if complete:
        apple["APPLE_SIGN_IN_TEAM_ID"] = "TEAMID0001"

    completed = run_settings_import(
        {**VALID_ENVIRONMENT, **apple}, inspect_apple_sign_in=True
    )

    if complete:
        assert completed.returncode == 0, completed.stderr
        assert completed.stdout.strip() == "True"
    else:
        assert completed.returncode != 0
        assert "APPLE_SIGN_IN_TEAM_ID" in completed.stderr
        assert "PRIVATE KEY" not in completed.stderr
