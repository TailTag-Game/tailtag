"""Runs on the simulation host that systemd starts, with no person present (#336).

ADR 0015 gives the rules. Root owns this code, its tools and its units. The service
user owns only the run state. The SSH login reads a published copy of the evidence.
"""

import argparse
import asyncio
import fcntl
import os
import pwd
import signal
import sys
import time
import uuid
from collections.abc import Callable, Generator, Sequence
from contextlib import contextmanager, suppress
from dataclasses import dataclass
from datetime import UTC, datetime, timedelta
from pathlib import Path
from typing import Final, Literal

import httpx

from . import host_runner
from .host_artifacts import (
    _read,  # pyright: ignore[reportPrivateUsage]
    _write,  # pyright: ignore[reportPrivateUsage]
    exclusive_host,
    publish,
)
from .host_operator import (
    Unattended,
    _prepare,  # pyright: ignore[reportPrivateUsage]
    _private_directory,  # pyright: ignore[reportPrivateUsage]
    read_json,
    run_local_session,
)
from .unattended import read_checkin_url

ARM_PERIOD: Final = timedelta(days=30)
# Profiles start from 08:00 until 10:00 UTC, the run window of the operations guide.
WINDOW_HOURS: Final = range(8, 10)
# By UTC weekday, Monday first. Friday and Sunday have only smoke and normal.
FAMILIES: Final = {
    0: "nightly-post-event",
    1: "nightly-hotspot",
    2: "nightly-retry",
    3: "nightly-soak",
    5: "weekend",
}


@dataclass(frozen=True)
class Host:
    code: Path = Path("/srv/tailtag-simulator")  # Also holds the published evidence.
    state: Path = Path("/var/lib/tailtag-simulator")
    container_user: str = "tailtag_load"
    own_group: Path = Path("/proc/self/cgroup")
    groups: Path = Path("/sys/fs/cgroup")


def _now() -> datetime:
    return datetime.now(UTC)


def _credential(name: str) -> Path:
    return Path(os.environ["CREDENTIALS_DIRECTORY"]) / name


@contextmanager
def _one_at_a_time(host: Host) -> Generator[None]:
    """Keep a smoke run out of the gaps between the profiles of a night."""
    path = host.state / "schedule.lock"
    descriptor = os.open(path, os.O_RDWR | os.O_CREAT | os.O_NOFOLLOW, 0o600)
    try:
        fcntl.flock(descriptor, fcntl.LOCK_EX | fcntl.LOCK_NB)
        yield
    finally:
        os.close(descriptor)


def profiles(kind: str, night: datetime) -> list[str]:
    if kind == "smoke":
        return ["smoke"]
    family = FAMILIES.get(night.weekday())
    return ["smoke", "normal", *([family] if family else [])]


def arm(host: Host) -> None:
    expiry = (_now() + ARM_PERIOD).isoformat(timespec="seconds")
    _write(host.state / "armed.json", {"schema_version": 1, "expires_at": expiry})


def _disarmed(host: Host, now: datetime) -> str | None:
    """Anything but one readable, current arm file means that nothing starts (AC16)."""
    try:
        value = _read(host.state / "armed.json")
        if set(value) != {"schema_version", "expires_at"}:
            return "not_armed"
        expiry = datetime.fromisoformat(value["expires_at"])
        if expiry <= now:
            return "arm_expired"
        # No arm command writes a later date, so this one is not from it.
        return "not_armed" if expiry - now > ARM_PERIOD else None
    except (OSError, ValueError, TypeError):
        return "not_armed"


def refusal(host: Host, kind: str, now: datetime) -> str | None:
    """The reason not to start a profile now, found before anything is written."""
    if kind == "nightly":
        reason = _disarmed(host, now)
        if reason is not None:
            return reason
        if now.hour not in WINDOW_HOURS:
            return "outside_window"
    runs = host.state / "runs"
    try:
        with exclusive_host(host.state):
            if runs.exists() and any(
                os.path.lexists(run / "recovery-hold.json") for run in runs.iterdir()
            ):
                return "held"
            if asyncio.run(host_runner.run_containers()):
                return "leftover_container"
    except BlockingIOError:
        return "host_busy"
    except (OSError, ValueError):
        return "host_unknown"  # Without Docker's answer, a container can be there.
    return None


def _run_profile(host: Host, profile: str, unattended: Unattended) -> bool:
    release = (host.code / "current").resolve(strict=True)
    if release.parent != host.code / "releases":
        raise ValueError("release_rejected")
    workspace = host.code / "operator" / release.name
    committed = workspace / "tools/simulator/host"
    manifests = host.state / "manifests"
    _private_directory(manifests)
    manifest = manifests / "next.json"
    manifest.unlink(missing_ok=True)

    async def session() -> int:
        await _prepare(
            committed / f"{profile}-profile.json",
            committed / "safety.json",
            release / "release.json",
            manifest,
        )
        return await run_local_session(
            read_json(manifest),
            host.state,
            workspace,
            host.code / "tools",
            host.state / "operator-state",
            unattended=unattended,
            releases=host.code / "releases",
        )

    return asyncio.run(session()) == 0


def _run_profiles(host: Host, kind: str, clock: Callable[[], datetime]) -> str:
    try:
        account = pwd.getpwnam(host.container_user)
        unattended = Unattended.load(
            f"{account.pw_uid}:{account.pw_gid}",
            _credential("render-ssh-key"),
            _credential("clerk-secret-key"),
        )
    except (OSError, ValueError, KeyError):
        return "credentials_rejected"
    for profile in profiles(kind, clock()):
        reason = refusal(host, kind, clock())
        if reason is not None:
            return reason
        try:
            passed = _run_profile(host, profile, unattended)
        except Exception:  # noqa: BLE001 - the journal gets no detail of a credential
            passed = False
        print(f"{'PASS' if passed else 'FAIL'} {profile}", flush=True)
        if not passed:
            return f"failed_{profile}"  # The first failure ends the night (AC15).
    return "passed"


def check_in(event: Literal["start", "success", "fail"]) -> bool:
    """Tell the Healthchecks.io check; without a success in time, it alerts."""
    try:
        url = read_checkin_url(_credential("checkin-url"))
        if event != "success":
            url += f"/{event}"
        parameters: dict[str, str] = {}
        if "INVOCATION_ID" in os.environ:  # The same for each command of one start.
            parameters["rid"] = str(uuid.UUID(os.environ["INVOCATION_ID"]))
        with httpx.Client(trust_env=False, timeout=10) as client:
            for attempt in range(3):
                time.sleep(attempt)
                try:
                    # An unknown check and a rate limit also answer 200.
                    response = client.get(url, params=parameters)
                    if response.status_code == 200 and response.text == "OK":
                        return True
                except httpx.HTTPError:
                    continue
    except (OSError, ValueError, KeyError):
        pass
    print(f"WARN check-in {event} not recorded", flush=True)
    return False


def start(host: Host, kind: str, *, clock: Callable[[], datetime] = _now) -> int:
    """Run one night or one smoke run. A night reports its own end (AC22).

    systemd 255 hides the credentials from ExecStopPost, so `finish` cannot report.
    A crash sends no end, and Healthchecks.io then alerts after the grace time.
    """
    if kind == "nightly":
        check_in("start")
    passed, result = False, "interrupted"
    try:
        with _one_at_a_time(host):
            record = {
                "schema_version": 1,
                "started_at": clock().isoformat(timespec="seconds"),
            }
            _write(
                host.state / f"last-{kind}.json", {**record, "result": "interrupted"}
            )
            result = _run_profiles(host, kind, clock)
            last = host.state / f"last-{kind}.json"
            _write(last, {**record, "result": result})
            # The owner reads the result and any hold before the check reports it.
            if kind == "nightly" and not _settle(host) and result == "passed":
                result = "not_settled"
                _write(last, {**record, "result": result})
                _attempt(
                    "not_published",
                    lambda: publish(host.state, host.code, status_only=True),
                )
            passed = result == "passed"
    finally:
        if kind == "nightly":
            check_in("success" if passed else "fail")
    print(f"{'PASS' if passed else 'STOP'} {kind} {result}", flush=True)
    return 0 if passed else 1


def _attempt(name: str, step: Callable[[], object]) -> bool:
    try:
        if step() is not False:
            return True
    except (OSError, ValueError):
        pass
    print(f"WARN {name}", flush=True)
    return False


def _end_unit_processes(host: Host) -> bool:
    """Kill the rest of this run's unit; True when only this process is left.

    After `systemctl stop`, systemd runs `finish` while a Docker client or a runner can
    still live, and such a client can create a container after the sweep.
    """
    group = host.own_group.read_text().strip().removeprefix("0::")
    if not Path(group).name.startswith("tailtag-sim@"):
        return False
    members = host.groups / group.lstrip("/") / "cgroup.procs"
    for _ in range(50):
        others = set(map(int, members.read_text().split())) - {os.getpid()}
        if not others:
            return True
        for pid in others:
            with suppress(ProcessLookupError):
                os.kill(pid, signal.SIGKILL)
        time.sleep(0.1)
    return False


def _settle(host: Host) -> bool:
    """Remove the run containers and publish the evidence; the caller holds the lock."""
    swept = _attempt(
        "containers_remain",
        lambda: asyncio.run(host_runner.remove_run_containers(host.state)),
    )
    # A container that stays must not hide the evidence.
    published = _attempt("not_published", lambda: publish(host.state, host.code))
    return swept and published


def finish(host: Host, kind: str) -> int:
    """Remove leftovers and publish the evidence (AC20). It reads no credential.

    systemd runs this after every stop of a run, and after a restart of the host.
    """

    def settle() -> bool:
        with _one_at_a_time(host):
            return _settle(host)

    # After a restart of the host, nothing is left to end.
    ended = kind == "boot" or _attempt(
        "processes_remain", lambda: _end_unit_processes(host)
    )
    settled = _attempt("not_settled", settle) and ended
    return 0 if settled else 1


def recover(host: Host, run_id: str) -> int:
    """Resolve one hold with the trusted receipt on standard input, then publish."""
    with _one_at_a_time(host):
        if not asyncio.run(host_runner.remove_run_containers(host.state)):
            raise ValueError("containers_remain")
        result = host_runner.main(
            ["recovery-resolve", "--root", str(host.state), "--run-id", run_id]
            + ["--receipt", "-"]
        )
        publish(host.state, host.code)
    return result


def main(argv: Sequence[str] | None = None, host: Host | None = None) -> int:
    host = host or Host()
    parser = argparse.ArgumentParser()
    commands = parser.add_subparsers(dest="command", required=True)
    for name in ("nightly", "smoke", "arm", "disarm", "boot"):
        commands.add_parser(name)
    commands.add_parser("finish").add_argument("kind", choices=("nightly", "smoke"))
    commands.add_parser("recover").add_argument("run_id")
    args = parser.parse_args(argv)
    os.umask(0o077)
    try:
        if args.command in ("nightly", "smoke"):
            return start(host, args.command)
        if args.command == "finish":
            return finish(host, args.kind)
        if args.command == "boot":  # A power loss skips every stop command.
            return finish(host, "boot")
        if args.command == "recover":
            return recover(host, args.run_id)
        if args.command == "arm":
            arm(host)
        else:
            (host.state / "armed.json").unlink(missing_ok=True)
        _attempt(
            "not_published", lambda: publish(host.state, host.code, status_only=True)
        )
        return 0
    except BlockingIOError:
        print("REFUSED another run is active", flush=True)
    except Exception:  # noqa: BLE001 - the journal gets no detail of a credential
        print("FAIL host_schedule", flush=True)
    return 1


if __name__ == "__main__":
    sys.exit(main())
