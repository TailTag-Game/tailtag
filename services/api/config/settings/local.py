"""Safe, explicit settings for local development and tests."""

from __future__ import annotations

import os

from dotenv import load_dotenv

from .apple import load_apple_sign_in_configuration
from .base import *
from .base import BASE_DIR, database_from_url
from .clerk import load_clerk_authentication_configuration, load_clerk_secret_key


def required_environment_value(name: str) -> str:
    """Return a required local setting without exposing its value."""
    value = os.environ.get(name)
    if not value:
        message = f"Missing required environment variable: {name}"
        raise RuntimeError(message)
    return value


load_dotenv(BASE_DIR / ".env")

DEBUG = True
SECRET_KEY = required_environment_value("DJANGO_SECRET_KEY")
ALLOWED_HOSTS = [
    item.strip()
    for item in os.environ.get(
        "DJANGO_ALLOWED_HOSTS", "localhost,127.0.0.1,testserver"
    ).split(",")
    if item.strip()
]
CSRF_TRUSTED_ORIGINS = [
    item.strip()
    for item in os.environ.get(
        "DJANGO_CSRF_TRUSTED_ORIGINS", "http://localhost:8000,http://127.0.0.1:8000"
    ).split(",")
    if item.strip()
]
DATABASES = {
    "default": database_from_url(required_environment_value("DATABASE_URL")),
}

CLERK_AUTHENTICATION = load_clerk_authentication_configuration(os.environ)
CLERK_SECRET_KEY = load_clerk_secret_key(os.environ)
APPLE_SIGN_IN = load_apple_sign_in_configuration(os.environ)
