"""Run every daily job in order: catch request cleanup, then the deletion sweep.

The Render cron job runs this command once a day at 10:00 UTC (ADR 0013). A failed
job never stops the next one. The command exits with status 1 if any job failed.
"""

from __future__ import annotations

import logging
from typing import Any, Final

from django.core.management import call_command
from django.core.management.base import BaseCommand, CommandError
from django.db import close_old_connections

_LOGGER = logging.getLogger(__name__)

DAILY_JOBS: Final = ("cleanup_catch_requests", "sweep_account_deletions")


class Command(BaseCommand):
    help = "Run the daily jobs. One failed job does not stop the others."

    def handle(self, *args: Any, **options: Any) -> None:
        failed: list[str] = []
        for job in DAILY_JOBS:
            # A connection that broke in the job before must not fail this one.
            close_old_connections()
            try:
                call_command(job, stdout=self.stdout, stderr=self.stderr)
            except CommandError as error:
                # The job reported its own failure. Its message holds counts only.
                failed.append(job)
                self.stderr.write(str(error))
            except Exception as error:  # noqa: BLE001 - one job never stops the others.
                failed.append(job)
                # No traceback: an exception message can carry row values.
                _LOGGER.error(
                    "A daily job stopped unexpectedly.",
                    extra={"event": job, "error_type": type(error).__name__},
                )
        if failed:
            raise CommandError(f"Daily jobs failed: {', '.join(failed)}.")
