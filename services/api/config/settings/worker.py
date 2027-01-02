"""Settings of the notification worker (#689 W13).

The worker needs only the database, the Sentry address, and a Django key. It must not
get a Clerk, Apple, or media storage value. It serves no HTTP traffic.
"""

from __future__ import annotations

import os

from notifications.senders import parse_sender_name

from .base import *
from .hosted import hosted_database, required_environment_value, start_sentry

DEBUG = False
SECRET_KEY = required_environment_value("DJANGO_SECRET_KEY")
ALLOWED_HOSTS: list[str] = []
DATABASES = {"default": hosted_database()}
NOTIFICATION_SENDER = parse_sender_name(  # pyright: ignore[reportConstantRedefinition]
    os.environ.get("NOTIFICATION_SENDER")
)

start_sentry()
