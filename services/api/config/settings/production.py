"""Fail-fast production settings."""

from __future__ import annotations

import os
from typing import Any

from observability.logging import build_logging_config

from .apple import load_apple_sign_in_configuration
from .base import *
from .clerk import load_clerk_authentication_configuration, load_clerk_secret_key
from .hosted import hosted_database, required_environment_value, start_sentry
from .media import load_s3_media_configuration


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
DATABASES = {"default": hosted_database()}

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

start_sentry()

SESSION_COOKIE_SECURE = True
SESSION_COOKIE_HTTPONLY = True
CSRF_COOKIE_SECURE = True
