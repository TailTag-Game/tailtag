"""The loop of the notification worker (#689).

The main thread does all database work. A pool of threads only calls the sender, so a
slow provider never holds a database connection or a lock.
"""

from __future__ import annotations

import logging
import time
from collections.abc import Callable
from concurrent.futures import FIRST_COMPLETED, Future, ThreadPoolExecutor, wait
from dataclasses import dataclass
from typing import Final

from django.db import Error, close_old_connections, connection
from django.db.migrations.executor import MigrationExecutor

from notifications.claims import (
    Claim,
    PhoneTarget,
    alerts_on_since,
    claim_alerts,
    finish_alert,
    first_recent_event_id,
)
from notifications.reminders import create_session_events
from notifications.senders import AlertMessage, Sender, SendOutcome, SendResult
from observability.outcomes import Signal

_logger = logging.getLogger(__name__)

SEND_THREADS: Final = 20
"""100 players who are due together and 0.3 seconds for each send need about 7."""
POLL_SECONDS: Final = 1.0
_REMINDER_SECONDS: Final = 10.0
_FIRST_ID_SECONDS: Final = 60.0
_MIGRATION_SECONDS: Final = 5.0
_MAX_FAILURE_SECONDS: Final = 30.0
# Render stops the process 30 seconds after its first signal.
_STOP_SECONDS: Final = 25.0


@dataclass(slots=True)
class _Started:
    """A claimed alert whose sends run."""

    claim: Claim
    sends: list[tuple[PhoneTarget, Future[SendResult]]]

    @property
    def done(self) -> bool:
        return all(future.done() for _, future in self.sends)


class NotificationWorker:
    """Read events, send alerts, and store each result until ``stop`` is called."""

    def __init__(self, sender: Sender, *, poll_seconds: float = POLL_SECONDS) -> None:
        self._sender = sender
        self._poll_seconds = poll_seconds
        self._stopping = False
        self._migrated = False
        self._started: list[_Started] = []
        self._first_id = 0
        self._next_first_id = 0.0
        self._next_reminders = 0.0
        self._failures = 0

    def stop(self) -> None:
        """Ask the loop to end. A signal handler can call this at any moment."""
        # A plain flag, because an Event can deadlock inside a signal handler.
        self._stopping = True

    def run(self) -> None:
        """Run until ``stop``, and then finish the sends that started."""
        self._wait_for_migrations()
        pool = ThreadPoolExecutor(SEND_THREADS, thread_name_prefix="alert")
        try:
            while not self._stopping:
                self._pass(pool)
            self._finish_all()
        finally:
            pool.shutdown(wait=False, cancel_futures=True)

    def _wait_for_migrations(self) -> None:
        """Wait while the API has not applied every migration of this image (AC21b)."""
        logged = False
        while not self._stopping:
            if self._try(self._check_migrations) and self._migrated:
                return
            if not logged:
                _logger.warning("The notification worker waits for the migrations.")
                logged = True
            self._sleep(_MIGRATION_SECONDS)

    def _check_migrations(self) -> None:
        executor = MigrationExecutor(connection)
        self._migrated = not executor.migration_plan(executor.loader.graph.leaf_nodes())

    def _pass(self, pool: ThreadPoolExecutor) -> None:
        """Do one round. Each step can fail without stopping the next one."""
        close_old_connections()
        ok = self._finish_done()
        now = time.monotonic()
        if now >= self._next_first_id and self._try(self._move_first_id):
            self._next_first_id = now + _FIRST_ID_SECONDS
        if now >= self._next_reminders:
            self._next_reminders = now + _REMINDER_SECONDS
            ok = self._try(_create_reminders) and ok
        if not self._stopping:
            ok = self._try(lambda: self._claim(pool)) and ok
        self._failures = 0 if ok else self._failures + 1
        self._wait()

    def _move_first_id(self) -> None:
        self._first_id = first_recent_event_id(self._first_id)

    def _claim(self, pool: ThreadPoolExecutor) -> None:
        claims = claim_alerts(
            free_sends=SEND_THREADS - self._running_sends(), first_id=self._first_id
        )
        for claim in claims:
            self._started.append(
                _Started(
                    claim,
                    [
                        (phone, pool.submit(self._send, phone, claim.message))
                        for phone in claim.phones
                    ],
                )
            )

    def _running_sends(self) -> int:
        return sum(
            not future.done()
            for started in self._started
            for _, future in started.sends
        )

    def _send(self, phone: PhoneTarget, message: AlertMessage) -> SendResult:
        """Send on a pool thread. An exception is an unknown result (AC29)."""
        try:
            return self._sender.send(phone.installation_id, message)
        except Exception as error:  # noqa: BLE001 - one phone never stops the others.
            # No message and no traceback: both can hold the installation ID.
            _logger.warning(
                "A notification send failed unexpectedly.",
                extra={
                    "event": str(Signal.NOTIFICATION_ALERT),
                    "error_type": type(error).__name__,
                },
            )
            return SendResult(SendOutcome.UNKNOWN)

    def _finish_done(self) -> bool:
        """Store each finished alert. One that fails to store stays for a repeat."""
        ok = True
        for started in [item for item in self._started if item.done]:
            results = [(phone, future.result()) for phone, future in started.sends]
            if self._try(lambda: finish_alert(started.claim, results)):  # noqa: B023
                self._started.remove(started)
            else:
                ok = False
        return ok

    def _wait(self) -> None:
        """Wait for a free thread, for the next poll, or longer after failures."""
        if self._failures:
            self._sleep(min(2.0 ** (self._failures - 1), _MAX_FAILURE_SECONDS))
            return
        deadline = time.monotonic() + self._poll_seconds
        # Claim again only when half of the threads are free. One claim for each
        # finished send makes many small passes in a rush.
        while not self._stopping:
            running = {
                future
                for started in self._started
                for _, future in started.sends
                if not future.done()
            }
            left = deadline - time.monotonic()
            if left <= 0:
                return
            if not running:
                if self._started:
                    return
                self._sleep(left)
                return
            finished, _ = wait(running, timeout=left, return_when=FIRST_COMPLETED)
            if finished and (len(running) - len(finished)) * 2 <= SEND_THREADS:
                return

    def _finish_all(self) -> None:
        """Wait for the sends that started, and store their results (AC21c)."""
        deadline = time.monotonic() + _STOP_SECONDS
        while self._started and time.monotonic() < deadline:
            wait(
                [future for item in self._started for _, future in item.sends],
                timeout=min(1.0, max(0.0, deadline - time.monotonic())),
                return_when=FIRST_COMPLETED,
            )
            if not self._finish_done():
                time.sleep(0.5)

    def _sleep(self, seconds: float) -> None:
        """Sleep in short steps, so that a stop never waits long."""
        end = time.monotonic() + seconds
        while not self._stopping and (left := end - time.monotonic()) > 0:
            time.sleep(min(left, 0.5))

    def _try(self, step: Callable[[], object]) -> bool:
        """Run one step, and report a failure without its text (AC21d, AC19c)."""
        try:
            step()
        except Exception as error:  # noqa: BLE001 - the worker never exits on a fault.
            _logger.error(
                "A notification worker step failed.",
                extra={
                    "event": str(Signal.NOTIFICATION_ALERT),
                    "error_type": type(error).__name__,
                },
            )
            if isinstance(error, Error):
                # The next step gets a new connection if this one broke.
                connection.close_if_unusable_or_obsolete()
            return False
        return True


def _create_reminders() -> None:
    if alerts_on_since() is not None:
        create_session_events()
