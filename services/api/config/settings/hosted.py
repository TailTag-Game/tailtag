"""The startup values that every hosted process shares.

The API and the cron jobs use ``production``. The notification worker uses
``worker``, which reads no Clerk, Apple, or media storage value (#689 W13).
"""

from __future__ import annotations

import os

from config.build_identity import get_identity
from observability.sentry import init_sentry, parse_traces_sample_rate

from .base import database_from_url


def required_environment_value(name: str) -> str:
    """Return a required environment variable or stop startup with a clear error."""
    value = os.environ.get(name)
    if not value:
        message = f"Missing required environment variable: {name}"
        raise RuntimeError(message)
    return value


def hosted_database() -> dict[str, object]:
    """Return the hosted database with a connection that a process reuses."""
    return {
        **database_from_url(required_environment_value("DATABASE_URL")),
        # Each process keeps its connection for up to 60 seconds and checks it
        # before reuse, so a restart or restore costs one reconnect. Local settings
        # keep Django's default of 0 for `runserver` (#448).
        "CONN_MAX_AGE": 60,
        "CONN_HEALTH_CHECKS": True,
    }


def start_sentry() -> None:
    """Start Sentry with the build identity, if an address is set."""
    try:
        identity = get_identity()
    except (ValueError, OSError):
        identity = None
    init_sentry(
        os.environ.get("SENTRY_DSN"),
        identity,
        traces_sample_rate=parse_traces_sample_rate(
            os.environ.get("SENTRY_TRACES_SAMPLE_RATE")
        ),
    )
