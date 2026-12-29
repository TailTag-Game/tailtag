"""Workers and lock evidence for races on real PostgreSQL.

pg_blocking_pids proves that a worker waits, so no sleep picks a winner.
"""

from __future__ import annotations

from collections.abc import Callable, Generator
from concurrent.futures import Future, ThreadPoolExecutor
from contextlib import contextmanager
from queue import Empty, Queue
from time import monotonic, sleep
from typing import Any

import pytest
from django.db import close_old_connections, connection, transaction

RESULT_SECONDS = 25.0
_WAIT_SECONDS = 5.0


def run_worker(
    action: Callable[[], Any],
    pids: Queue[int] | None = None,
    *,
    lock_timeout_ms: int = 18_000,
) -> Any:
    """Run *action* on this thread's own connection and close it after."""
    close_old_connections()
    try:
        with connection.cursor() as cursor:
            cursor.execute(
                "SELECT set_config('lock_timeout', %s, false)", [str(lock_timeout_ms)]
            )
            cursor.execute("SELECT set_config('statement_timeout', '20000', false)")
            cursor.execute("SELECT pg_backend_pid()")
            row = cursor.fetchone()
        assert row is not None
        if pids is not None:
            pids.put(int(row[0]))
        return action()
    finally:
        connection.close()


def start_blocked(pool: ThreadPoolExecutor, action: Callable[[], Any]) -> Future[Any]:
    """Start *action* and return after PostgreSQL shows that it waits for a lock."""
    pids: Queue[int] = Queue()
    future = pool.submit(run_worker, action, pids)
    pid: int | None = None
    deadline = monotonic() + _WAIT_SECONDS
    while monotonic() < deadline:
        if future.done():
            pytest.fail(f"worker finished before lock evidence: {future.result()!r}")
        if pid is None:
            try:
                pid = pids.get_nowait()
            except Empty:
                pass
        else:
            with connection.cursor() as cursor:
                cursor.execute("SELECT cardinality(pg_blocking_pids(%s))", [pid])
                row = cursor.fetchone()
            assert row is not None
            if row[0]:
                return future
        sleep(0.01)
    pytest.fail("worker did not wait for a lock")


def race(
    hold: Callable[[], object],
    first: Callable[[], Any],
    second: Callable[[], Any],
) -> tuple[Any, Any]:
    """Queue *first*, then *second*, behind the rows that *hold* takes."""
    with ThreadPoolExecutor(max_workers=2) as pool:
        with held(hold):
            one = start_blocked(pool, first)
            two = start_blocked(pool, second)
        return one.result(timeout=RESULT_SECONDS), two.result(timeout=RESULT_SECONDS)


@contextmanager
def held(hold: Callable[[], object]) -> Generator[None]:
    """Keep the locks of *hold* for the block, then roll its writes back."""
    with transaction.atomic():
        hold()
        yield
        transaction.set_rollback(True)
