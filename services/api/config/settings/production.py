"""Fail-fast production settings."""

from __future__ import annotations

import os
from typing import Any

from config.build_identity import get_identity
from observability.logging import build_logging_config
from observability.sentry import init_sentry, parse_traces_sample_rate

from .apple import load_apple_sign_in_configuration
from .base import *
from .base import database_from_url
from .clerk import load_clerk_authentication_configuration, load_clerk_secret_key
from .media import load_s3_media_configuration


def required_environment_value(name: str) -> str:
    """Return a required environment variable or stop startup with a clear error."""
    value = os.environ.get(name)
    if not value:
        message = f"Missing required environment variable: {name}"
        raise RuntimeError(message)
    return value


def comma_separated_values(value: str, *, name: str) -> list[str]:
    """Parse a required comma-separated environment value."""
    values = [item.strip() for item in value.split(",") if item.strip()]
    if not values:
        message = f"Required environment variable {name} must contain a value."
        raise RuntimeError(message)
    return values


DEBUG = False
SECRET_KEY = required_environment_value("DJANGO_SECRET_KEY")
ALLOWED_HOSTS = comma_separated_values(
    required_environment_value("DJANGO_ALLOWED_HOSTS"), name="DJANGO_ALLOWED_HOSTS"
)
CSRF_TRUSTED_ORIGINS = comma_separated_values(
    required_environment_value("DJANGO_CSRF_TRUSTED_ORIGINS"),
    name="DJANGO_CSRF_TRUSTED_ORIGINS",
)
DATABASES = {
    "default": {
        **database_from_url(required_environment_value("DATABASE_URL")),
        # Each Gunicorn worker keeps its connection for up to 60 seconds and
        # checks it before reuse, so a restart or restore costs one reconnect.
        # Local settings keep Django's default of 0 for `runserver` (#448).
        "CONN_MAX_AGE": 60,
        "CONN_HEALTH_CHECKS": True,
    },
}

CLERK_AUTHENTICATION = load_clerk_authentication_configuration(os.environ)
CLERK_SECRET_KEY = load_clerk_secret_key(os.environ)
APPLE_SIGN_IN = load_apple_sign_in_configuration(os.environ)

MEDIA_STORAGE_CONFIGURATION = load_s3_media_configuration(os.environ)
STORAGES = {  # pyright: ignore[reportConstantRedefinition]
    **STORAGES,
    "default": {
        "BACKEND": "media.storage.S3MediaStorage",
        "OPTIONS": {
            "endpoint_url": MEDIA_STORAGE_CONFIGURATION.endpoint_url,
            "bucket_name": MEDIA_STORAGE_CONFIGURATION.bucket_name,
            "region": MEDIA_STORAGE_CONFIGURATION.region,
            "access_key_id": MEDIA_STORAGE_CONFIGURATION.access_key_id,
            "secret_access_key": MEDIA_STORAGE_CONFIGURATION.secret_access_key,
            "url_expiry_seconds": 600,
        },
    },
    "staticfiles": {
        "BACKEND": "whitenoise.storage.CompressedManifestStaticFilesStorage",
    },
}

_BASE_LOGGING = build_logging_config()

LOGGING: dict[str, Any] = {  # pyright: ignore[reportConstantRedefinition]
    **_BASE_LOGGING,
    # Extend, never replace, the base logger caps from the telemetry policy.
    "loggers": {
        **_BASE_LOGGING["loggers"],
        "botocore": {"handlers": [], "level": "WARNING", "propagate": False},
        "botocore.auth": {
            "handlers": [],
            "level": "WARNING",
            "propagate": False,
        },
        "boto3": {"handlers": [], "level": "WARNING", "propagate": False},
        "s3transfer": {"handlers": [], "level": "WARNING", "propagate": False},
    },
}

try:
    _build_identity = get_identity()
except (ValueError, OSError):
    _build_identity = None
init_sentry(
    os.environ.get("SENTRY_DSN"),
    _build_identity,
    traces_sample_rate=parse_traces_sample_rate(
        os.environ.get("SENTRY_TRACES_SAMPLE_RATE")
    ),
)

SESSION_COOKIE_SECURE = True
SESSION_COOKIE_HTTPONLY = True
CSRF_COOKIE_SECURE = True
