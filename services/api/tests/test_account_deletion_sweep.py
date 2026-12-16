"""The account deletion sweep and the daily job command (#559).

The Sentry SDK runs for real. Only its network transport is replaced. Clerk and
the image storage are faked at their boundaries.
"""

from __future__ import annotations

import datetime
import io
from collections.abc import Iterator

import pytest
from django.core.files.base import ContentFile
from django.core.files.storage import default_storage
from django.core.management import CommandError, call_command
from django.db import OperationalError, connection
from django.utils import timezone
from pytest import MonkeyPatch
from pytest_django.fixtures import SettingsWrapper

from accounts import deletion_sweep
from accounts.clerk_users import ClerkUserDeletionFailed
from accounts.deletion_sweep import sweep_unfinished_deletions
from accounts.models import UnfinishedAccountDeletion
from catches.management.commands import cleanup_catch_requests
from catches.request_cleanup import CleanupResult
from tests.account_deletion_test_support import FakeDeleter
from tests.observability_test_support import (
    CapturingTransport,
    JsonLogCapture,
    capture_json_stdout,
    identity,
    recorded_outcomes,
    sentry_capturing,
)
from tests.profile_test_support import RECORDING_STORAGES

# Real commits, because both commands drop a broken database connection.
pytestmark = pytest.mark.django_db(transaction=True)

SWEEP_SIGNAL = "tailtag.accounts.deletion_sweep"
SUBJECTS = ("user_sweep_first", "user_sweep_second", "user_sweep_third")
KEYS = tuple(f"images/{digit * 32}.png" for digit in "abc")

type Telemetry = tuple[JsonLogCapture, CapturingTransport]


class FailsFor(FakeDeleter):
    """Clerk refuses one subject and accepts the others."""

    def __init__(self, subject: str) -> None:
        super().__init__()
        self.subject = subject

    def delete(self, clerk_user_id: str) -> None:
        super().delete(clerk_user_id)
        if clerk_user_id == self.subject:
            raise ClerkUserDeletionFailed("x")


@pytest.fixture(autouse=True)
def recording_storage(settings: SettingsWrapper) -> None:
    settings.STORAGES = RECORDING_STORAGES


@pytest.fixture
def telemetry() -> Iterator[Telemetry]:
    with sentry_capturing(identity()) as transport, capture_json_stdout() as logs:
        yield logs, transport


def _use(monkeypatch: MonkeyPatch, deleter: FakeDeleter) -> FakeDeleter:
    monkeypatch.setattr(deletion_sweep, "get_clerk_user_deleter", lambda: deleter)
    return deleter


def _unfinished() -> None:
    """Three records, the first one 26 hours old."""
    for subject, key in zip(SUBJECTS, KEYS, strict=True):
        default_storage.save(key, ContentFile(b"image"))
        UnfinishedAccountDeletion.objects.create(
            clerk_user_id=subject, image_keys=[key]
        )
    UnfinishedAccountDeletion.objects.filter(clerk_user_id=SUBJECTS[0]).update(
        created_at=timezone.now() - datetime.timedelta(hours=26, minutes=5)
    )


def _sweep_outcomes(telemetry: Telemetry) -> list[tuple[str, str | None]]:
    return [
        (outcome, reason)
        for signal, outcome, reason in recorded_outcomes(*telemetry)
        if signal == SWEEP_SIGNAL
    ]


def test_one_failed_record_stays_and_the_next_sweep_finishes_it(
    telemetry: Telemetry, monkeypatch: MonkeyPatch
) -> None:
    """AC5, AC19, AC21, AC27, AC28."""
    _unfinished()
    _use(monkeypatch, FailsFor(SUBJECTS[0]))
    first, second = io.StringIO(), io.StringIO()

    with pytest.raises(CommandError, match="1 account deletion") as raised:
        call_command("sweep_account_deletions", stdout=first)
    left = list(
        UnfinishedAccountDeletion.objects.values_list("clerk_user_id", flat=True)
    )
    healthy = _use(monkeypatch, FakeDeleter())
    call_command("sweep_account_deletions", stdout=second)

    assert first.getvalue() == (
        "Account deletions: 2 finished, 1 unfinished. The oldest is 26 hours old.\n"
    )
    assert second.getvalue() == "Account deletions: 1 finished, 0 unfinished.\n"
    assert left == [SUBJECTS[0]]
    assert healthy.calls == [SUBJECTS[0]]
    assert not UnfinishedAccountDeletion.objects.exists()
    assert not any(default_storage.exists(key) for key in KEYS)
    assert _sweep_outcomes(telemetry) == [
        ("failed", "clerk_unavailable"),
        ("succeeded", None),
        ("succeeded", None),
        ("succeeded", None),
    ]
    logs, transport = telemetry
    emitted = logs.text + transport.serialized() + first.getvalue() + str(raised.value)
    for private in (*SUBJECTS, *KEYS):
        assert private not in emitted


def test_without_a_key_the_images_go_and_the_records_stay(
    telemetry: Telemetry, settings: SettingsWrapper
) -> None:
    settings.CLERK_SECRET_KEY = None
    empty = sweep_unfinished_deletions()
    _unfinished()

    result = sweep_unfinished_deletions()

    # A job with no key and nothing to do does not fail.
    assert (empty.finished, empty.unfinished) == (0, 0)
    assert (result.finished, result.unfinished) == (0, 3)
    assert UnfinishedAccountDeletion.objects.count() == 3
    assert not any(default_storage.exists(key) for key in KEYS)
    assert _sweep_outcomes(telemetry) == [("failed", "deletion_not_configured")] * 3


def test_a_broken_database_connection_does_not_stop_the_later_records() -> None:
    """AC19: the connection drops while the first record is at Clerk."""
    _unfinished()

    class DropsConnection(FakeDeleter):
        def delete(self, clerk_user_id: str) -> None:
            super().delete(clerk_user_id)
            if len(self.calls) == 1:
                connection.connection.close()

    deleter = DropsConnection()
    result = sweep_unfinished_deletions(deleter=deleter)

    assert (result.finished, result.unfinished) == (2, 1)
    assert deleter.calls == list(SUBJECTS)
    assert UnfinishedAccountDeletion.objects.get().clerk_user_id == SUBJECTS[0]


def test_a_sweep_that_cannot_read_the_records_records_a_failure(
    telemetry: Telemetry,
) -> None:
    """AC28: the alert counts failed outcomes, so this failure needs one too."""
    _unfinished()
    connection.connection.close()

    with pytest.raises(OperationalError):
        sweep_unfinished_deletions(deleter=FakeDeleter())

    connection.close()
    assert _sweep_outcomes(telemetry) == [("failed", "database_unavailable")]
    assert UnfinishedAccountDeletion.objects.count() == 3


def test_overlapping_sweeps_both_end_without_an_error() -> None:
    """AC10: another sweep finishes every record while this one runs its first."""
    _unfinished()

    class Overlapped(FakeDeleter):
        def delete(self, clerk_user_id: str) -> None:
            if not self.calls:
                self.inner = sweep_unfinished_deletions(deleter=FakeDeleter())
            super().delete(clerk_user_id)

    outer = Overlapped()
    result = sweep_unfinished_deletions(deleter=outer)

    assert (outer.inner.finished, outer.inner.unfinished) == (3, 0)
    assert result.unfinished == 0
    assert not UnfinishedAccountDeletion.objects.exists()


def _raise_unexpected() -> CleanupResult:
    """Cleanup dies and leaves a broken database connection behind."""
    connection.connection.close()
    raise RuntimeError("forced cleanup failure")


@pytest.mark.parametrize(
    ("cleanup", "clerk_fails", "failed_jobs", "check_in"),
    [
        (CleanupResult, False, None, "ok"),
        (
            lambda: CleanupResult(failed_conventions=1),
            False,
            "cleanup_catch_requests",
            "error",
        ),
        (_raise_unexpected, False, "cleanup_catch_requests", "error"),
        (CleanupResult, True, "sweep_account_deletions", "ok"),
    ],
    ids=["healthy", "cleanup-fails", "cleanup-crashes", "sweep-fails"],
)
def test_daily_jobs_all_run_and_any_failure_fails_the_command(
    telemetry: Telemetry,
    monkeypatch: MonkeyPatch,
    cleanup: object,
    clerk_fails: bool,
    failed_jobs: str | None,
    check_in: str,
) -> None:
    """AC16, AC20: the monitor reports the catch request cleanup only."""
    _unfinished()
    monkeypatch.setattr(cleanup_catch_requests, "run_cleanup", cleanup)
    deleter = _use(monkeypatch, FailsFor(SUBJECTS[0]) if clerk_fails else FakeDeleter())
    stdout, stderr = io.StringIO(), io.StringIO()

    error: CommandError | None = None
    try:
        call_command("run_daily_jobs", stdout=stdout, stderr=stderr)
    except CommandError as raised:
        error = raised

    assert (str(error) if error else None) == (
        failed_jobs and f"Daily jobs failed: {failed_jobs}."
    )
    assert deleter.calls == list(SUBJECTS)
    assert UnfinishedAccountDeletion.objects.count() == (1 if clerk_fails else 0)
    logs, transport = telemetry
    assert [
        (item["monitor_slug"], item["status"]) for item in transport.check_ins()
    ] == [("catch-request-cleanup", "in_progress"), ("catch-request-cleanup", check_in)]
    assert "forced cleanup failure" not in logs.text + stderr.getvalue()
