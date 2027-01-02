"""Shared Django settings and PostgreSQL database URL parsing."""

from __future__ import annotations

import os
import zoneinfo
from pathlib import Path
from urllib.parse import unquote, urlparse

from config.catch_requests_gate import parse_catch_requests_enabled
from observability.logging import build_logging_config
from observability.postgresql import ENGINE as DATABASE_ENGINE

BASE_DIR = Path(__file__).resolve().parent.parent.parent

INSTALLED_APPS = [
    # The console app comes first, so its admin templates win (#549 G10).
    "operator_console.apps.OperatorConsoleConfig",
    "operator_console.apps.OperatorConsoleAdminConfig",
    "django.contrib.auth",
    "django.contrib.contenttypes",
    "django.contrib.sessions",
    "django.contrib.messages",
    "django.contrib.staticfiles",
    "rest_framework",
    "drf_spectacular",
    "accounts.apps.AccountsConfig",
    "catches.apps.CatchesConfig",
    "conventions.apps.ConventionsConfig",
    "feature_flags.apps.FeatureFlagsConfig",
    "fursuits.apps.FursuitsConfig",
    "health.apps.HealthConfig",
    "media.apps.MediaConfig",
    "notifications.apps.NotificationsConfig",
    "operator_audit.apps.OperatorAuditConfig",
    "player_events.apps.PlayerEventsConfig",
    "profiles.apps.ProfilesConfig",
    "rehearsal.apps.RehearsalConfig",
    "reports.apps.ReportsConfig",
    "simulation_fixtures.apps.SimulationFixturesConfig",
    "simulation_pool.apps.SimulationPoolConfig",
]

MIDDLEWARE = [
    "observability.middleware.RequestCorrelationMiddleware",
    "django.middleware.security.SecurityMiddleware",
    "whitenoise.middleware.WhiteNoiseMiddleware",
    "django.contrib.sessions.middleware.SessionMiddleware",
    "django.middleware.common.CommonMiddleware",
    "django.middleware.csrf.CsrfViewMiddleware",
    "django.contrib.auth.middleware.AuthenticationMiddleware",
    "django.contrib.messages.middleware.MessageMiddleware",
    "django.middleware.clickjacking.XFrameOptionsMiddleware",
]

LOGGING = build_logging_config()

ROOT_URLCONF = "config.urls"
WSGI_APPLICATION = "config.wsgi.application"
ASGI_APPLICATION = "config.asgi.application"

TEMPLATES: list[dict[str, object]] = [
    {
        "BACKEND": "django.template.backends.django.DjangoTemplates",
        "DIRS": [],
        "APP_DIRS": True,
        "OPTIONS": {
            "context_processors": [
                "django.template.context_processors.request",
                "django.contrib.auth.context_processors.auth",
                "django.contrib.messages.context_processors.messages",
            ],
        },
    },
]

LANGUAGE_CODE = "en-us"
TIME_ZONE = "UTC"
# Admin page formats: MM-DD-YYYY dates and ISO 8601 UTC timestamps.
FORMAT_MODULE_PATH = "config.formats"
# Convention review deadlines load zone rules only from the pinned tzdata
# package, so every platform and image uses one zone data version (#503).
zoneinfo.reset_tzpath(to=())
USE_I18N = True
USE_TZ = True

STATIC_URL = "static/"
STATIC_ROOT = BASE_DIR / "staticfiles"
MEDIA_ROOT = BASE_DIR / ".media"
MEDIA_URL = "/media/"

STORAGES = {
    "default": {
        "BACKEND": "django.core.files.storage.FileSystemStorage",
        "OPTIONS": {"location": MEDIA_ROOT, "base_url": MEDIA_URL},
    },
    "staticfiles": {
        "BACKEND": "django.contrib.staticfiles.storage.StaticFilesStorage",
    },
}

DEFAULT_AUTO_FIELD = "django.db.models.BigAutoField"
AUTH_USER_MODEL = "accounts.User"

# Reusable tags and catch requests (#502). Off unless the environment says true.
CATCH_REQUESTS_ENABLED = parse_catch_requests_enabled(os.environ)
# The per-player request limit (#506). #508 validates it against representative
# play. A change goes through review, so the limit has no environment override.
CATCH_REQUEST_LIMIT_COUNT = 30
CATCH_REQUEST_LIMIT_WINDOW_SECONDS = 600

# Only the worker settings read this from the environment. The API never sends
# (permanent rule 2 of #575).
NOTIFICATION_SENDER = "fake"

AUTH_PASSWORD_VALIDATORS: list[dict[str, object]] = [
    {
        "NAME": "django.contrib.auth.password_validation.UserAttributeSimilarityValidator",
        "OPTIONS": {"user_attributes": ["clerk_user_id"]},
    },
    {
        "NAME": "django.contrib.auth.password_validation.MinimumLengthValidator",
        "OPTIONS": {"min_length": 12},
    },
    {
        "NAME": "django.contrib.auth.password_validation.CommonPasswordValidator",
    },
    {
        "NAME": "django.contrib.auth.password_validation.NumericPasswordValidator",
    },
]

REST_FRAMEWORK = {
    "DEFAULT_SCHEMA_CLASS": "drf_spectacular.openapi.AutoSchema",
    "DEFAULT_AUTHENTICATION_CLASSES": [
        "authentication.drf.TailTagAuthentication",
    ],
}

SPECTACULAR_SETTINGS = {
    "TITLE": "TailTag API",
    "DESCRIPTION": "TailTag V0 API foundation.",
    "VERSION": "0.1.0",
    "POSTPROCESSING_HOOKS": [
        "drf_spectacular.hooks.postprocess_schema_enums",
        "config.openapi.close_issue_120_component_schemas",
        "config.openapi.add_catch_request_components",
        "config.openapi.require_reusable_tag_request_bodies",
        "config.openapi.declare_public_operations",
    ],
}


def database_from_url(database_url: str) -> dict[str, object]:
    """Convert a PostgreSQL URL into Django's database configuration."""
    parsed = urlparse(database_url)
    if parsed.scheme not in {"postgres", "postgresql"}:
        message = "DATABASE_URL must use the postgresql:// or postgres:// scheme."
        raise ValueError(message)
    if not parsed.hostname or not parsed.path or parsed.path == "/":
        message = "DATABASE_URL must include a PostgreSQL host and database name."
        raise ValueError(message)

    return {
        "ENGINE": DATABASE_ENGINE,
        "NAME": unquote(parsed.path.lstrip("/")),
        "USER": unquote(parsed.username or ""),
        "PASSWORD": unquote(parsed.password or ""),
        "HOST": parsed.hostname,
        "PORT": str(parsed.port or ""),
        # Bounded well below Gunicorn's 30-second worker timeout, so an
        # unreachable database raises (and is recorded) instead of the worker
        # being killed first. `tcp_user_timeout` (milliseconds) also bounds a
        # query on a reused connection whose peer stopped acknowledging (#448).
        "OPTIONS": {"connect_timeout": 5, "tcp_user_timeout": 10_000},
    }
