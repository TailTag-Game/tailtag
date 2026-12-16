"""Finish every accepted account deletion that is still unfinished (#559).

The daily job runs this command. Operators can run it by hand at any time. It
prints counts and an age, with no personal data. See
docs/operations/account-deletion.md.
"""

from __future__ import annotations

from typing import Any

from django.core.management.base import BaseCommand, CommandError
from django.utils import timezone

from accounts.deletion_sweep import sweep_unfinished_deletions


class Command(BaseCommand):
    help = "Finish account deletions whose Clerk user or images are left."

    def handle(self, *args: Any, **options: Any) -> None:
        result = sweep_unfinished_deletions()
        summary = (
            f"Account deletions: {result.finished} finished, "
            f"{result.unfinished} unfinished."
        )
        if result.oldest_unfinished_at is None:
            self.stdout.write(summary)
            return
        hours = (timezone.now() - result.oldest_unfinished_at).total_seconds() // 3600
        self.stdout.write(f"{summary} The oldest is {hours:.0f} hours old.")
        raise CommandError(
            f"{result.unfinished} account deletion(s) stay unfinished. "
            "The next run retries."
        )
