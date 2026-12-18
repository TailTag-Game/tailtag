"""#336: scheduled runs with no person present.

Docker, the runner, the relay, Staging and Healthchecks.io are the substituted outside
processes. State files, locks, credentials and the published evidence are real.
"""

import io
import json
import os
import shutil
import stat
import subprocess
import sys
import uuid
from collections.abc import Generator
from datetime import UTC, datetime, timedelta
from pathlib import Path
from types import SimpleNamespace
from typing import Any

import httpx
import pytest
from test_host_artifacts import evidence, receipt
from test_host_cli import HOST_DIR, IDENTITY, RUN, SENTINEL, install_http, section
from test_host_collect import host_run, inventory, operator_evidence, snapshot
from test_host_runtime import (
    CID,
    CLERK_SECRET,
    RUNNER,
    TASK,
    executable,
    host_manifest,
    owned_root,
    records,
)

from tailtag_simulator import host_schedule
from tailtag_simulator.host_artifacts import admit_run, exclusive_host, publish
from tailtag_simulator.host_schedule import Host, finish, main, refusal, start

MONDAY = datetime(2026, 12, 14, 8, 15, tzinfo=UTC)
CHECKIN = "https://hc-ping.com/" + "a" * 8 + "-aaaa" * 3 + "-" + "a" * 12
HELD = "aaaaaaaa-0000-4000-8000-000000000001"


class Rig:
    """The installed layout: root's code tree, private state and three credentials."""

    def __init__(self, root: Path, monkeypatch: pytest.MonkeyPatch) -> None:
        self.root = root
        self.host = Host(
            root / "code",
            root / "state",
            own_group=root / "own-group",
            groups=root / "groups",
        )
        unit = "system.slice/tailtag-sim@nightly.service"
        (root / "own-group").write_text(f"0::/{unit}\n")
        self.members = root / "groups" / unit / "cgroup.procs"
        self.members.parent.mkdir(parents=True)
        self.members.write_text(f"{os.getpid()}\n")
        self.checkins: list[tuple[str, dict[str, str]]] = []
        self.shown: list[str | None] = []  # The shared result when a check-in comes.
        self.checkin_answer: tuple[int, str] = (200, "OK")
        self.clock = lambda: MONDAY
        sha = str(section(host_manifest(), "release")["simulator_sha"])
        code = self.host.code
        release, workspace = code / "releases" / sha, code / "operator" / sha
        for directory in (
            release / ".venv/bin",
            workspace / "services/api",
            code / "tools/bin",
            code / "runs",
            code / "operator-state",
            root / "bin",
            root / "home",
            root / "credentials",
        ):
            directory.mkdir(parents=True)
        self.host.state.mkdir(mode=0o700)
        (code / "current").symlink_to(release)
        shutil.copytree(HOST_DIR, workspace / "tools/simulator/host")
        (workspace / "Taskfile.yml").write_text("version: '3'\n")
        (release / "release.json").write_text(
            json.dumps(
                {
                    "schema_version": 1,
                    **section(host_manifest(), "release"),
                    "archive_sha256": "e" * 64,
                }
            )
        )
        (root / "manifest.json").write_text(json.dumps(host_manifest()))
        (root / "scenario").write_text("released")
        # The smoke profile allocates 7 accounts from the pool of the host.
        runner = RUNNER.replace('"p1"', '"host228"').replace("count=8", "count=7")
        task = TASK.replace(", 53]", "]").replace('"released": 8', '"released": 7')
        executable(release / ".venv/bin/python", runner.format(root=str(root), run=RUN))
        executable(code / "tools/bin/task", task.format(root=str(root)))
        executable(code / "tools/uv", "")
        self.containers("")
        for name, content in (
            ("render-ssh-key", "KEY-SENTINEL"),
            ("clerk-secret-key", CLERK_SECRET),
            ("checkin-url", CHECKIN),
        ):
            (root / "credentials" / name).write_text(content)
            (root / "credentials" / name).chmod(0o400)
        monkeypatch.setenv("CREDENTIALS_DIRECTORY", str(root / "credentials"))
        monkeypatch.setenv("HOME", str(root / "home"))
        monkeypatch.setenv("PATH", f"{root / 'bin'}{os.pathsep}{os.environ['PATH']}")
        monkeypatch.setenv("INVOCATION_ID", "c" * 32)
        monkeypatch.setattr(uuid, "uuid4", lambda: uuid.UUID(RUN))
        # The host's third user is not here: a different UID that shares our group.
        account = SimpleNamespace(pw_uid=os.getuid() + 1, pw_gid=os.getgid())
        monkeypatch.setattr(
            host_schedule.pwd, "getpwnam", {"tailtag_load": account}.__getitem__
        )
        waits: list[float] = []
        monkeypatch.setattr(host_schedule.time, "sleep", waits.append)

        def staging(request: httpx.Request) -> httpx.Response:
            ready = request.url.path == "/health/ready"
            return httpx.Response(200, json={"status": "ok"} if ready else IDENTITY)

        install_http(monkeypatch, staging)

        def healthchecks(request: httpx.Request) -> httpx.Response:
            address = str(request.url.copy_with(query=None))
            assert address.startswith(CHECKIN)
            self.checkins.append(
                (address.removeprefix(CHECKIN), dict(request.url.params))
            )
            shared = self.host.code / "operator-state/last-nightly.json"
            self.shown.append(
                json.loads(shared.read_text())["result"] if shared.exists() else None
            )
            status, text = self.checkin_answer
            return httpx.Response(status, text=text)

        real = httpx.Client.__init__

        def initialize(self: httpx.Client, **options: Any) -> None:
            assert options["trust_env"] is False  # No proxy sees the address.
            real(self, transport=httpx.MockTransport(healthchecks), **options)

        monkeypatch.setattr(httpx.Client, "__init__", initialize)

    def containers(self, listing: str, *, works: bool = True) -> None:
        """Docker lists these containers, and `rm` never succeeds."""
        (self.root / "bin/docker").unlink(missing_ok=True)
        executable(
            self.root / "bin/docker",
            f"import sys\nif sys.argv[1] != 'ps' or not {works}: raise SystemExit(1)\n"
            f"sys.stdout.write({listing!r})\n",
        )

    def arm(self, expiry: datetime = MONDAY + timedelta(days=1)) -> None:
        path = self.host.state / "armed.json"
        path.unlink(missing_ok=True)
        path.write_text(
            json.dumps({"schema_version": 1, "expires_at": expiry.isoformat()})
        )
        path.chmod(0o600)

    def result(self, kind: str) -> str:
        return json.loads((self.host.state / f"last-{kind}.json").read_text())["result"]


@pytest.fixture
def rig(monkeypatch: pytest.MonkeyPatch) -> Generator[Rig]:
    with owned_root() as root:
        yield Rig(root, monkeypatch)


def test_a_scheduled_smoke_runs_to_settled_published_evidence(
    rig: Rig, capsys: pytest.CaptureFixture[str]
) -> None:
    """AC7, AC9, AC12, AC19: the installed layout, unarmed and at any hour."""
    assert start(rig.host, "smoke", clock=lambda: MONDAY.replace(hour=20)) == 0
    entries = records(rig.root / "runner.jsonl")
    assert [entry["op"] for entry in entries] == ["prepare", "run", "recovery-resolve"]
    assert entries[1]["stdin"] == [True, CLERK_SECRET]
    argv = entries[1]["argv"]
    assert argv[argv.index("--root") + 1] == str(rig.host.state)
    assert entries[0]["payload"]["scenario_id"] == "journeys"
    assert finish(rig.host, "smoke") == 0
    shared = rig.host.code / "operator-state"
    assert {path.name for path in shared.iterdir()} == {
        f"{RUN}.used.json",
        f"{RUN}.bridge.json",
        "last-smoke.json",
    }
    assert json.loads((shared / "last-smoke.json").read_text())["result"] == "passed"
    assert rig.checkins == []  # Only the nightly has a check.
    output = capsys.readouterr()
    assert output.out.splitlines()[-2:] == ["PASS smoke", "PASS smoke passed"]
    assert SENTINEL not in output.out + output.err


@pytest.mark.parametrize(
    ("day", "family"),
    [
        (14, ["nightly-post-event"]),
        (15, ["nightly-hotspot"]),
        (16, ["nightly-retry"]),
        (17, ["nightly-soak"]),
        (18, []),
        (19, ["weekend"]),
        (20, []),
    ],
)
def test_the_night_follows_the_cadence_and_ends_at_the_first_failure(
    rig: Rig, monkeypatch: pytest.MonkeyPatch, day: int, family: list[str]
) -> None:
    """AC14, AC15."""
    ran: list[str] = []
    failing = ""

    def run(_host: Host, profile: str, _credentials: object) -> bool:
        ran.append(profile)
        return profile != failing

    monkeypatch.setattr(host_schedule, "_run_profile", run)
    night = MONDAY.replace(day=day)
    rig.arm(night + timedelta(days=1))
    assert start(rig.host, "nightly", clock=lambda: night) == 0
    assert ran == ["smoke", "normal", *family]
    ran.clear()
    failing = "normal"
    assert start(rig.host, "nightly", clock=lambda: night) == 1
    assert ran == ["smoke", "normal"]
    assert rig.result("nightly") == "failed_normal"


def test_each_profile_of_a_night_checks_the_arm_file_again(
    rig: Rig, monkeypatch: pytest.MonkeyPatch
) -> None:
    """AC16: `disarm` during the night stops the profiles that have not started."""

    def run(host: Host, _profile: str, _credentials: object) -> bool:
        assert main(["disarm"], host) == 0
        return True

    monkeypatch.setattr(host_schedule, "_run_profile", run)
    rig.arm()
    assert start(rig.host, "nightly", clock=rig.clock) == 1
    assert rig.result("nightly") == "not_armed"


@pytest.mark.parametrize(
    ("fault", "reason"),
    [
        ("none", None),
        ("disarmed", "not_armed"),
        ("unreadable", "not_armed"),
        ("no-timezone", "not_armed"),
        ("far-expiry", "not_armed"),
        ("expired", "arm_expired"),
        ("early", "outside_window"),
        ("late", "outside_window"),
        ("held", "held"),
        ("busy", "host_busy"),
        ("container", "leftover_container"),
        ("docker-down", "host_unknown"),
    ],
)
def test_a_profile_is_refused_before_anything_is_written(
    rig: Rig, fault: str, reason: str | None
) -> None:
    """AC14, AC16, AC17, AC19: smoke has the same checks, without the arm file and the window."""
    now, state = MONDAY, rig.host.state
    rig.arm()
    if fault == "disarmed":
        (state / "armed.json").unlink()
    elif fault == "unreadable":
        (state / "armed.json").write_text("{")
    elif fault == "no-timezone":
        rig.arm((MONDAY + timedelta(days=1)).replace(tzinfo=None))
    elif fault == "far-expiry":
        rig.arm(MONDAY + timedelta(days=30, seconds=1))
    elif fault == "expired":
        rig.arm(MONDAY)
    elif fault in ("early", "late"):
        now = MONDAY.replace(hour=7, minute=59)
        if fault == "late":
            now = MONDAY.replace(hour=10, minute=0)
        rig.arm(now + timedelta(days=1))
    elif fault == "held":
        host_run(state, HELD, "held")
    elif fault == "container":
        rig.containers(f"{CID} {HELD}\n")
    elif fault == "docker-down":
        rig.containers("", works=False)
    (state / "host.lock").touch(mode=0o600)
    before = snapshot(state)
    shared_checks = reason if fault in _SHARED_FAULTS else None
    if fault == "busy":
        with exclusive_host(state):
            assert refusal(rig.host, "nightly", now) == reason
            assert refusal(rig.host, "smoke", now) == shared_checks
    else:
        assert refusal(rig.host, "nightly", now) == reason
        assert refusal(rig.host, "smoke", now) == shared_checks
    assert snapshot(state) == before


_SHARED_FAULTS = ("held", "busy", "container", "docker-down")


def test_arm_allows_thirty_days_and_shows_the_expiry(rig: Rig) -> None:
    """AC16."""
    assert main(["arm"], rig.host) == 0
    now = datetime.now(UTC)
    in_window = now.replace(hour=9)
    for days, reason in ((1, None), (29, None), (31, "arm_expired")):
        night = in_window + timedelta(days=days)
        assert refusal(rig.host, "nightly", night) == reason
    shown = rig.host.code / "operator-state/armed.json"
    assert shown.read_bytes() == (rig.host.state / "armed.json").read_bytes()
    assert main(["disarm"], rig.host) == 0
    assert not shown.exists()


@pytest.mark.parametrize("credential", ["render-ssh-key", "clerk-secret-key"])
def test_a_bad_credential_starts_no_profile(rig: Rig, credential: str) -> None:
    """AC10: nothing is prepared, so no hold needs a person."""
    (rig.root / "credentials" / credential).chmod(0o644)
    assert start(rig.host, "smoke", clock=rig.clock) == 1
    assert rig.result("smoke") == "credentials_rejected"
    assert records(rig.root / "runner.jsonl") == []


@pytest.mark.parametrize(
    ("night", "event"),
    [
        ("passes", ""),
        ("fails", "/fail"),
        ("container", "/fail"),
        ("publish", "/fail"),
        ("disarmed", "/fail"),
        ("outside", "/fail"),
    ],
)
def test_the_night_reports_its_own_end(
    rig: Rig, monkeypatch: pytest.MonkeyPatch, night: str, event: str
) -> None:
    """AC20, AC22: success only for a passed night whose evidence settled."""

    def run(host: Host, profile: str, _credentials: object) -> bool:
        host_run(host.state, RUN, "settled")
        if profile == "normal" and night == "container":
            rig.containers(f"{CID} {RUN}\n")
        if profile == "normal" and night == "publish":
            (host.code / "runs" / RUN).write_text("in the way")
        return night != "fails"

    monkeypatch.setattr(host_schedule, "_run_profile", run)
    friday = MONDAY.replace(day=18, hour=7 if night == "outside" else 8)
    if night != "disarmed":
        rig.arm(friday + timedelta(days=1))
    assert start(rig.host, "nightly", clock=lambda: friday) == bool(event)
    if night in ("container", "publish"):
        assert rig.result("nightly") == "not_settled"
    rid = {"rid": str(uuid.UUID("c" * 32))}
    assert rig.checkins == [("/start", rid), (event, rid)]
    # The owner can read the result, and any hold, before the check reports it.
    assert rig.shown[-1] == rig.result("nightly")
    published = (rig.host.code / "runs" / RUN / "host.json").exists()
    assert published == (night in ("passes", "fails", "container"))


def test_a_busy_night_still_reports_a_failure(rig: Rig) -> None:
    """AC22: a night that cannot take the schedule lock alerts too."""
    rig.arm()
    lock = host_schedule._one_at_a_time  # pyright: ignore[reportPrivateUsage]
    with lock(rig.host), pytest.raises(BlockingIOError):
        start(rig.host, "nightly", clock=rig.clock)
    assert [event for event, _ in rig.checkins] == ["/start", "/fail"]


def test_the_stop_command_settles_without_the_credentials(
    rig: Rig, monkeypatch: pytest.MonkeyPatch, capsys: pytest.CaptureFixture[str]
) -> None:
    """AC20: systemd 255 hides the credentials from ExecStopPost, so `finish` reads none."""
    host_run(rig.host.state, RUN, "settled")
    monkeypatch.setenv("CREDENTIALS_DIRECTORY", str(rig.root / "hidden"))
    assert finish(rig.host, "nightly") == 0
    assert (rig.host.code / "runs" / RUN / "host.json").exists()
    assert rig.checkins == []
    assert "WARN" not in capsys.readouterr().out


@pytest.mark.parametrize("unit", ["tailtag-sim@nightly.service", "user@1000.service"])
def test_the_rest_of_the_unit_dies_before_the_sweep(rig: Rig, unit: str) -> None:
    """AC20: after `systemctl stop`, a Docker client can still create a container."""
    group = rig.host.groups / "system.slice" / unit
    group.mkdir(exist_ok=True)
    (rig.root / "own-group").write_text(f"0::/system.slice/{unit}\n")
    with subprocess.Popen(["sleep", "60"]) as client:
        (group / "cgroup.procs").write_text(f"{os.getpid()}\n{client.pid}\n")
        # The file still names the client, so the night cannot be a success.
        assert finish(rig.host, "nightly") == 1
        assert rig.checkins == []
        # A command in any other unit kills nothing.
        assert (client.poll() is None) == (unit == "user@1000.service")
        client.kill()


def test_recover_resolves_one_hold_and_publishes_it(
    rig: Rig, monkeypatch: pytest.MonkeyPatch
) -> None:
    """AC20: only a person with a receipt clears a hold, and only for that run."""
    with admit_run(rig.host.state, host_manifest()):
        pass
    assert finish(rig.host, "smoke") == 0
    shown = rig.host.code / "runs" / RUN / "recovery-hold.json"
    assert shown.exists()
    identity = host_manifest()["backend_identity"]
    for disposition, code in (("held", 1), ("released", 0)):
        supplied = {**receipt(RUN, disposition), "backend_identity": identity}
        monkeypatch.setattr(
            sys, "stdin", io.TextIOWrapper(io.BytesIO(json.dumps(supplied).encode()))
        )
        assert main(["recover", RUN], rig.host) == code
        assert shown.exists() == bool(code)


@pytest.mark.parametrize("answer", [(500, "OK"), (200, "OK (not found)")])
def test_a_lost_check_in_never_blocks_a_run_and_never_prints_its_address(
    rig: Rig, capsys: pytest.CaptureFixture[str], answer: tuple[int, str]
) -> None:
    """AC22: Healthchecks.io sees the missing success by itself."""
    rig.checkin_answer = answer
    rig.arm()
    (rig.root / "scenario").write_text("runner_failure")
    assert start(rig.host, "nightly", clock=rig.clock) == 1
    assert "run" in [entry["op"] for entry in records(rig.root / "runner.jsonl")]
    assert [event for event, _ in rig.checkins] == ["/start"] * 3 + ["/fail"] * 3
    output = capsys.readouterr()
    assert "WARN check-in start not recorded" in output.out
    assert "WARN check-in fail not recorded" in output.out
    assert "hc-ping" not in output.out + output.err


def test_a_second_start_never_enters_a_night(
    rig: Rig, monkeypatch: pytest.MonkeyPatch, capsys: pytest.CaptureFixture[str]
) -> None:
    """Between two profiles the host lock is free, so the night has its own lock."""

    def run(host: Host, _profile: str, _credentials: object) -> bool:
        assert main(["smoke"], host) == 1
        return True

    monkeypatch.setattr(host_schedule, "_run_profile", run)
    assert start(rig.host, "smoke", clock=rig.clock) == 0
    assert "REFUSED another run is active" in capsys.readouterr().out


def test_the_published_copy_gives_the_same_inventory_to_a_reader(rig: Rig) -> None:
    """AC9: the login reads the evidence, and the live sockets stay private."""
    state, shared = rig.host.state, rig.host.code
    host_run(state, RUN, "settled")
    host_run(state, HELD, "held")
    (state / "runs" / RUN / "rpc/private").write_text(SENTINEL)
    operator_evidence(state, RUN)
    publish(state, shared)
    assert inventory(shared) == inventory(state)
    for path in (shared / "runs").rglob("*"):
        wanted = 0o750 if path.is_dir() else 0o640
        assert stat.S_IMODE(path.stat().st_mode) == wanted
        assert path.name not in ("rpc", "private")
    first = snapshot(shared)
    publish(state, shared)
    assert snapshot(shared) == first
    # The run settles, and later the host prunes another run's evidence.
    (state / "runs" / HELD / "recovery-hold.json").unlink()
    for name in ("host.json", f"reports/{RUN}.json", "reports/stages.log"):
        (state / "runs" / RUN / name).unlink()
    publish(state, shared)
    assert inventory(shared) == inventory(state)
    assert not (shared / "runs" / HELD / "recovery-hold.json").exists()
    assert not (shared / "runs" / RUN / "host.json").exists()


def test_publishing_never_follows_a_link_out_of_the_run_state(rig: Rig) -> None:
    outside = rig.root / "outside.json"
    outside.write_text(json.dumps(evidence()))
    host_run(rig.host.state, RUN, "settled")
    stages = rig.host.state / "runs" / RUN / "reports/stages.log"
    stages.unlink()
    stages.symlink_to(outside)
    publish(rig.host.state, rig.host.code)
    assert not (rig.host.code / "runs" / RUN / "reports/stages.log").exists()
