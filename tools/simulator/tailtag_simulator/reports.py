"""Strict privacy bounded run evidence and atomic filesystem snapshots."""

import copy
import json
import math
import os
import re
import time
import uuid
from collections.abc import Callable, Mapping
from datetime import UTC, datetime
from pathlib import Path
from typing import Any, cast

from tailtag_simulator import reports_v2, reports_v3, reports_v4, reports_v5
from tailtag_simulator.limits import (
    LAUNCHER_TIMEOUT_SECONDS,
    LEASE_TTL_SECONDS,
    MAX_RESPONSE_BYTES,
    REQUEST_TIMEOUT_SECONDS,
    RETENTION_CAP,
)
from tailtag_simulator.owner_only import create_private_file
from tailtag_simulator.safety import SafetyRuntime
from tailtag_simulator.scenarios import (
    ScenarioRejected,
    canonical,
    journey_names,
    resolve_scenario,
)
from tailtag_simulator.targets import STAGING_ORIGIN

STAGES = (
    "provenance",
    "target",
    "setup",
    "simulation",
    "reconciliation",
    "attribution",
    "cleanup",
    "retention",
    "release",
)
CODES = frozenset(
    {
        "FAIL_REPORT",
        "FAIL_PROVENANCE",
        "FAIL_TARGET",
        "FAIL_SETUP",
        "FAIL_SIMULATION",
        "FAIL_RECONCILIATION",
        "FAIL_ATTRIBUTION",
        "FAIL_CLEANUP",
        "FAIL_RETAIN",
        "FAIL_RELEASE",
        "FAIL_INTERRUPTED",
        "FAIL_LEASE",
        "FAIL_RUN_UNKNOWN",
        "FAIL_LIMIT",
        "FAIL_REQUEST",
        "FAIL_BOOTSTRAP",
        "FAIL_LAUNCHER",
        "FAIL_RUN_EXISTS",
        "FAIL_DIRTY",
        "FAIL_INVARIANT",
        "FAIL_ERROR",
        "FAIL_STORAGE",
        "FAIL_VERIFY",
        "FAIL_SLOT",
        "FAIL_INSUFFICIENT",
        "FAIL_RETAINED_LIMIT",
    }
)
CHECKS = frozenset(
    {
        "inspect",
        "contamination",
        "duplicate",
        "missing",
        "unexpected",
        "catch_id",
        "caught_at",
        "provenance",
        "window",
        "history",
        "count",
        "fixture_photo",
        "created_fursuit",
        "avatar",
    }
)
# Request-aware reconciliation checks: schema 6 only (#508).
V6_CHECKS = frozenset({"request_state", "request_duplicate", "request_credit"})


def checks_for(config: Mapping[str, Any]) -> frozenset[str]:
    """The check names a convention report can carry; v3 configs have ``review``."""
    return CHECKS | V6_CHECKS if "review" in config else CHECKS


ROLES = frozenset(
    {"owner0", "owner1", "catcher0", "catcher1", "catcher2", "catcher3", "outsider"}
)
CLEANUP = (
    "convention",
    "enrollment",
    "fursuit",
    "activation",
    "catch",
    "session",
    "credential",
    "image",
    "readmitted",
)


class ReportFailed(Exception):
    """Unapproved report or storage failure; carries no input details."""


def _require(condition: bool) -> None:
    if not condition:
        raise ReportFailed


def _object(value: object, keys: set[str]) -> dict[str, Any]:
    _require(isinstance(value, dict) and set(cast(dict[str, object], value)) == keys)
    return cast(dict[str, Any], value)


def _count(value: object, maximum: int = 1000000) -> bool:
    return type(value) is int and 0 <= value <= maximum


def _number(value: object) -> bool:
    return (
        type(value) in (int, float)
        and math.isfinite(cast(float, value))
        and cast(float, value) >= 0
    )


def _uuid(value: object) -> bool:
    try:
        return isinstance(value, str) and str(uuid.UUID(value)) == value
    except ValueError:
        return False


def _hex(value: object, length: int) -> bool:
    return (
        isinstance(value, str)
        and re.fullmatch(f"[0-9a-f]{{{length}}}", value) is not None
    )


def _timestamp(value: object) -> bool:
    try:
        if not isinstance(value, str) or not value.endswith(("Z", "+00:00")):
            return False
        return datetime.fromisoformat(value).utcoffset() == UTC.utcoffset(None)
    except ValueError:
        return False


def unavailable(reason: str = "not_observed") -> dict[str, object]:
    return {"value": None, "reason": reason}


def observed(value: object) -> dict[str, object]:
    return {"value": value, "reason": None}


def _measurement(value: object, check: Callable[[Any], bool]) -> dict[str, Any]:
    result = _object(value, {"value", "reason"})
    if result["value"] is None:
        _require(
            result["reason"] in ("not_applicable", "not_implemented", "not_observed")
        )
    else:
        _require(result["reason"] is None and check(result["value"]))
    return result


def _source(value: object) -> None:
    source = _object(value, {"simulator_sha", "provenance", "reason", "runtime"})
    sha = _measurement(source["simulator_sha"], lambda v: _hex(v, 40))
    _require(source["provenance"] in ("clean", "unknown", "rejected"))
    if source["provenance"] == "clean":
        _require(source["reason"] is None and sha["value"] is not None)
    else:
        _require(source["reason"] in ("not_observed", "FAIL_PROVENANCE"))
    runtime = _object(source["runtime"], {"python", "httpx", "dependency_lock_sha256"})
    for key in ("python", "httpx"):
        _measurement(
            runtime[key],
            lambda v: (
                isinstance(v, str)
                and re.fullmatch(r"[0-9]{1,3}\.[0-9]{1,3}\.[0-9]{1,3}", v) is not None
            ),
        )
    _measurement(runtime["dependency_lock_sha256"], lambda v: _hex(v, 64))
    if source["provenance"] == "clean":
        _require(all(v["value"] is not None for v in runtime.values()))


def _identity(value: object, name: str) -> bool:
    identity = _object(value, {"source_sha", "deployment_id", "environment"})
    if name == "staging":
        # Render Staging reports no deploy ID (#411).
        return (
            _hex(identity["source_sha"], 40)
            and (identity["deployment_id"] is None or _uuid(identity["deployment_id"]))
            and identity["environment"] == "staging"
        )
    return (
        identity["environment"] is None
        and identity["deployment_id"] is None
        and (identity["source_sha"] is None or _hex(identity["source_sha"], 40))
    )


def _target(value: object, config: Mapping[str, object]) -> None:
    target = _object(
        value, {"name", "origin", "starting", "final", "attribution", "reason"}
    )
    _require(target["name"] == config["target"])
    _require(
        target["origin"]
        == (STAGING_ORIGIN if target["name"] == "staging" else config["base_url"])
    )
    for key in ("starting", "final"):
        _measurement(target[key], lambda v: _identity(v, target["name"]))
    start, final = target["starting"]["value"], target["final"]["value"]
    if start is not None and final is not None and start == final:
        _require(target["attribution"] == "verified" and target["reason"] is None)
    elif start is not None and final is not None:
        _require(
            target["attribution"] == "unverified"
            and target["reason"] == "identity_changed"
        )
    else:
        _require(
            target["attribution"] in ("unverified", "not_observed")
            and target["reason"] in ("not_observed", "identity_unverified")
        )


def _population(scenario: str, config: dict[str, Any]) -> dict[str, object]:
    if scenario.startswith("convention-"):
        return reports_v2.population(config)
    if scenario == "request-limit":
        return {
            "roles": {"owner": REQUEST_LIMIT_OWNERS, "player": REQUEST_LIMIT_PLAYERS},
            "identities": REQUEST_LIMIT_OWNERS + REQUEST_LIMIT_PLAYERS,
            "fixtures": {
                "owners": REQUEST_LIMIT_OWNERS,
                "fursuits_per_owner": REQUEST_LIMIT_FURSUITS,
                "catchers": REQUEST_LIMIT_PLAYERS,
                "outsiders": 0,
                "fursuits": REQUEST_LIMIT_OWNERS * REQUEST_LIMIT_FURSUITS,
            },
        }
    owners = config.get("owners", 2 if scenario == "journeys" else 0)
    fursuits = config.get("fursuits", 2 if scenario == "journeys" else 0)
    catchers = config.get("catchers", 4 if scenario == "journeys" else 0)
    outsiders = int(scenario == "journeys")
    roles = (
        {"player": config.get("count", 1)}
        if scenario in ("smoke", "pool-smoke")
        else {"owner": owners, "catcher": catchers}
    )
    if outsiders:
        roles["outsider"] = outsiders
    return {
        "roles": roles,
        "identities": sum(roles.values()),
        "fixtures": {
            "owners": owners,
            "fursuits_per_owner": fursuits,
            "catchers": catchers,
            "outsiders": outsiders,
            "fursuits": owners * fursuits,
        },
    }


def _limits(scenario: str) -> dict[str, object]:
    pool = scenario != "smoke"
    fixture = scenario in ("fixture-smoke", *JOURNEY_SCENARIOS) or scenario.startswith(
        "convention-"
    )
    definitions = {
        "response_bytes": (MAX_RESPONSE_BYTES, None, "bytes", "per_response"),
        "request_timeout": (REQUEST_TIMEOUT_SECONDS, None, "seconds", "per_request"),
        "lease_ttl": (
            LEASE_TTL_SECONDS if pool else None,
            None if pool else "not_applicable",
            "seconds",
            "lease",
        ),
        "launcher_timeout": (
            LAUNCHER_TIMEOUT_SECONDS if pool else None,
            None if pool else "not_applicable",
            "seconds",
            "per_launcher",
        ),
        "retained_runs": (
            RETENTION_CAP if fixture else None,
            None if fixture else "not_applicable",
            "runs",
            "before_allocation",
        ),
        "request_ceiling": (None, "not_implemented", "requests", "run"),
        "duration_ceiling": (None, "not_implemented", "seconds", "run"),
        "concurrency_ceiling": (None, "not_implemented", "requests", "run"),
    }
    return {
        key: dict(zip(("value", "reason", "unit", "scope"), values, strict=True))
        for key, values in definitions.items()
    }


# Deterministic scenarios with pass/fail journeys and fixture cleanup.
JOURNEY_SCENARIOS = ("journeys", "request-limit")
REQUEST_LIMIT_OWNERS = 8
REQUEST_LIMIT_FURSUITS = 5
REQUEST_LIMIT_PLAYERS = 2
REQUEST_LIMIT_ROLES = frozenset(
    {f"owner{n}" for n in range(REQUEST_LIMIT_OWNERS)}
    | {f"player{n}" for n in range(REQUEST_LIMIT_PLAYERS)}
)


def _journey_checks(scenario: str) -> frozenset[str]:
    """The limit scenario also reports the request checks (#508)."""
    return CHECKS | V6_CHECKS if scenario == "request-limit" else CHECKS


def _results(value: object, scenario: str, version: int = 1) -> None:
    allowed = journey_names(scenario, version)
    checks_allowed = _journey_checks(scenario)
    roles = REQUEST_LIMIT_ROLES if scenario == "request-limit" else ROLES
    result = _object(value, {"journeys", "checks", "cleanup"})
    journeys = _object(result["journeys"], {"items", "passed", "failed", "reason"})
    checks = _object(result["checks"], {"items", "count", "reason"})
    journey_items = cast(list[dict[str, Any]], journeys["items"])
    _require(isinstance(journeys["items"], list) and len(journey_items) <= len(allowed))
    names: list[str] = []
    for raw in journey_items:
        item = _object(raw, {"name", "status"})
        _require(item["name"] in allowed and item["status"] in ("passed", "failed"))
        names.append(item["name"])
    _require(len(set(names)) == len(names))
    for status in ("passed", "failed"):
        _require(
            _count(journeys[status])
            and journeys[status] == sum(i["status"] == status for i in journey_items)
        )
    check_items = cast(list[dict[str, Any]], checks["items"])
    _require(
        isinstance(checks["items"], list)
        and len(check_items) <= 10000
        and _count(checks["count"], len(checks_allowed))
    )
    for raw in check_items:
        item = _object(raw, {"check", "journey", "role", "expected", "observed"})
        _require(
            item["check"] in checks_allowed
            and (item["journey"] is None or item["journey"] in allowed)
            and (item["role"] is None or item["role"] in roles)
            and _count(item["expected"])
            and _count(item["observed"])
        )
    _require(checks["count"] >= len({item["check"] for item in check_items}))
    if scenario not in JOURNEY_SCENARIOS:
        _require(
            journeys
            == {"items": [], "passed": 0, "failed": 0, "reason": "not_applicable"}
            and checks == {"items": [], "count": 0, "reason": "not_applicable"}
        )
    else:
        _require(
            journeys["reason"] in (None, "not_observed")
            and checks["reason"] in (None, "not_observed")
        )
        if journeys["reason"] is not None:
            _require(not journeys["items"])
        if checks["reason"] is not None:
            _require(not checks["items"] and checks["count"] == 0)

    def cleanup(v: object) -> bool:
        return all(_count(n) for n in _object(v, set(CLEANUP)).values())

    _measurement(result["cleanup"], cleanup)
    if scenario not in ("fixture-smoke", *JOURNEY_SCENARIOS):
        _require(result["cleanup"] == unavailable("not_applicable"))


def validate_report(value: object) -> dict[str, object]:
    """Validate the entire external v1 document, returning an isolated copy."""
    return _validate_report(value)


def _validate_report(
    value: object, admitted_scenario: Mapping[str, Any] | None = None
) -> dict[str, object]:
    try:
        if isinstance(value, dict):
            candidate = cast(dict[str, Any], value)
            value = candidate
            if type(candidate.get("schema_version")) is int:
                if candidate["schema_version"] == 4:
                    return reports_v4.validate(candidate, admitted_scenario)
                if candidate["schema_version"] in (5, 6):
                    return reports_v5.validate(candidate, admitted_scenario)
        report = _object(
            value,
            {
                "schema_version",
                "run_id",
                "scenario",
                "source",
                "target",
                "timing",
                "population",
                "profile",
                "limits",
                "phases",
                "correctness",
                "results",
                "performance",
                "outcome",
                "failure",
            },
        )
        _require(
            type(report["schema_version"]) is int
            and report["schema_version"] in (1, 2, 3)
            and _uuid(report["run_id"])
        )
        scenario = _object(
            report["scenario"],
            {
                "id",
                "version",
                "descriptor",
                "descriptor_digest",
                "seed",
                "consumes_randomness",
                "configuration",
            },
        )
        v2 = isinstance(scenario["id"], str) and scenario["id"].startswith(
            "convention-"
        )
        # Traffic evidence: scenario v2 (v1 catch path) and v3 (catch requests).
        v3 = v2 and scenario["version"] in (2, 3)
        _require(report["schema_version"] == (3 if v3 else 2 if v2 else 1))
        _require(
            type(scenario["seed"]) is int
            and scenario["consumes_randomness"] is v2
            and isinstance(scenario["configuration"], dict)
        )
        config = cast(dict[str, Any], scenario["configuration"])
        resolved = (
            admitted_scenario
            if admitted_scenario is not None
            else cast(
                dict[str, Any],
                resolve_scenario(scenario["id"], scenario["version"], config),
            )
        )
        _require(
            all(
                canonical(scenario[key]) == canonical(resolved[key]) for key in resolved
            )
        )
        _source(report["source"])
        _target(report["target"], config)
        timing = _object(
            report["timing"], {"started_at", "ended_at", "duration_seconds"}
        )
        _require(_timestamp(timing["started_at"]))
        _measurement(timing["ended_at"], _timestamp)
        _measurement(timing["duration_seconds"], _number)
        _require(
            canonical(report["population"])
            == canonical(_population(scenario["id"], config))
        )
        expected_limits = _limits(scenario["id"])
        if v3:
            expected_limits = reports_v3.limits(expected_limits, config)
        _require(canonical(report["limits"]) == canonical(expected_limits))
        _require(
            (canonical(report["profile"]) if v3 else report["profile"])
            == (
                canonical(reports_v3.profile(resolved["descriptor"], config))
                if v3
                else {
                    "operations": resolved["descriptor"]["operations"],
                    "waits_seconds": resolved["descriptor"]["waits_seconds"],
                    "load_ramp": unavailable("not_implemented"),
                    **(
                        {
                            k: unavailable("not_implemented")
                            for k in (
                                "concurrency",
                                "arrival_timing",
                                "network_injection",
                                "elapsed_time_soak",
                            )
                        }
                        if v2
                        else {}
                    ),
                }
            )
        )
        phases = _object(report["phases"], set(STAGES))
        inapplicable: set[str] = (
            {"cleanup", "retention", "release"}
            if scenario["id"] == "smoke"
            else ({"cleanup", "retention"} if scenario["id"] == "pool-smoke" else set())
        )
        for name, raw in phases.items():
            phase = _object(
                raw, {"status", "started_at", "ended_at", "duration_seconds", "code"}
            )
            status = phase["status"]
            _require(
                status
                in (
                    "running",
                    "passed",
                    "failed",
                    "interrupted",
                    "not_reached",
                    "not_applicable",
                )
            )
            _require(phase["code"] is None or phase["code"] in CODES)
            _require((name in inapplicable) == (status == "not_applicable"))
            for key, checker in (
                ("started_at", _timestamp),
                ("ended_at", _timestamp),
                ("duration_seconds", _number),
            ):
                _measurement(phase[key], checker)
                if status in ("not_reached", "not_applicable"):
                    _require(
                        phase[key]
                        == unavailable(
                            "not_applicable"
                            if status == "not_applicable"
                            else "not_observed"
                        )
                    )
                elif key == "started_at" or status != "running":
                    _require(phase[key]["value"] is not None)
                else:
                    _require(phase[key] == unavailable())
            if status in ("passed", "running", "not_reached", "not_applicable"):
                _require(phase["code"] is None)
        if report["source"]["provenance"] != "clean":
            _require(report["correctness"] == "not_observed")
            _require(
                report["target"]["starting"] == unavailable()
                and report["target"]["final"] == unavailable()
            )
            _require(
                all(
                    p["status"] in ("not_reached", "not_applicable")
                    for s, p in phases.items()
                    if s != "provenance"
                )
            )
        if phases["provenance"]["status"] == "passed":
            _require(report["source"]["provenance"] == "clean")
        if phases["attribution"]["status"] == "passed":
            _require(report["target"]["attribution"] == "verified")
        _require(report["correctness"] in ("passed", "failed", "not_observed"))
        if v3:
            reports_v3.results(
                report["results"],
                config,
                successful=report["outcome"] == "passed",
                correct=report["correctness"] == "passed",
            )
        elif v2:
            reports_v2.results(
                report["results"], config, successful=report["correctness"] == "passed"
            )
        else:
            _results(report["results"], scenario["id"], scenario["version"])
        if report["correctness"] == "passed":
            _require(report["source"]["provenance"] == "clean")
            _require(report["target"]["starting"]["value"] is not None)
            _require(
                all(
                    phases[stage]["status"] == "passed"
                    for stage in (
                        "provenance",
                        "target",
                        "setup",
                        *(("simulation",) if not v3 else ()),
                        "reconciliation",
                    )
                )
            )
            if scenario["id"] in JOURNEY_SCENARIOS:
                names = journey_names(scenario["id"], scenario["version"])
                _require(
                    report["results"]["journeys"]
                    == {
                        "items": [{"name": name, "status": "passed"} for name in names],
                        "passed": len(names),
                        "failed": 0,
                        "reason": None,
                    }
                )
                _require(
                    report["results"]["checks"]
                    == {
                        "items": [],
                        "count": len(_journey_checks(scenario["id"])),
                        "reason": None,
                    }
                )
        performance = _object(
            report["performance"],
            {
                "duration_seconds",
                "throughput",
                "latency_percentiles",
                "resource_context",
            },
        )
        _measurement(performance["duration_seconds"], _number)
        _require(
            performance
            == {
                "duration_seconds": timing["duration_seconds"],
                "throughput": unavailable("not_implemented"),
                "latency_percentiles": unavailable("not_implemented"),
                "resource_context": unavailable(),
            }
        )
        _require(report["outcome"] in ("running", "passed", "failed", "interrupted"))
        if report["failure"] is not None:
            failure = _object(report["failure"], {"stage", "code"})
            _require(
                failure["stage"] in (*STAGES, "report") and failure["code"] in CODES
            )
        if report["outcome"] == "running":
            _require(
                timing["ended_at"] == unavailable()
                and timing["duration_seconds"] == unavailable()
            )
        else:
            _require(
                timing["ended_at"]["value"] is not None
                and timing["duration_seconds"]["value"] is not None
                and all(p["status"] != "running" for p in phases.values())
            )
        if report["outcome"] == "passed":
            _require(
                report["failure"] is None
                and report["correctness"] == "passed"
                and report["source"]["provenance"] == "clean"
                and report["target"]["attribution"] == "verified"
            )
            _require(
                all(
                    phases[s]["status"] == "passed"
                    for s in STAGES
                    if s not in inapplicable and s != "retention"
                )
            )
            _require(
                not any(
                    p["status"] in ("failed", "interrupted") for p in phases.values()
                )
            )
            _require(
                (v2 or not report["results"]["journeys"]["failed"])
                and not report["results"]["checks"]["items"]
            )
            if v2 or scenario["id"] in ("fixture-smoke", *JOURNEY_SCENARIOS):
                _require(report["results"]["cleanup"]["value"] is not None)
        elif report["outcome"] in ("failed", "interrupted"):
            _require(report["failure"] is not None)
        canonical(report)
        return copy.deepcopy(report)
    except (
        KeyError,
        TypeError,
        ValueError,
        OverflowError,
        RecursionError,
        ScenarioRejected,
    ):
        raise ReportFailed from None


def _pairs(pairs: list[tuple[str, object]]) -> dict[str, object]:
    result: dict[str, object] = {}
    for key, value in pairs:
        if key in result:
            raise ReportFailed
        result[key] = value
    return result


def load_report(path: Path) -> dict[str, object]:
    try:
        with path.open("rb") as stream:
            data = stream.read(1024 * 1024 + 1)
        _require(len(data) <= 1024 * 1024)
        return validate_report(
            json.loads(
                data.decode("utf-8"),
                object_pairs_hook=_pairs,
                parse_constant=lambda _: (_ for _ in ()).throw(ReportFailed()),
            )
        )
    except (OSError, ValueError, TypeError, RecursionError):
        raise ReportFailed from None


def utc_now() -> datetime:
    return datetime.now(UTC)


class RunReport:
    """Recorder with durable safety evidence and historical scenario adapters."""

    def __init__(
        self,
        output_dir: Path,
        scenario_id: str,
        *,
        scenario_version: int = 1,
        seed: int = 0,
        config: Mapping[str, object],
        run_id: str | None = None,
        wall_clock: Callable[[], datetime] = utc_now,
        monotonic: Callable[[], float] = time.monotonic,
        safety_policy: Mapping[str, object] | None = None,
        group_readable: bool = False,
    ) -> None:
        self._clock, self._monotonic = wall_clock, monotonic
        self._group_readable = group_readable
        self._run_id = run_id if run_id is not None else str(uuid.uuid4())
        self._path = output_dir / f"{self._run_id}.json"
        _require(_uuid(self._run_id) and type(seed) is int)
        self.write_failed = False
        self._finished = False
        self._starts: dict[str, float] = {}
        self._started = self._tick()
        try:
            resolved = cast(
                dict[str, Any], resolve_scenario(scenario_id, scenario_version, config)
            )
        except ScenarioRejected:
            raise ReportFailed from None
        # Keep candidate validation independent of later catalog failures. Only
        # guarded persistence rechecks disk, so reporting cannot bypass release.
        self._admitted_scenario = copy.deepcopy(resolved)
        configuration = resolved["configuration"]
        inapplicable: set[str] = (
            {"cleanup", "retention", "release"}
            if scenario_id == "smoke"
            else ({"cleanup", "retention"} if scenario_id == "pool-smoke" else set())
        )
        v2 = scenario_id.startswith("convention-")
        v5 = v2 and scenario_version in (2, 3)
        self._value: dict[str, Any] = {
            "schema_version": (6 if scenario_version == 3 else 5) if v5 else 4,
            "safety": SafetyRuntime(
                {} if safety_policy is None else safety_policy
            ).snapshot(),
            "run_id": self._run_id,
            "scenario": {**resolved, "seed": seed, "consumes_randomness": v2},
            "source": {
                "simulator_sha": unavailable(),
                "provenance": "unknown",
                "reason": "not_observed",
                "runtime": {
                    k: unavailable()
                    for k in ("python", "httpx", "dependency_lock_sha256")
                },
            },
            "target": {
                "name": configuration["target"],
                "origin": STAGING_ORIGIN
                if configuration["target"] == "staging"
                else configuration["base_url"],
                "starting": unavailable(),
                "final": unavailable(),
                "attribution": "not_observed",
                "reason": "not_observed",
            },
            "timing": {
                "started_at": self._wall(),
                "ended_at": unavailable(),
                "duration_seconds": unavailable(),
            },
            "population": _population(scenario_id, configuration),
            "profile": {
                "operations": resolved["descriptor"]["operations"],
                "waits_seconds": resolved["descriptor"]["waits_seconds"],
                "load_ramp": unavailable("not_implemented"),
            },
            "limits": _limits(scenario_id),
            "phases": {
                s: {
                    "status": "not_applicable" if s in inapplicable else "not_reached",
                    **{
                        k: unavailable(
                            "not_applicable" if s in inapplicable else "not_observed"
                        )
                        for k in ("started_at", "ended_at", "duration_seconds")
                    },
                    "code": None,
                }
                for s in STAGES
            },
            "correctness": "not_observed",
            "results": {
                "journeys": {
                    "items": [],
                    "passed": 0,
                    "failed": 0,
                    "reason": "not_observed"
                    if scenario_id in JOURNEY_SCENARIOS
                    else "not_applicable",
                },
                "checks": {
                    "items": [],
                    "count": 0,
                    "reason": "not_observed"
                    if scenario_id in JOURNEY_SCENARIOS
                    else "not_applicable",
                },
                "cleanup": unavailable(
                    "not_observed"
                    if scenario_id in ("fixture-smoke", *JOURNEY_SCENARIOS)
                    else "not_applicable"
                ),
            },
            "performance": {
                key: unavailable()
                for key in (
                    "duration_seconds",
                    "window_seconds",
                    "execution_mode",
                    "attempts",
                    "throughput",
                    "latency_percentiles",
                    "resource_context",
                )
            }
            if v5
            else {
                "duration_seconds": unavailable(),
                "throughput": unavailable("not_implemented"),
                "latency_percentiles": unavailable("not_implemented"),
                "resource_context": unavailable(),
            },
            "outcome": "running",
            "failure": None,
        }
        if v2:
            self._value["profile"].update(
                {
                    k: unavailable("not_implemented")
                    for k in (
                        "concurrency",
                        "arrival_timing",
                        "network_injection",
                        "elapsed_time_soak",
                    )
                }
            )
            self._value["results"] = {
                "behavior": {"items": {}, "failure": None, "reason": "not_observed"},
                "checks": {"items": [], "count": 0, "reason": "not_observed"},
                "cleanup": unavailable(),
            }
        if v5:
            self._value["profile"] = reports_v3.profile(
                resolved["descriptor"], configuration
            )
            self._value["limits"] = reports_v3.limits(
                _limits(scenario_id), configuration
            )
            self._value["results"]["traffic"] = unavailable()
        validate_report(self._value)
        reserved = False
        try:
            if any(
                p.is_symlink() or p.is_junction()
                for p in (output_dir, *output_dir.parents)
            ):
                raise ReportFailed
            output_dir.mkdir(parents=True, exist_ok=True)
            fd = create_private_file(self._path)
            reserved = True
            os.close(fd)
            self._snapshot(initial=True)
        except (OSError, ReportFailed):
            if reserved:
                self._path.unlink(missing_ok=True)
            raise ReportFailed from None

    @property
    def path(self) -> Path:
        return self._path

    @property
    def run_id(self) -> str:
        return self._run_id

    @property
    def scenario_version(self) -> int:
        return self._value["scenario"]["version"]

    @property
    def correctness(self) -> str:
        return self._value["correctness"]

    def record_traffic(
        self, snapshot: Mapping[str, object], performance: Mapping[str, Any]
    ) -> None:
        _require(self._value["schema_version"] in (5, 6))
        window = cast(float, snapshot["generation_seconds"]) + cast(
            float, snapshot["drain_seconds"]
        )
        results = copy.deepcopy(self._value["results"])
        results["traffic"] = observed(copy.deepcopy(dict(snapshot)))
        measured = {
            **self._value["performance"],
            "window_seconds": observed(window),
            "attempts": observed(performance["attempts"]),
            "throughput": unavailable()
            if performance["throughput"] is None
            else observed(performance["throughput"]),
            "latency_percentiles": observed(performance["latency_percentiles"]),
        }
        self._update_sections(results=results, performance=copy.deepcopy(measured))

    def record_execution_mode(self, mode: str) -> None:
        _require(self._value["schema_version"] in (5, 6))
        self._update(
            "performance",
            {**self._value["performance"], "execution_mode": observed(mode)},
        )

    def _wall(self) -> str:
        value = self._clock()
        _require(value.tzinfo is not None and value.utcoffset() == UTC.utcoffset(None))
        return value.isoformat().replace("+00:00", "Z")

    def _tick(self) -> float:
        value = self._monotonic()
        _require(_number(value))
        return value

    def _snapshot(self, *, initial: bool = False) -> None:
        temporary: Path | None = None
        self._last_write_failed = False
        try:
            data = canonical(validate_report(self._value))
            _require(len(data) <= 1024 * 1024)
            if self._path.is_symlink() or not self._path.is_file():
                raise ReportFailed
            # Private from creation: on Windows a replaced file keeps the
            # temporary file's access list, so it cannot be a plain mkstemp.
            temporary = self._path.with_name(f".snapshot-{uuid.uuid4().hex}.tmp")
            fd = create_private_file(temporary)
            with os.fdopen(fd, "wb") as stream:
                if self._group_readable:
                    # The host supervisor is another user in this group (#336).
                    os.fchmod(stream.fileno(), 0o640)
                stream.write(data)
                stream.flush()
                os.fsync(stream.fileno())
            os.replace(temporary, self._path)
        except (OSError, ReportFailed):
            self.write_failed = self._last_write_failed = True
            if initial:
                raise ReportFailed from None
        finally:
            if temporary is not None:
                try:
                    temporary.unlink(missing_ok=True)
                except OSError:
                    self.write_failed = self._last_write_failed = True
                    if initial:
                        raise ReportFailed from None

    def _update(self, section: str, value: object) -> None:
        self._update_sections(**{section: value})

    def _update_sections(self, **sections: object) -> None:
        _require(not self._finished)
        candidate = {**self._value, **copy.deepcopy(sections)}
        _validate_report(candidate, self._admitted_scenario)
        self._value = candidate
        self._snapshot()

    def cache_safety(self, snapshot: Mapping[str, object]) -> None:
        """Validate and copy bounded runtime evidence without writing to disk."""
        try:
            _require(not self._finished)
            prior_abort = self._value["safety"]["abort"]
            _require(snapshot.get("policy") == self._value["safety"]["policy"])
            _require(prior_abort is None or snapshot.get("abort") == prior_abort)
            candidate = {**self._value, "safety": copy.deepcopy(dict(snapshot))}
            _validate_report(candidate, self._admitted_scenario)
            _require(not self.write_failed or snapshot.get("abort") is not None)
            self._value = candidate
        except ReportFailed:
            self.write_failed = True
            raise

    def record_safety(self, snapshot: Mapping[str, object]) -> None:
        """Persist cached runtime evidence; failures stop further workload."""
        self.cache_safety(snapshot)
        self._snapshot()
        if self._last_write_failed:
            raise ReportFailed

    def record_source(self, source: Mapping[str, object]) -> None:
        self._update("source", dict(source))

    def record_target(
        self,
        name: str,
        origin: str,
        identity: Mapping[str, object],
        *,
        final: bool = False,
    ) -> None:
        target = copy.deepcopy(self._value["target"])
        _require(name == target["name"] and origin == target["origin"])
        _require(_identity(dict(identity), name))
        target["final" if final else "starting"] = observed(dict(identity))
        start, end = target["starting"]["value"], target["final"]["value"]
        if start is not None and end is not None:
            target["attribution"] = "verified" if start == end else "unverified"
            target["reason"] = None if start == end else "identity_changed"
        else:
            target["attribution"], target["reason"] = (
                "unverified",
                "identity_unverified",
            )
        self._update("target", target)

    def set_correctness(self, status: str) -> None:
        self._update("correctness", status)

    def record_results(
        self,
        *,
        journeys: Mapping[str, object] | None = None,
        checks: Mapping[str, object] | None = None,
        cleanup: Mapping[str, object] | None = None,
    ) -> None:
        results = copy.deepcopy(self._value["results"])
        for name, value in (
            ("journeys", journeys),
            ("checks", checks),
            ("cleanup", cleanup),
        ):
            if value is not None:
                results[name] = dict(value)
        self._update("results", results)

    def record_behavior(
        self, summaries: Mapping[str, object], failure: str | None
    ) -> None:
        results = copy.deepcopy(self._value["results"])
        results["behavior"] = {
            "items": dict(summaries),
            "failure": failure,
            "reason": None,
        }
        self._update("results", results)

    def record_population_checks(self, checks: Mapping[str, object]) -> None:
        results = copy.deepcopy(self._value["results"])
        results["checks"] = dict(checks)
        self._update("results", results)

    def begin(self, stage: str) -> None:
        _require(stage in STAGES and not self._finished)
        phases = copy.deepcopy(self._value["phases"])
        _require(phases[stage]["status"] == "not_reached")
        start = self._tick()
        phases[stage] = {
            "status": "running",
            "started_at": observed(self._wall()),
            "ended_at": unavailable(),
            "duration_seconds": unavailable(),
            "code": None,
        }
        self._update("phases", phases)
        self._starts[stage] = start

    def end(self, stage: str, status: str, code: str | None = None) -> None:
        _require(
            stage in self._starts
            and status in ("passed", "failed", "interrupted")
            and (code is None or code in CODES)
        )
        _require(status != "passed" or code is None)
        elapsed = self._tick() - self._starts[stage]
        _require(_number(elapsed))
        phases = copy.deepcopy(self._value["phases"])
        phases[stage].update(
            status=status,
            ended_at=observed(self._wall()),
            duration_seconds=observed(elapsed),
            code=code,
        )
        candidate = {**self._value, "phases": phases}
        if status in ("failed", "interrupted") and candidate["failure"] is None:
            candidate["failure"] = {
                "stage": stage,
                "code": code
                or (
                    "FAIL_INTERRUPTED"
                    if status == "interrupted"
                    else "FAIL_" + ("RETAIN" if stage == "retention" else stage.upper())
                ),
            }
        _validate_report(candidate, self._admitted_scenario)
        self._value = candidate
        del self._starts[stage]
        self._snapshot()

    def record_lease_failure(self) -> None:
        """Classify renewal cancellation before retention and finalization."""
        _require(not self._finished)
        phases = copy.deepcopy(self._value["phases"])
        for phase in phases.values():
            if phase["status"] == "interrupted":
                # The stage adapter already closed this phase; preserve its timing.
                phase.update(status="failed", code="FAIL_LEASE")
        candidate = {**self._value, "phases": phases}
        failure = candidate["failure"]
        if failure is not None and failure["code"] == "FAIL_INTERRUPTED":
            candidate["failure"] = {"stage": failure["stage"], "code": "FAIL_LEASE"}
        _validate_report(candidate, self._admitted_scenario)
        self._value = candidate
        self._snapshot()
        for stage in tuple(self._starts):
            self.end(stage, "failed", "FAIL_LEASE")

    def finish(self, exit_code: int) -> int:
        _require(type(exit_code) is int)
        if self._finished:
            return self._result
        for stage in tuple(self._starts):
            self.end(stage, "interrupted", "FAIL_INTERRUPTED")
        value = self._value
        elapsed = self._tick() - self._started
        _require(_number(elapsed))
        value["timing"]["ended_at"] = observed(self._wall())
        value["timing"]["duration_seconds"] = observed(elapsed)
        value["performance"]["duration_seconds"] = observed(elapsed)
        if self.write_failed:
            value["failure"] = {"stage": "report", "code": "FAIL_REPORT"}
        interrupted = exit_code == 130 or any(
            p["status"] == "interrupted" for p in value["phases"].values()
        )
        aborted = value["safety"]["abort"] is not None
        value["outcome"] = (
            "aborted"
            if aborted
            else "interrupted"
            if interrupted
            else ("failed" if exit_code or value["failure"] else "passed")
        )
        if value["outcome"] == "passed":
            try:
                _validate_report(value, self._admitted_scenario)
            except ReportFailed:
                value["outcome"] = "failed"
                value["failure"] = {"stage": "attribution", "code": "FAIL_ATTRIBUTION"}
        elif value["failure"] is None:
            value["failure"] = {
                "stage": "simulation",
                "code": "FAIL_INTERRUPTED" if interrupted else "FAIL_SIMULATION",
            }
        self._snapshot()
        self._result = (
            exit_code
            if exit_code
            else (0 if value["outcome"] == "passed" and not self.write_failed else 1)
        )
        self._finished = True
        return self._result
