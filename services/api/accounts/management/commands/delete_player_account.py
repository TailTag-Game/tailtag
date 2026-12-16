"""Delete one player account for a web deletion request (#555).

The owner matches the request to the Clerk user first. The command runs the same
deletion as the app endpoint and prints one result line with no personal data. For
an account with an unfinished deletion, it runs the steps that are left (#559).
"""

from __future__ import annotations

from typing import Final

from django.core.management import BaseCommand
from django.core.management.base import CommandParser

from accounts.deletion import (
    AccountDeletionBlocked,
    AccountDeletionResult,
    AccountDeletionUnavailable,
    AccountNotFound,
    delete_account,
)

EXIT_NOT_FOUND: Final = 1
EXIT_BLOCKED: Final = 2
EXIT_UNAVAILABLE: Final = 3
EXIT_UNFINISHED: Final = 4

__all__ = ["Command"]


class Command(BaseCommand):
    help = "Delete one player account, its data, and its Clerk user."

    def add_arguments(self, parser: CommandParser) -> None:
        parser.add_argument("--clerk-user-id", required=True)

    def handle(self, *args: object, **options: object) -> None:
        clerk_user_id = str(options["clerk_user_id"]).strip()
        try:
            deletion = delete_account(clerk_user_id)
        except AccountNotFound:
            self.stdout.write("not found")
            raise SystemExit(EXIT_NOT_FOUND) from None
        except AccountDeletionBlocked:
            self.stdout.write("blocked")
            raise SystemExit(EXIT_BLOCKED) from None
        except AccountDeletionUnavailable as error:
            self.stdout.write(f"unavailable: {error.reason}")
            raise SystemExit(EXIT_UNAVAILABLE) from None
        if deletion.result is AccountDeletionResult.UNFINISHED:
            self.stdout.write(f"unfinished: {deletion.unfinished_reason}")
            raise SystemExit(EXIT_UNFINISHED)
        if deletion.result is AccountDeletionResult.ALREADY_DELETED:
            self.stdout.write("already deleted")
        else:
            self.stdout.write("deleted")
