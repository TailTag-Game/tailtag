"""Owner-private admission and durable recovery holds for the trusted host."""

import errno
import fcntl
import hashlib
import json
import math
import os
import shutil
import stat
import time
import uuid
from collections.abc import Callable, Generator, Mapping
from contextlib import contextmanager
from pathlib import Path
from typing import Any, NoReturn, cast

from .host_protocol import validate_manifest
from .provenance import _pairs  # pyright: ignore[reportPrivateUsage]
from .reports import validate_report

TOTAL = 1_073_741_824
RESERVE = 33_554_432
MAX_EVIDENCE_BYTES = 33_554_432
MAX_INVENTORY_RUNS = 64
MAX_DROP_FILE_BYTES = 1_048_576


def _reject() -> NoReturn:
    raise ValueError("host_artifacts_rejected")


def _uuid(value: object) -> str:
    if not isinstance(value, str) or str(uuid.UUID(value)) != value:
        _reject()
    return str(value)


def _private(
    path: Path, *, socket_allowed: bool = False, group_mode: int | None = None
) -> None:
    info = path.lstat()
    allowed = stat.S_ISDIR(info.st_mode) or stat.S_ISREG(info.st_mode)
    allowed |= socket_allowed and stat.S_ISSOCK(info.st_mode)
    mode = stat.S_IMODE(info.st_mode)
    if (
        not allowed
        or (stat.S_ISREG(info.st_mode) and info.st_nlink != 1)
        or info.st_uid != os.getuid()
        or mode not in {0o700 if path.is_dir() else 0o600, group_mode}
    ):
        _reject()


def _group_mode(item: Path) -> int | None:
    """The only run paths that `open_workload` shares with the container's group."""
    if item.parent.name == "rpc":
        return {"rpc.sock": 0o660, "manifest.json": 0o640}.get(item.name)
    return {"rpc": 0o710, "drop": 0o770}.get(item.name)


def _dropped_size(item: Path) -> int:
    """Size of one file that the container's user owns, so its owner proves nothing."""
    try:
        info = item.lstat()
    except FileNotFoundError:
        return 0  # The report writer replaces its temporary files while we look.
    if not stat.S_ISREG(info.st_mode) or info.st_nlink != 1:
        _reject()
    return info.st_size


def _tree(path: Path, *, skip: Path | None = None) -> int:
    """Check every path and add up the sizes; `skip` leaves out one subtree's content."""
    _private(path)
    size = 0
    for item in path.rglob("*"):
        if skip is not None and skip in item.parents:
            continue
        if item.parent.name == "drop":
            size += _dropped_size(item)
            continue
        _private(
            item,
            socket_allowed=item.name in {"rpc.sock", "health.sock"},
            group_mode=_group_mode(item),
        )
        if item.is_file():
            size += item.stat().st_size
    return size


def _read(path: Path) -> dict[str, Any]:
    _private(path)
    if path.stat().st_size > 65536:
        _reject()
    value: object = json.loads(path.read_text(), object_pairs_hook=_pairs)
    if not isinstance(value, dict):
        _reject()
    return cast(dict[str, Any], value)


def _sync_directory(path: Path) -> None:
    fd = os.open(path, os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW)
    try:
        os.fsync(fd)
    finally:
        os.close(fd)


def _write(path: Path, value: Mapping[str, object]) -> None:
    payload = json.dumps(value, sort_keys=True, allow_nan=False).encode()
    if len(payload) > 65536:
        _reject()
    _write_bytes(path, payload)


def _write_bytes(path: Path, payload: bytes, *, gid: int | None = None) -> None:
    """Replace one file in one step; `gid` lets that group read it."""
    temporary = path.with_name(path.name + ".tmp")
    temporary.unlink(missing_ok=True)  # A crash can leave one behind.
    fd = os.open(temporary, os.O_WRONLY | os.O_CREAT | os.O_EXCL | os.O_NOFOLLOW, 0o600)
    try:
        with os.fdopen(fd, "wb") as stream:
            stream.write(payload)
            stream.flush()
            if gid is not None:
                os.fchown(fd, -1, gid)
                os.fchmod(fd, 0o640)
            os.fsync(stream.fileno())
        os.replace(temporary, path)
        _sync_directory(path.parent)
    finally:
        temporary.unlink(missing_ok=True)


def _collect_drop(base: Path) -> None:
    """Copy the container's report and stage log into the private evidence directory.

    The container's user controls every name, type and size in the drop, so nothing is
    followed, only regular files count and each read is bounded.
    """
    drop = os.open(base / "drop", os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW)
    try:
        for name in (f"{base.name}.json", "stages.log"):
            if (base / "reports" / name).exists():
                continue
            try:
                fd = os.open(
                    name, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK, dir_fd=drop
                )
            except FileNotFoundError:
                continue
            with os.fdopen(fd, "rb") as stream:
                info = os.fstat(fd)
                if not stat.S_ISREG(info.st_mode) or info.st_nlink != 1:
                    _reject()
                payload = stream.read(MAX_DROP_FILE_BYTES + 1)
            if len(payload) > MAX_DROP_FILE_BYTES:
                _reject()
            _write_bytes(base / "reports" / name, payload)
    finally:
        os.close(drop)


def _close_workload(base: Path) -> None:
    """Collect and remove the drop, then make every shared path private again.

    Call it only when no container can write there. Afterwards the run directory is
    the same as one of an attended run, so an older runner accepts it too.
    """
    if not (base / "drop").exists():
        return
    _collect_drop(base)
    for item in (base / "drop").iterdir():
        item.unlink()
    (base / "drop").rmdir()
    _unshare(base)


def _unshare(base: Path) -> None:
    rpc = base / "rpc"
    (rpc / "manifest.json").unlink(missing_ok=True)
    if (rpc / "rpc.sock").exists():
        (rpc / "rpc.sock").chmod(0o600)
    rpc.chmod(0o700)
    _sync_directory(rpc)
    _sync_directory(base)


def _set_drop_aside(root: Path, base: Path) -> None:
    """Keep a refused drop for a person, outside the evidence of any run.

    A rename works for every content, also for a directory that only the container's
    user can empty, so a bad drop never stands between a person and the next run.
    """
    kept = root / "refused-drops"
    kept.mkdir(mode=0o700, exist_ok=True)
    _private(kept)
    (base / "drop").rename(kept / base.name)
    (kept / base.name).chmod(0o700)
    _sync_directory(kept)
    _unshare(base)


def _clear_hold(base: Path) -> None:
    _private(base / "recovery-hold.json")
    (base / "recovery-hold.json").unlink()
    _sync_directory(base)


def _receipt(value: object, manifest: Mapping[str, object]) -> dict[str, Any]:
    if not isinstance(value, dict) or set(cast(dict[str, Any], value)) != {
        "schema_version",
        "run_id",
        "backend_identity",
        "disposition",
    }:
        _reject()
    value = cast(dict[str, Any], value)
    if (
        type(value["schema_version"]) is not int
        or value["schema_version"] != 1
        or value["run_id"] != manifest["run_id"]
        or value["backend_identity"] != manifest["backend_identity"]
        or value["disposition"] not in {"released", "no_mutation"}
    ):
        _reject()
    return value


class RunArtifacts:
    """Paths and evidence owned by one admission's still-held flock."""

    def __init__(
        self, root: Path, manifest: dict[str, object], clock: Callable[[], float]
    ):
        self.root = root
        self.manifest = manifest
        self.clock = clock
        self.base = root / "runs" / str(manifest["run_id"])
        self.report_dir = self.base / "reports"
        self.stage_log_path = self.report_dir / "stages.log"
        self.companion_path = self.base / "host.json"

    def open_workload(self, gid: int) -> Path:
        """Share the RPC socket, a manifest copy and an empty drop with one group.

        The run directory stays private, so only a bind mount reaches these paths.
        Control files, holds and receipts are never shared. Returns the drop.
        """
        rpc, drop = self.base / "rpc", self.base / "drop"
        _write(rpc / "manifest.json", self.manifest)
        drop.mkdir(mode=0o700)
        for path, mode in (
            (rpc / "rpc.sock", 0o660),
            (rpc / "manifest.json", 0o640),
            (rpc, 0o710),
            (drop, 0o770),
        ):
            os.chown(path, -1, gid, follow_symlinks=False)
            path.chmod(mode)
        return drop

    def collect_drop(self) -> None:
        _collect_drop(self.base)

    def close_workload(self) -> None:
        _close_workload(self.base)

    def check_budget(self) -> None:
        used = _tree(self.root / "runs")
        current = _tree(self.base)
        if (
            used > TOTAL
            or current >= RESERVE
            or (
                self.stage_log_path.exists()
                and self.stage_log_path.stat().st_size > 1_048_576
            )
            or shutil.disk_usage(self.root).free < RESERVE - current
        ):
            _reject()

    def record_completion(
        self, evidence: Mapping[str, object], *, require_pass: bool = False
    ) -> None:
        """Validate and durably record completion without settling recovery."""
        self.check_budget()
        if evidence.get("run_id") != self.manifest["run_id"]:
            _reject()
        report = self.report_dir / f"{self.manifest['run_id']}.json"
        report_attribution = "unavailable"
        if require_pass and not report.exists():
            _reject()
        if report.exists():
            _private(report)
            validated = cast(
                dict[str, Any], validate_report(json.loads(report.read_text()))
            )
            release = cast(dict[str, Any], self.manifest["release"])
            if (
                validated["run_id"] != self.manifest["run_id"]
                or validated["source"]["provenance"] != "clean"
                or validated["source"]["simulator_sha"]["value"]
                != release["simulator_sha"]
                or validated["source"]["runtime"]["dependency_lock_sha256"]["value"]
                != release["dependency_lock_sha256"]
            ):
                _reject()
            starting = validated["target"]["starting"]["value"]
            safety = validated["safety"]["target"]["identity"]
            if starting is not None and safety is not None:
                report_attribution = (
                    "matched"
                    if starting == safety == self.manifest["backend_identity"]
                    else "mismatched"
                )
            if require_pass and (
                validated["outcome"] != "passed" or report_attribution != "matched"
            ):
                _reject()
        completed = self.clock()
        if not math.isfinite(completed):
            _reject()
        # Persist completion even if the trusted settlement receipt is absent.
        _write(
            self.companion_path,
            {
                "schema_version": 1,
                "run_id": self.manifest["run_id"],
                "completed_at": completed,
                "evidence": {**evidence, "report_attribution": report_attribution},
            },
        )
        self.check_budget()

    def record_health(self, diagnostics: Mapping[str, object]) -> None:
        """Best-effort supervision-health summary; callers ignore its failure."""
        _write(self.base / "control" / "health.json", diagnostics)

    def finalize(
        self, evidence: Mapping[str, object], recovery_receipt: object = None
    ) -> None:
        self.record_completion(evidence)
        trusted = _receipt(recovery_receipt, self.manifest)
        _write(self.base / "control" / "recovery.json", trusted)
        self.check_budget()
        _clear_hold(self.base)


@contextmanager
def exclusive_host(root: Path) -> Generator[None]:
    if not root.is_absolute() or any(
        parent.is_symlink() for parent in (root, *root.parents)
    ):
        _reject()
    _private(root)
    path = root / "host.lock"
    fd = os.open(path, os.O_RDWR | os.O_CREAT | os.O_NOFOLLOW, 0o600)
    try:
        _private(path)
        fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
        yield
    finally:
        os.close(fd)


def _prune(runs: Path, now: float) -> None:
    _tree(runs)
    for base in runs.iterdir():
        _uuid(base.name)
        if not base.is_dir() or (base / "recovery-hold.json").exists():
            _reject()
        companion = base / "host.json"
        if not companion.exists():
            continue  # A prepared socket skeleton is validated during admission.
        completed = _read(companion).get("completed_at")
        if type(completed) not in {int, float} or not math.isfinite(
            cast(float, completed)
        ):
            _reject()
        age = now - cast(float, completed)
        if age >= 7 * 86400:
            (base / "reports" / "stages.log").unlink(missing_ok=True)
        if age >= 30 * 86400:
            # Delete only the fixed completed evidence classes; retain UUID marker.
            (base / "reports" / f"{base.name}.json").unlink(missing_ok=True)
            companion.unlink()


@contextmanager
def admit_run(
    root: Path,
    manifest: Mapping[str, object],
    *,
    clock: Callable[[], float] = time.time,
) -> Generator[RunArtifacts]:
    supplied = validate_manifest(dict(manifest))
    run_id = _uuid(supplied["run_id"])
    with exclusive_host(root):
        runs = root / "runs"
        runs.mkdir(mode=0o700, exist_ok=True)
        _prune(runs, clock())
        if _tree(runs) + RESERVE > TOTAL or shutil.disk_usage(root).free < RESERVE:
            _reject()
        base = runs / run_id
        if base.exists():
            expected = {"rpc", "control"}
            if {p.name for p in base.iterdir()} != expected:
                _reject()
            rpc, control = base / "rpc", base / "control"
            for socket_path in (rpc / "rpc.sock", control / "health.sock"):
                if socket_path.exists() and not stat.S_ISSOCK(
                    socket_path.lstat().st_mode
                ):
                    _reject()
            if (
                {p.name for p in rpc.iterdir()} - {"rpc.sock"}
                or {p.name for p in control.iterdir()}
                - {"health.sock", "manifest.json"}
                or _read(control / "manifest.json") != supplied
            ):
                _reject()
        else:
            base.mkdir(mode=0o700)
            (base / "rpc").mkdir(mode=0o700)
            (base / "control").mkdir(mode=0o700)
            _write(base / "control" / "manifest.json", supplied)
        (base / "reports").mkdir(mode=0o700)
        _write(base / "recovery-hold.json", {"schema_version": 1, "run_id": run_id})
        # A prepared manifest may have arrived before this admission. Flush its
        # bytes and every containing directory, not just the hold's parent.
        manifest_fd = os.open(
            base / "control" / "manifest.json", os.O_RDONLY | os.O_NOFOLLOW
        )
        try:
            os.fsync(manifest_fd)
        finally:
            os.close(manifest_fd)
        for directory in (
            base / "reports",
            base / "rpc",
            base / "control",
            base,
            runs,
            root,
        ):
            _sync_directory(directory)
        yield RunArtifacts(root, supplied, clock)


def resolve_recovery(root: Path, run_id: str, receipt: Mapping[str, object]) -> bool:
    """Clear one hold with a trusted receipt; False when the drop had to be set aside.

    The caller proves first that no container of this run remains.
    """
    accepted = True
    with exclusive_host(root):
        runs = root / "runs"
        _private(runs)
        base = runs / _uuid(run_id)
        _tree(base, skip=base / "drop")
        manifest = validate_manifest(_read(base / "control" / "manifest.json"))
        if manifest["run_id"] != run_id:
            _reject()
        trusted = _receipt(dict(receipt), manifest)
        hold = _read(base / "recovery-hold.json")
        if (
            set(hold) != {"schema_version", "run_id"}
            or type(hold["schema_version"]) is not int
            or hold["schema_version"] != 1
            or hold["run_id"] != run_id
        ):
            _reject()
        try:
            # A crash can leave the report where the container wrote it.
            _close_workload(base)
        except (OSError, ValueError):
            _set_drop_aside(root, base)
            accepted = False
        companion = base / "host.json"
        if companion.exists():
            _read(companion)  # Preserve original runtime evidence verbatim.
        else:
            _write(
                companion,
                {
                    "schema_version": 1,
                    "run_id": run_id,
                    "completed_at": time.time(),
                    "evidence": {
                        "schema_version": 1,
                        "run_id": run_id,
                        "status": "manual_recovered",
                    },
                },
            )
        _write(base / "control" / "recovery.json", trusted)
        _clear_hold(base)
    return accepted


def _contents(
    directory: int, parts: tuple[str, ...], *, optional: bool = False
) -> bytes | None:
    """Read one regular file below `directory`, never following links.

    The file must belong to the owner of its folder. That is the caller, except for
    published evidence, which another login reads (#336).
    `optional` maps an absent, linked, special or empty file to None; everything
    else unusable raises. Non-blocking opens keep a FIFO from stalling the scan.
    """
    opened: list[int] = []
    try:
        current = directory
        for name in parts[:-1]:
            current = os.open(
                name,
                os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW,
                dir_fd=current,
            )
            opened.append(current)
        try:
            fd = os.open(
                parts[-1],
                os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK,
                dir_fd=current,
            )
        except OSError as error:
            if optional and error.errno in {errno.ENOENT, errno.ELOOP}:
                return None
            raise
        opened.append(fd)
        info = os.fstat(fd)
        if not stat.S_ISREG(info.st_mode):
            if optional:
                return None
            _reject()
        if info.st_uid != os.fstat(current).st_uid:
            _reject()
        data = bytearray()
        while chunk := os.read(fd, MAX_EVIDENCE_BYTES + 1 - len(data)):
            data += chunk
            if len(data) > MAX_EVIDENCE_BYTES:
                _reject()
        if not data:
            if optional:
                return None
            _reject()
        return bytes(data)
    finally:
        for fd in opened:
            os.close(fd)


def _digest(data: bytes | None) -> dict[str, object] | None:
    if data is None:
        return None
    return {"sha256": hashlib.sha256(data).hexdigest(), "bytes": len(data)}


def _completed_at(host: bytes) -> float:
    if len(host) > 65536:
        _reject()
    value: object = json.loads(host, object_pairs_hook=_pairs)
    if not isinstance(value, dict):
        _reject()
    completed = cast(dict[str, Any], value).get("completed_at")
    if type(completed) not in {int, float} or not math.isfinite(cast(float, completed)):
        _reject()
    return float(cast(float, completed))


def _exists(directory: int, name: str) -> bool:
    try:
        os.lstat(name, dir_fd=directory)
    except FileNotFoundError:
        return False
    return True


def _operator_evidence(top: int, name: str) -> bytes | None:
    try:
        return _contents(top, ("operator-state", name), optional=True)
    except FileNotFoundError:
        return None  # No operator-state directory: no run has operator evidence.


def _run_files(
    top: int, runs: int, run_id: str
) -> tuple[str, dict[str, object] | None, float]:
    """Classify one run directory, reading nothing outside its fixed evidence.

    The states are held, incomplete, settled and pruned (nothing left to collect).
    """
    base = os.open(run_id, os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW, dir_fd=runs)
    try:
        if _exists(base, "recovery-hold.json"):
            return "held", None, 0.0
        try:
            control = os.open(
                "control", os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW, dir_fd=base
            )
        except OSError:
            return "incomplete", None, 0.0
        try:
            recovered = _exists(control, "recovery.json")
        finally:
            os.close(control)
        if recovered and not _exists(base, "host.json"):
            return "pruned", None, 0.0
        try:
            host = _contents(base, ("host.json",))
            files: dict[str, object] = {
                "report": _digest(_contents(base, ("reports", f"{run_id}.json"))),
                "stages": _digest(
                    _contents(base, ("reports", "stages.log"), optional=True)
                ),
                "host": _digest(host),
            }
            for kind in ("used", "bridge"):
                evidence = _operator_evidence(top, f"{run_id}.{kind}.json")
                if evidence is not None:
                    files[kind] = _digest(evidence)
            _contents(base, ("control", "recovery.json"))  # Presence and ownership.
            assert host is not None
            return "settled", files, _completed_at(host)
        except (OSError, ValueError, AssertionError):
            return "incomplete", None, 0.0  # Includes anything vanished mid-read.
    finally:
        os.close(base)


STATUS_FILES = ("armed.json", "last-nightly.json", "last-smoke.json")


def publish(root: Path, shared: Path, *, status_only: bool = False) -> None:
    """Copy evidence and schedule status to where the SSH login can read it (#336 AC9).

    The login is in the group of `shared/runs` and can only read. Run state stays
    private, because `_private` refuses group access and the bridge sockets are there.
    The copy has the layout that `inventory_runs` and the collection expect.
    """
    gid = (shared / "runs").stat().st_gid
    top = os.open(root, os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW)

    def mirror(parts: tuple[str, ...], target: Path) -> None:
        try:
            payload = _contents(top, parts, optional=True)
        except FileNotFoundError:
            payload = None
        if payload is None:
            target.unlink(missing_ok=True)
            return
        if target.exists() and target.read_bytes() == payload:
            return
        missing = [p for p in target.parents if not p.exists()]
        for directory in reversed(missing):
            directory.mkdir(mode=0o700)
            os.chown(directory, -1, gid)
            directory.chmod(0o750)
        _write_bytes(target, payload, gid=gid)

    try:
        for name in STATUS_FILES:
            mirror((name,), shared / "operator-state" / name)
        if status_only or not (root / "runs").exists():
            return
        for run_id in sorted(p.name for p in (root / "runs").iterdir()):
            _uuid(run_id)
            for kind in ("used", "bridge"):
                name = f"{run_id}.{kind}.json"
                mirror(("operator-state", name), shared / "operator-state" / name)
            # The hold goes last: a run never looks settled before its evidence is there.
            for parts in (
                ("control", "manifest.json"),
                ("control", "health.json"),
                ("reports", "stages.log"),
                ("reports", f"{run_id}.json"),
                ("host.json",),
                ("control", "recovery.json"),
                ("recovery-hold.json",),
            ):
                mirror(
                    ("runs", run_id, *parts), shared.joinpath("runs", run_id, *parts)
                )
    finally:
        os.close(top)


def inventory_runs(root: Path) -> dict[str, object]:
    """Read-only, lock-free listing of host runs; never writes, prunes or waits."""
    if not root.is_absolute():
        _reject()
    top = os.open(root, os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW)
    try:
        runs = os.open("runs", os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW, dir_fd=top)
    except BaseException:
        os.close(top)
        raise
    try:
        pending: list[dict[str, object]] = []
        settled: list[tuple[float, dict[str, object]]] = []
        for run_id in sorted(os.listdir(runs)):
            try:
                if str(uuid.UUID(run_id)) != run_id:
                    continue
            except ValueError:
                continue
            try:
                if not stat.S_ISDIR(os.lstat(run_id, dir_fd=runs).st_mode):
                    continue
            except FileNotFoundError:
                continue  # Removed after listing; this listing takes no lock.
            try:
                state, files, completed = _run_files(top, runs, run_id)
            except OSError:
                state, files, completed = "incomplete", None, 0.0
            if state == "pruned":
                continue
            entry: dict[str, object] = {
                "run_id": run_id,
                "state": state,
                "files": files,
            }
            if state == "settled":
                settled.append((completed, entry))
            else:
                pending.append(entry)
        if len(pending) > MAX_INVENTORY_RUNS:
            _reject()
        settled.sort(key=lambda item: (-item[0], str(item[1]["run_id"])))
        room = MAX_INVENTORY_RUNS - len(pending)
        return {
            "schema_version": 1,
            "runs": [*pending, *(entry for _, entry in settled[:room])],
            "omitted": len(settled) - room if len(settled) > room else 0,
        }
    finally:
        os.close(runs)
        os.close(top)
