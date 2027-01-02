"""The loop, the command, and the settings of the notification worker (#689)."""

from __future__ import annotations

import datetime
import signal
import subprocess
import sys
import threading
import time
from collections.abc import Callable
from typing import Any

import pytest
import sentry_sdk
from django.db import DatabaseError, OperationalError
from django.utils import timezone

from notifications import worker as worker_module
from notifications.models import Phone
from notifications.senders import (
    AlertMessage,
    FakeSender,
    SendOutcome,
    SendResult,
    build_sender,
    parse_sender_name,
)
from notifications.worker import NotificationWorker
from player_events.models import PlayerEvent
from tests.fursuit_tag_test_support import create_player, create_preview_scenario
from tests.notification_test_support import INSTALLATION_ID, create_phone
from tests.notification_worker_test_support import (
    APPROVED,
    REQUESTED,
    add_event,
    end_session_in,
    results,
    turn_switch,
)
from tests.observability_test_support import (
    capture_json_stdout,
    identity,
    sentry_capturing,
)
from tests.process_support import minimal_environment, skip_on_windows

ACCEPTED = SendResult(SendOutcome.ACCEPTED)
HOUR = datetime.timedelta(hours=1)
WORKER_ENVIRONMENT = {
    "DJANGO_SETTINGS_MODULE": "config.settings.worker",
    "DATABASE_URL": "postgresql://tailtag:password@localhost:1/tailtag",
    "DJANGO_SECRET_KEY": "test-secret-key",
}


@pytest.fixture(autouse=True)
def gate_on(settings: Any) -> None:
    settings.CATCH_REQUESTS_ENABLED = True


@pytest.fixture(autouse=True)
def one_connection(monkeypatch: pytest.MonkeyPatch) -> None:
    """Keep the transaction of the test, which the worker shares on this thread."""
    monkeypatch.setattr(worker_module, "close_old_connections", lambda: None)


def _run_until(
    worker: NotificationWorker, done: Callable[[], bool], *, seconds: float = 15
) -> None:
    """Run the loop on this thread, and stop it when *done* or after a time limit."""
    deadline = time.monotonic() + seconds

    def watch() -> None:
        while not done() and time.monotonic() < deadline:
            time.sleep(0.01)
        worker.stop()

    watcher = threading.Thread(target=watch)
    watcher.start()
    worker.run()
    watcher.join()
    assert done(), "the worker reached the time limit"


# --- The loop -------------------------------------------------------------------


@pytest.mark.django_db
def test_95_percent_of_100_players_are_reached_within_5_seconds() -> None:
    """AC23 (W11): all 100 are due together, and each send takes 0.3 seconds."""
    scenario = create_preview_scenario("load")
    players = [create_player(f"load_{number}")[0] for number in range(100)]
    for player in players:
        create_phone(player, f"load-{player.pk}")
    turn_switch(on=True, ago=HOUR)
    reached: list[float] = []

    def answer(_: str, message: AlertMessage) -> SendResult:
        time.sleep(0.3)
        return ACCEPTED

    class TimedSender(FakeSender):
        def send(self, installation_id: str, message: AlertMessage) -> SendResult:
            reached.append(time.time())
            return super().send(installation_id, message)

    for player in players:
        add_event(scenario, APPROVED, catcher=player)
    happened = PlayerEvent.objects.latest("occurred_at").occurred_at.timestamp()
    first = PlayerEvent.objects.earliest("occurred_at").occurred_at.timestamp()
    worker = NotificationWorker(TimedSender(answer))

    _run_until(worker, lambda: len(reached) == 100)

    assert happened - first < 2
    waits = sorted(at - first for at in reached)
    assert waits[94] < 5, waits[94]
    assert results() == ["sent"] * 100


@pytest.mark.django_db
def test_the_loop_creates_a_reminder_and_sends_it() -> None:
    """AC28: the whole path, from a session to its message."""
    scenario = create_preview_scenario("loop_reminder")
    create_phone(scenario.owner)
    end_session_in(scenario, datetime.timedelta(minutes=29))
    turn_switch(on=True, ago=HOUR)
    sent: list[AlertMessage] = []

    def answer(_: str, message: AlertMessage) -> SendResult:
        sent.append(message)
        return ACCEPTED

    _run_until(NotificationWorker(FakeSender(answer)), lambda: bool(sent))

    assert [message.kind for message in sent] == ["session_ending"]
    assert results() == ["sent"]


@pytest.mark.django_db
def test_the_loop_creates_no_reminder_while_the_switch_is_off() -> None:
    """AC28c."""
    scenario = create_preview_scenario("loop_off")
    create_phone(scenario.owner)
    end_session_in(scenario, datetime.timedelta(minutes=29))
    rounds: list[int] = []
    worker = NotificationWorker(FakeSender(), poll_seconds=0.01)
    wait = worker._wait  # pyright: ignore[reportPrivateUsage]

    def counted_wait() -> None:
        rounds.append(1)
        wait()

    worker._wait = counted_wait  # pyright: ignore[reportPrivateUsage]
    _run_until(worker, lambda: len(rounds) > 2)

    assert not PlayerEvent.objects.exists()


@pytest.mark.django_db
def test_a_stop_claims_nothing_new_and_finishes_the_started_sends() -> None:
    """AC21c."""
    scenario = create_preview_scenario("stop")
    create_phone(scenario.owner)
    create_phone(scenario.catcher, "catcher-phone")
    turn_switch(on=True, ago=HOUR)
    add_event(scenario, REQUESTED)
    sends: list[int] = []

    def answer(installation_id: str, message: AlertMessage) -> SendResult:
        sends.append(1)
        worker.stop()
        time.sleep(0.5)
        return ACCEPTED

    worker = NotificationWorker(FakeSender(answer), poll_seconds=0.01)
    worker.run()
    add_event(scenario, APPROVED)
    worker.run()

    assert len(sends) == 1
    assert results() == ["sent", None]


@pytest.mark.django_db
def test_a_stop_in_the_middle_of_a_round_claims_nothing(
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    """AC21c."""
    scenario = create_preview_scenario("stop_round")
    create_phone(scenario.owner)
    turn_switch(on=True, ago=HOUR)
    add_event(scenario, REQUESTED)
    worker = NotificationWorker(FakeSender())
    monkeypatch.setattr(worker_module, "_create_reminders", worker.stop)

    worker.run()

    assert results() == [None]


@pytest.mark.django_db
def test_a_fault_with_one_player_does_not_stop_the_others() -> None:
    """AC21d, AC29: an exception is an unknown result, with no second try."""
    scenario = create_preview_scenario("fault")
    create_phone(scenario.owner)
    create_phone(scenario.catcher, "catcher-phone")
    turn_switch(on=True, ago=HOUR)
    add_event(scenario, REQUESTED)
    add_event(scenario, APPROVED)
    sent: list[str] = []

    def answer(installation_id: str, _: AlertMessage) -> SendResult:
        sent.append(installation_id)
        if installation_id == INSTALLATION_ID:
            raise ConnectionError(installation_id)
        return ACCEPTED

    _run_until(NotificationWorker(FakeSender(answer)), lambda: len(sent) == 2)

    assert results() == ["failed", "sent"]


@pytest.mark.django_db
def test_a_result_that_cannot_be_stored_is_stored_later(
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    """AC21d: the worker sends once, and it repeats only the write."""
    scenario = create_preview_scenario("store")
    create_phone(scenario.owner)
    turn_switch(on=True, ago=HOUR)
    add_event(scenario, REQUESTED)
    finish = worker_module.finish_alert
    attempts: list[int] = []
    sends: list[int] = []

    def flaky(*args: Any) -> None:
        attempts.append(1)
        if len(attempts) == 1:
            raise OperationalError("synthetic")
        finish(*args)

    def answer(*_: object) -> SendResult:
        sends.append(1)
        return ACCEPTED

    monkeypatch.setattr(worker_module, "finish_alert", flaky)
    monkeypatch.setattr(
        worker_module.connection, "close_if_unusable_or_obsolete", lambda: None
    )
    _run_until(NotificationWorker(FakeSender(answer)), lambda: len(attempts) == 2)

    assert sends == [1]
    assert results() == ["sent"]


def test_the_worker_survives_a_database_outage(
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    """AC21d, AC21b: it waits while it cannot read the migrations."""
    calls: list[str] = []
    monkeypatch.setattr(worker_module, "_MIGRATION_SECONDS", 0.01)
    worker = NotificationWorker(FakeSender(), poll_seconds=0.01)

    def check() -> None:
        calls.append("check")
        if len(calls) == 1:
            raise OperationalError("synthetic")
        # The second answer: a migration is missing. The third one: ready.
        worker._migrated = len(calls) > 2  # pyright: ignore[reportPrivateUsage]

    def fail(**_: object) -> list[Any]:
        calls.append("claim")
        if calls.count("claim") == 2:
            worker.stop()
        raise DatabaseError("synthetic")

    monkeypatch.setattr(worker, "_check_migrations", check)
    monkeypatch.setattr(worker_module, "claim_alerts", fail)
    monkeypatch.setattr(worker_module, "alerts_on_since", lambda: None)
    monkeypatch.setattr(worker_module, "first_recent_event_id", abs)
    monkeypatch.setattr(
        worker_module.connection, "close_if_unusable_or_obsolete", lambda: None
    )

    worker.run()

    assert calls == ["check"] * 3 + ["claim"] * 2


@pytest.mark.django_db
def test_the_worker_waits_for_a_missing_migration(
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    """AC21b: with every migration applied, the check passes."""
    worker = NotificationWorker(FakeSender())
    check = worker._check_migrations  # pyright: ignore[reportPrivateUsage]
    check()
    assert worker._migrated  # pyright: ignore[reportPrivateUsage]

    from django.db import connection

    with connection.cursor() as cursor:
        cursor.execute(
            "DELETE FROM django_migrations WHERE app = 'player_events' "
            "AND name = '0002_alert_results'"
        )
    check()
    assert not worker._migrated  # pyright: ignore[reportPrivateUsage]


@pytest.mark.django_db
def test_no_log_and_no_sentry_data_shows_an_installation_id() -> None:
    """AC19c: also for an unexpected error whose text holds the ID."""
    scenario = create_preview_scenario("secret")
    create_phone(scenario.owner)
    turn_switch(on=True, ago=HOUR)
    add_event(scenario, REQUESTED)
    sends: list[int] = []

    def answer(installation_id: str, _: AlertMessage) -> SendResult:
        sends.append(1)
        raise ValueError(f"synthetic failure for {installation_id}")

    with (
        sentry_capturing(identity(), traces_sample_rate=1.0) as transport,
        capture_json_stdout() as stdout,
    ):
        with sentry_sdk.start_transaction(name="synthetic-worker"):
            _run_until(NotificationWorker(FakeSender(answer)), lambda: bool(sends))
        sentry_sdk.capture_message("synthetic-event-after-the-send")
        sentry_sdk.flush()

    sent = transport.serialized()
    assert "ValueError" in stdout.text
    assert "notifications_phone" in sent
    assert INSTALLATION_ID not in sent + stdout.text


def test_no_text_form_of_worker_data_shows_an_installation_id() -> None:
    """AC19c."""
    target = worker_module.PhoneTarget(
        pk=1, player_id=2, refreshed_at=timezone.now(), installation_id=INSTALLATION_ID
    )

    assert INSTALLATION_ID not in repr(target) + str(Phone(installation_id="x"))


# --- The sender setting and the process -----------------------------------------


@pytest.mark.parametrize("value", [None, "", "fake"])
def test_the_default_sender_is_the_fake_one(value: str | None) -> None:
    """AC22."""
    assert isinstance(build_sender(parse_sender_name(value)), FakeSender)


def _worker_process(
    code: list[str], environment: dict[str, str]
) -> subprocess.CompletedProcess[str]:
    return subprocess.run(
        [sys.executable, *code],
        env={**minimal_environment(), **WORKER_ENVIRONMENT, **environment},
        capture_output=True,
        text=True,
        check=False,
    )


def test_an_unknown_sender_stops_the_start() -> None:
    """AC22: the error does not repeat the value."""
    completed = _worker_process(
        ["-c", "import config.settings.worker"], {"NOTIFICATION_SENDER": "firebase"}
    )

    assert completed.returncode != 0
    assert "NOTIFICATION_SENDER must be one of: fake." in completed.stderr
    assert "firebase" not in completed.stderr


def test_the_worker_settings_need_and_hold_only_three_values() -> None:
    """AC21a (W13): a Clerk, Apple, or storage value is never read."""
    secret = "test-value-that-the-worker-must-ignore"
    completed = _worker_process(
        [
            "-c",
            (
                "from django.conf import settings; "
                "print(settings.DEBUG, settings.NOTIFICATION_SENDER, "
                "settings.DATABASES['default']['CONN_MAX_AGE']); "
                f"print([name for name in dir(settings) if {secret!r} in "
                "str(getattr(settings, name))])"
            ),
        ],
        {
            "CLERK_SECRET_KEY": secret,
            "APPLE_SIGN_IN_PRIVATE_KEY": secret,
            "MEDIA_STORAGE_SECRET_ACCESS_KEY": secret,
        },
    )

    assert completed.returncode == 0, completed.stderr
    assert completed.stdout.splitlines() == ["False fake 60", "[]"]


@pytest.mark.parametrize("missing", ["DATABASE_URL", "DJANGO_SECRET_KEY"])
def test_the_worker_settings_reject_a_missing_value(missing: str) -> None:
    completed = _worker_process(["-c", "import config.settings.worker"], {missing: ""})

    assert completed.returncode != 0
    assert missing in completed.stderr


@skip_on_windows("Windows has no SIGTERM handler for a child process.")
def test_the_command_starts_without_a_database_and_stops_on_sigterm() -> None:
    """AC21c, AC21d: the real process, with an address that refuses connections."""
    process = subprocess.Popen(
        [sys.executable, "-u", "manage.py", "run_notification_worker"],
        env={**minimal_environment(), **WORKER_ENVIRONMENT},
        stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT,
        text=True,
    )
    assert process.stdout is not None
    try:
        for line in process.stdout:
            if "waits for the migrations" in line:
                break
        process.send_signal(signal.SIGTERM)
        output, _ = process.communicate(timeout=10)
    finally:
        process.kill()

    assert process.returncode == 0
    assert "The notification worker stopped." in output
