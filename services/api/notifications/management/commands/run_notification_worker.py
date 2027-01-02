"""Run the notification worker until a stop signal (#689).

Render runs this command as a background worker with ``config.settings.worker``. See
``docs/operations/notification-worker.md``.
"""

from __future__ import annotations

import logging
import signal
from types import FrameType
from typing import Any

from django.conf import settings
from django.core.management.base import BaseCommand

from notifications.senders import build_sender
from notifications.worker import NotificationWorker

_LOGGER = logging.getLogger(__name__)


class Command(BaseCommand):
    help = "Send alerts for player events until SIGTERM or SIGINT."
    # The worker waits for the migrations itself.
    requires_migrations_checks = False

    def handle(self, *args: Any, **options: Any) -> None:
        worker = NotificationWorker(build_sender(settings.NOTIFICATION_SENDER))

        def stop(signal_number: int, frame: FrameType | None) -> None:
            worker.stop()

        signal.signal(signal.SIGTERM, stop)
        signal.signal(signal.SIGINT, stop)
        _LOGGER.info("The notification worker started.")
        worker.run()
        _LOGGER.info("The notification worker stopped.")
