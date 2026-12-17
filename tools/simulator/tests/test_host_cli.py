"""#228 U2: manifest binding through actual convention and prepare entrypoints."""

import asyncio
import getpass
import hashlib
import importlib
import json
import os
import tempfile
import threading
import uuid
from collections.abc import Callable, Generator, Mapping
from contextlib import contextmanager
from copy import deepcopy
from dataclasses import dataclass
from pathlib import Path
from typing import Any, cast

import httpx
import pytest
from convention_support import CONFIG, Rig, rig
from journey_support import JourneyWorld
from pool_support import DEPLOYMENT_ID, INSTANCE_ID, POOL, SECRET, SHA
from reconciliation_support import FakeInspectionChannel
from report_support import read_report
from test_journeys import Rig as JourneysRigParts
from test_journeys import make_rig as make_journeys_rig

from tailtag_simulator import clerk
from tailtag_simulator.__main__ import main
from tailtag_simulator.host_bridge import BridgeServer, BridgeSession
from tailtag_simulator.host_operator import main as operator_main
from tailtag_simulator.reconciliation import Role
from tailtag_simulator.safety import resolve_safety_policy
from tailtag_simulator.traffic_config import resolve_request_traffic_config
from tailtag_simulator.unattended import secret_pipe

RUN = "55555555-5555-4555-8555-555555555555"
IDENTITY: dict[str, object] = {
    "source_sha": SHA,
    "deployment_id": DEPLOYMENT_ID,
    "environment": "staging",
}
IMAGE = "sha256:" + "d" * 64
SENTINEL = "SENTINEL-private-secret"


def host_manifest() -> dict[str, object]:
    return {
        "schema_version": 1,
        "run_id": RUN,
        "scenario_id": "convention-baseline",
        "scenario_version": 3,
        "seed": -7,
        "configuration": resolve_request_traffic_config(
            {
                **CONFIG,
                "traffic": {
                    "segments": [{"duration_seconds": 0.05, "start": 0, "end": 0}],
                    "bursts": [],
                    "think_seconds": 0,
                },
            }
        ),
        "safety": resolve_safety_policy({"population": 50, "final_seconds": 5}),
        "backend_identity": dict(IDENTITY),
        "release": {
            "simulator_sha": "b" * 40,
            "dependency_lock_sha256": "c" * 64,
            "image_id": IMAGE,
            "platform": "linux/amd64",
        },
    }


def section(value: dict[str, object], key: str) -> dict[str, object]:
    return cast(dict[str, object], value[key])


def packaged_source(root: Path) -> dict[str, object]:
    """Real packaged provenance, following the existing CLI test's filesystem seam."""
    simulator = Path(__file__).parents[1]
    checkout = simulator.parents[1]
    files = {
        "pyproject.toml": (simulator / "pyproject.toml").read_bytes(),
        "uv.lock": (simulator / "uv.lock").read_bytes(),
    }
    for directory, destination in (
        (simulator / "tailtag_simulator", "tailtag_simulator"),
        (
            checkout / "services/api/simulation_fixtures/images",
            "services/api/simulation_fixtures/images",
        ),
    ):
        for path in directory.rglob("*"):
            if path.is_file() and path.suffix in {".py", ".json", ".jpg"}:
                files[f"{destination}/{path.relative_to(directory)}"] = (
                    path.read_bytes()
                )
    for name, content in files.items():
        path = root / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(content)
    hashes = {
        name: hashlib.sha256(content).hexdigest() for name, content in files.items()
    }
    source: dict[str, object] = {
        "schema_version": 1,
        "simulator_sha": "b" * 40,
        "dependency_lock_sha256": hashes["uv.lock"],
        "manifest": hashes,
    }
    (root / "source.json").write_text(json.dumps(source))
    return source


def cli_files(root: Path, value: dict[str, object]) -> list[str]:
    root.mkdir(parents=True, exist_ok=True)
    config = section(value, "configuration")
    paths = {
        "manifest": value,
        "config": {
            key: item for key, item in config.items() if key not in {"pool", "family"}
        },
        "safety": value["safety"],
    }
    for name, content in paths.items():
        (root / f"{name}.json").write_text(json.dumps(content, indent=2))
    return [
        "convention",
        "--pool",
        POOL,
        "--family",
        "baseline",
        "--scenario-version",
        "3",
        "--seed",
        "-7",
        "--config",
        str(root / "config.json"),
        "--safety-config",
        str(root / "safety.json"),
        "--host-manifest",
        str(root / "manifest.json"),
        "--report-dir",
        str(root / "reports"),
    ]


def install_http(
    monkeypatch: pytest.MonkeyPatch, handler: Callable[[httpx.Request], Any]
) -> None:
    original = httpx.AsyncClient.__init__

    def initialize(self: httpx.AsyncClient, *args: Any, **kwargs: Any) -> None:
        if kwargs.get("transport") is None:
            kwargs["transport"] = httpx.MockTransport(handler)
        original(self, *args, **kwargs)

    monkeypatch.setattr(httpx.AsyncClient, "__init__", initialize)


@contextmanager
def bridge(
    value: dict[str, object], run: "Rig | JourneysRig", directory: Path
) -> Generator[list[tuple[str, dict[str, object]]]]:
    """Actual bridge on a separate loop; only its external relay boundary is fake."""
    seen: list[tuple[str, dict[str, object]]] = []

    async def dispatch(
        channel: str, request: dict[str, object]
    ) -> tuple[str, dict[str, object]]:
        seen.append((channel, deepcopy(request)))
        arguments = section(request, "arguments")
        if channel == "pool":
            data = await run.leases.call(
                str(request["operation"]), str(request["pool"]), arguments
            )
        elif channel == "fixture":
            data = await run.fixtures.call(str(request["operation"]), arguments)
        else:
            data = dict(
                await run.inspection.inspect(
                    str(arguments["pool"]),
                    str(arguments["run_id"]),
                    cast(dict[str, int], arguments["identities"]),
                )
            )
        return "PASS", dict(data)

    loop = asyncio.new_event_loop()
    session = BridgeSession(value, dispatch)
    if not directory.exists():
        directory.mkdir(mode=0o700)
    server = BridgeServer.for_paths(
        session, directory / "rpc.sock", directory / "health.sock"
    )
    ready = threading.Event()
    errors: list[Exception] = []

    def serve() -> None:
        asyncio.set_event_loop(loop)
        try:
            loop.run_until_complete(server.start())
            ready.set()
            loop.run_forever()
        except Exception as error:  # noqa: BLE001 - report owned loop startup to caller
            errors.append(error)
            ready.set()

    thread = threading.Thread(target=serve, name="tailtag-228-cli-bridge")
    thread.start()
    try:
        assert ready.wait(5), "owned bridge did not start"
        if errors:
            raise errors[0]
        yield seen
    finally:
        try:
            if not errors and loop.is_running():

                async def shutdown() -> None:
                    try:
                        await asyncio.wait_for(server.close(), 3)
                    finally:
                        pending = asyncio.all_tasks() - {asyncio.current_task()}
                        for task in pending:
                            task.cancel()
                        await asyncio.gather(*pending, return_exceptions=True)

                asyncio.run_coroutine_threadsafe(shutdown(), loop).result(timeout=5)
        finally:
            if loop.is_running():
                loop.call_soon_threadsafe(loop.stop)
            thread.join(timeout=5)
            assert not thread.is_alive(), "owned bridge thread failed to stop"
            loop.close()


@pytest.fixture
def secret_on_stdin() -> Generator[Callable[[], None]]:
    """Replace file descriptor 0 with the pipe that the host runner hands over.

    The strict umask proves that the supervisor can read the evidence under any umask.
    """
    saved, umask = os.dup(0), os.umask(0o077)

    def install() -> None:
        reader = secret_pipe(SECRET.encode())
        os.dup2(reader, 0)
        os.close(reader)

    yield install
    os.dup2(saved, 0)
    os.close(saved)
    os.umask(umask)


@pytest.mark.parametrize("stage_fault", [None, "limit", "symlink", "unattended"])
def test_host_cli_binds_manifest_uuid_socket_channels_and_stage_only_capture(
    tmp_path: Path,
    monkeypatch: pytest.MonkeyPatch,
    secret_on_stdin: Callable[[], None],
    stage_fault: str | None,
) -> None:
    value = host_manifest()
    source = packaged_source(tmp_path / "source")
    section(value, "release")["dependency_lock_sha256"] = source[
        "dependency_lock_sha256"
    ]
    module = importlib.import_module("tailtag_simulator.__main__")
    monkeypatch.setattr(module, "REPOSITORY_ROOT", tmp_path / "source")
    # Match the synthetic /v1/instance identity from the existing HTTP rig;
    # leave real ClerkAdmin fingerprint/domain verification intact.
    monkeypatch.setattr(
        clerk,
        "INSTANCE_FINGERPRINT",
        hashlib.sha256(INSTANCE_ID.encode()).hexdigest()[:16],
    )
    run = rig(tmp_path / "boundary")

    async def respond(request: httpx.Request) -> httpx.Response:
        transport = (
            run.world.api_transport
            if request.url.host == "staging.tailtag.app"
            else run.world.clerk_transport
        )
        return await transport.handle_async_request(request)

    install_http(monkeypatch, respond)
    stage_log = tmp_path / "cli" / "stages.log"

    def prompt(*_args: object, **_kwargs: object) -> str:
        # Raw diagnostic output remains on the inherited terminal, never in the
        # stage artifact. The secret itself still enters through the prompt seam.
        print(SENTINEL)
        if stage_fault == "limit":
            emit = cast(Callable[[str], None], module._emit)  # pyright: ignore[reportPrivateUsage]
            emit("PASS simulation " + "x" * (1024 * 1024))
        return SECRET

    monkeypatch.setattr(getpass, "getpass", prompt)
    stdin_tty = True
    monkeypatch.setattr("sys.stdin.isatty", lambda: stdin_tty)
    monkeypatch.setattr("sys.stderr.isatty", lambda: True)
    args = cli_files(tmp_path / "cli", value)
    unattended = stage_fault == "unattended"
    if unattended:
        # #336 AC12: the same run takes its secret from a pipe and never prompts.
        stage_fault = None
        args.append("--unattended")
        stdin_tty = False
        secret_on_stdin()
    if stage_fault == "symlink":
        foreign = tmp_path / "foreign.log"
        foreign.write_text("foreign-owner-evidence")
        stage_log.symlink_to(foreign)
    with tempfile.TemporaryDirectory(prefix="t228-", dir="/tmp") as path:
        # for_paths needs an owner-only directory, which the bridge helper creates.
        directory = Path(path).resolve() / "s"
        with bridge(value, run, directory) as seen:
            code = main(
                [
                    *args,
                    "--host-socket-dir",
                    str(directory),
                    "--stage-log",
                    str(stage_log),
                ]
            )
    if stage_fault:
        assert code != 0
        if stage_fault == "symlink":
            assert (tmp_path / "foreign.log").read_text() == "foreign-owner-evidence"
        else:
            assert stage_log.stat().st_size <= 1024 * 1024
        return
    assert code == 0
    assert (
        "PASS provenance" in stage_log.read_text()
        or "PASS target" in stage_log.read_text()
    )
    assert SENTINEL not in stage_log.read_text()
    assert SECRET not in stage_log.read_text()
    reports = list((tmp_path / "cli/reports").rglob("*.json"))
    assert len(reports) == 1
    # Unattended, the supervisor is another user in the group of the container (AC8).
    for path in (stage_log, reports[0]):
        assert path.stat().st_mode & 0o777 == (0o640 if unattended else 0o600)
    report = read_report(reports[0])
    assert report["run_id"] == RUN
    assert report["schema_version"] == 6
    assert report["scenario"]["version"] == 3
    assert report["outcome"] == "passed"
    assert {channel for channel, _ in seen} == {"pool", "fixture", "inspection"}
    assert [
        request["operation"]
        for _, request in seen
        if request["operation"] != "heartbeat"
    ] == [
        "retained_counts",
        "allocate",
        "provision",
        "inspect-population-v2",
        "cleanup",
        "release",
    ]
    for _, request in seen:
        assert request["expected_identity"] == IDENTITY
        arguments = section(request, "arguments")
        if request["operation"] != "retained_counts":
            assert arguments["run_id"] == RUN
    assert set(run.world.ended_sessions) == set(run.world.opened_sessions)


@pytest.mark.parametrize(
    "fault",
    [
        "missing-directory",
        "missing-manifest",
        "version",
        "family",
        "pool",
        "seed",
        "configuration",
        "safety",
        "source",
    ],
)
def test_incompatible_host_cli_fails_before_credentials_network_or_launcher(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch, fault: str
) -> None:
    value = host_manifest()
    source = packaged_source(tmp_path / "source")
    section(value, "release")["dependency_lock_sha256"] = source[
        "dependency_lock_sha256"
    ]
    module = importlib.import_module("tailtag_simulator.__main__")
    monkeypatch.setattr(module, "REPOSITORY_ROOT", tmp_path / "source")
    args = cli_files(tmp_path / "cli", value) + [
        "--host-socket-dir",
        str(tmp_path / "unused"),
    ]
    if fault == "missing-directory":
        del args[-2:]
    elif fault == "missing-manifest":
        at = args.index("--host-manifest")
        del args[at : at + 2]
    elif fault in {"version", "family", "pool", "seed"}:
        flag = "--scenario-version" if fault == "version" else f"--{fault}"
        args[args.index(flag) + 1] = {
            "version": "1",
            "family": "retry",
            "pool": "other",
            "seed": "8",
        }[fault]
    else:
        if fault == "source":
            section(value, "release")["simulator_sha"] = "e" * 40
        elif fault == "safety":
            section(value, "safety")["requests"] = 9999
        else:
            section(value, "configuration")["casual"] = 3
        (tmp_path / "cli/manifest.json").write_text(json.dumps(value, indent=2))

    def forbidden(*_args: object, **_kwargs: object) -> Any:
        pytest.fail("incompatible host configuration crossed an external boundary")

    monkeypatch.setattr(getpass, "getpass", forbidden)
    monkeypatch.setattr(httpx.AsyncHTTPTransport, "handle_async_request", forbidden)
    monkeypatch.setattr(asyncio, "create_subprocess_exec", forbidden)
    try:
        assert main(args) != 0
    except SystemExit as failure:
        assert failure.code != 0


@pytest.mark.parametrize("fault", [None, "changed-identity"])
def test_prepare_verifies_staging_without_mutation_and_writes_fresh_private_manifest(
    tmp_path: Path,
    monkeypatch: pytest.MonkeyPatch,
    fault: str | None,
    capsys: pytest.CaptureFixture[str],
) -> None:
    value = host_manifest()
    profile = {
        key: value[key]
        for key in ("scenario_id", "scenario_version", "seed", "configuration")
    }
    release = {
        "schema_version": 1,
        **section(value, "release"),
        "archive_sha256": "e" * 64,
    }
    for name, data in (
        ("profile", profile),
        ("safety", value["safety"]),
        ("release", release),
    ):
        (tmp_path / f"{name}.json").write_text(json.dumps(data, indent=2))
    seen: list[tuple[str, str]] = []
    identity_reads = 0

    def respond(request: httpx.Request) -> httpx.Response:
        nonlocal identity_reads
        seen.append((request.method, str(request.url)))
        if request.url.path == "/health/ready":
            return httpx.Response(200, json={"status": "ok"})
        assert request.url.path == "/health/identity"
        identity_reads += 1
        identity = dict(IDENTITY)
        if fault and identity_reads == 2:
            identity["source_sha"] = "f" * 40
            identity["deployment_id"] = SENTINEL
        return httpx.Response(200, json=identity)

    install_http(monkeypatch, respond)
    uuids: list[str] = []
    for index in range(1 if fault else 2):
        output = tmp_path / f"manifest-{index}.json"
        code = operator_main(
            [
                "prepare",
                "--profile",
                str(tmp_path / "profile.json"),
                "--safety-config",
                str(tmp_path / "safety.json"),
                "--release",
                str(tmp_path / "release.json"),
                "--output",
                str(output),
            ]
        )
        if fault:
            assert code != 0
            assert not output.exists()
        else:
            assert code == 0
            actual = cast(dict[str, object], json.loads(output.read_text()))
            run_id = str(actual["run_id"])
            assert str(uuid.UUID(run_id)) == run_id
            uuids.append(run_id)
            assert actual == {**value, "run_id": run_id}
            assert os.stat(output).st_mode & 0o777 == 0o600
    assert all(
        method == "GET" and url.startswith("https://staging.tailtag.app/health/")
        for method, url in seen
    )
    assert len(set(uuids)) == len(uuids)
    assert SENTINEL not in "".join(capsys.readouterr())


# #230 U1: every committed profile prepares through the real operator path.
HOST_DIR = Path(__file__).parents[1] / "host"
STANDARD_PROFILES = [
    "smoke-profile.json",
    "normal-profile.json",
    "nightly-post-event-profile.json",
    "nightly-hotspot-profile.json",
    "nightly-retry-profile.json",
    "nightly-soak-profile.json",
    "weekend-profile.json",
]
PERSONAS = (
    "normal_owners",
    "popular_owners",
    "casual",
    "active",
    "heavy",
    "retry_prone",
)


def committed(name: str) -> dict[str, object]:
    return cast(dict[str, object], json.loads((HOST_DIR / name).read_text()))


def prepare_committed(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch, profile: str, safety: str
) -> tuple[int, Path, list[str]]:
    release = {
        "schema_version": 1,
        **section(host_manifest(), "release"),
        "archive_sha256": "e" * 64,
    }
    (tmp_path / "release.json").write_text(json.dumps(release))
    seen: list[str] = []

    def respond(request: httpx.Request) -> httpx.Response:
        seen.append(request.url.path)
        if request.url.path == "/health/ready":
            return httpx.Response(200, json={"status": "ok"})
        return httpx.Response(200, json=IDENTITY)

    install_http(monkeypatch, respond)
    output = tmp_path / "manifest.json"
    code = operator_main(
        [
            "prepare",
            "--profile",
            str(HOST_DIR / profile),
            "--safety-config",
            str(HOST_DIR / safety),
            "--release",
            str(tmp_path / "release.json"),
            "--output",
            str(output),
        ]
    )
    return code, output, seen


@pytest.mark.parametrize(
    ("profile", "safety"),
    [(name, "safety.json") for name in STANDARD_PROFILES]
    + [
        ("expiration-profile.json", "expiration-safety.json"),
        ("request-limit-profile.json", "request-limit-safety.json"),
    ],
)
def test_every_committed_profile_prepares_with_its_intended_safety_file(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch, profile: str, safety: str
) -> None:
    code, output, _ = prepare_committed(tmp_path, monkeypatch, profile, safety)
    assert code == 0
    prepared = cast(dict[str, object], json.loads(output.read_text()))
    wrapper = committed(profile)
    assert prepared["scenario_id"] == wrapper["scenario_id"]
    assert prepared["seed"] == wrapper["seed"]


@pytest.mark.parametrize(
    "safety", ["safety.json", "expiration-safety.json", "request-limit-safety.json"]
)
def test_committed_safety_checks_fit_inside_their_own_request_ceiling(
    safety: str,
) -> None:
    # Every target check sends three counted requests (targets.verify_target):
    # one check per poll and one per 60 s lease heartbeat, for the whole run.
    policy = cast(dict[str, float], json.loads((HOST_DIR / safety).read_text()))
    checks = policy["seconds"] / policy["poll_seconds"] + policy["seconds"] / 60
    assert 3 * checks <= 0.8 * policy["requests"]


def test_every_committed_profile_drain_outlasts_one_think_sleep() -> None:
    # A worker holds its actor slot through think_seconds. A drain window no
    # longer than that stops a run that ends mid-sleep with `drain` (AC12 run).
    short: dict[str, tuple[float, float]] = {}
    profiles = sorted(HOST_DIR.glob("*-profile.json"))
    assert profiles
    for path in profiles:
        resolved = resolve_request_traffic_config(
            cast(dict[str, object], committed(path.name)["configuration"])
        )
        drain = cast(dict[str, float], resolved["limits"])["drain_seconds"]
        think = cast(dict[str, float], resolved["traffic"])["think_seconds"]
        if drain <= think:
            short[path.name] = (drain, think)
    assert short == {}


@pytest.mark.parametrize(
    ("profile", "safety"),
    [
        ("expiration-profile.json", "safety.json"),
        ("normal-profile.json", "expiration-safety.json"),
        ("weekend-profile.json", "expiration-safety.json"),
    ],
)
def test_committed_profile_with_the_wrong_tier_safety_file_is_refused_before_network(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch, profile: str, safety: str
) -> None:
    code, output, seen = prepare_committed(tmp_path, monkeypatch, profile, safety)
    assert code != 0
    assert not output.exists()
    assert seen == []


def test_committed_cadence_profiles_keep_their_documented_population_shape() -> None:
    def personas(name: str) -> dict[str, int]:
        config = cast(dict[str, object], committed(name)["configuration"])
        return {key: cast(int, config[key]) for key in PERSONAS}

    weekend = personas("weekend-profile.json")
    assert sum(weekend.values()) == 50
    assert all(count > 0 for count in weekend.values())
    for name in STANDARD_PROFILES:
        if name.startswith("nightly-"):
            assert sum(personas(name).values()) <= 20


# #230 U2: journeys runs through the same bound-host entrypoint and bridge.
class RoleKeyedInspection:
    """The relay's wire form names roles by string; the journeys fake takes Role."""

    def __init__(self, inner: FakeInspectionChannel) -> None:
        self.inner = inner

    async def inspect(
        self, pool: str, run_id: str, identities: Mapping[str, int]
    ) -> Mapping[str, object]:
        return await self.inner.inspect(
            pool, run_id, {Role(name): index for name, index in identities.items()}
        )


@dataclass
class JourneysRig:
    leases: Any
    fixtures: Any
    inspection: RoleKeyedInspection


def journeys_host_manifest() -> dict[str, object]:
    value = host_manifest()
    value.update(
        scenario_id="journeys",
        scenario_version=2,
        seed=0,
        configuration={"pool": POOL},
        safety=resolve_safety_policy({"population": 50, "final_seconds": 5}),
    )
    return value


def test_host_journeys_runs_through_bridge_channels_with_manifest_identity(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    value = journeys_host_manifest()
    source = packaged_source(tmp_path / "source")
    section(value, "release")["dependency_lock_sha256"] = source[
        "dependency_lock_sha256"
    ]
    module = importlib.import_module("tailtag_simulator.__main__")
    monkeypatch.setattr(module, "REPOSITORY_ROOT", tmp_path / "source")
    monkeypatch.setattr(
        clerk,
        "INSTANCE_FINGERPRINT",
        hashlib.sha256(INSTANCE_ID.encode()).hexdigest()[:16],
    )
    parts: JourneysRigParts = make_journeys_rig(JourneyWorld())
    run = JourneysRig(
        parts.leases, parts.fixtures, RoleKeyedInspection(parts.inspection)
    )

    async def respond(request: httpx.Request) -> httpx.Response:
        transport = (
            parts.world.api_transport
            if request.url.host == "staging.tailtag.app"
            else parts.world.clerk_transport
        )
        return await transport.handle_async_request(request)

    install_http(monkeypatch, respond)

    def secret(*_args: object, **_kwargs: object) -> str:
        return SECRET

    monkeypatch.setattr(getpass, "getpass", secret)
    monkeypatch.setattr("sys.stdin.isatty", lambda: True)
    monkeypatch.setattr("sys.stderr.isatty", lambda: True)
    root = tmp_path / "cli"
    root.mkdir()
    (root / "manifest.json").write_text(json.dumps(value))
    with tempfile.TemporaryDirectory(prefix="t230-", dir="/tmp") as path:
        directory = Path(path).resolve() / "s"
        with bridge(value, run, directory) as seen:
            code = main(
                [
                    "journeys",
                    "--pool",
                    POOL,
                    "--scenario-version",
                    "2",
                    "--seed",
                    "0",
                    "--host-manifest",
                    str(root / "manifest.json"),
                    "--host-socket-dir",
                    str(directory),
                    "--stage-log",
                    str(root / "stages.log"),
                    "--report-dir",
                    str(root / "reports"),
                ]
            )
    assert code == 0
    reports = list((root / "reports").rglob("*.json"))
    assert len(reports) == 1
    report = read_report(reports[0])
    assert report["run_id"] == RUN
    assert report["outcome"] == "passed"
    assert (root / "stages.log").stat().st_mode & 0o777 == 0o600
    # Every privileged call crossed the bridge, none a local launcher.
    assert {channel for channel, _ in seen} == {"pool", "fixture", "inspection"}
    fixed = {"allocate", "provision", "inspect", "cleanup", "release"}
    operations = [
        request["operation"] for _, request in seen if request["operation"] in fixed
    ]
    assert operations == ["allocate", "provision", "inspect", "cleanup", "release"]
    provision = next(r for _, r in seen if r["operation"] == "provision")
    assert section(provision, "arguments") == {
        "run_id": RUN,
        "pool": POOL,
        "owners": [1, 2],
        "catchers": [3, 4, 5, 6],
        "extras": [7],
        "fursuits_per_owner": 2,
    }
    assert set(parts.world.ended_sessions) == set(parts.world.opened_sessions)
