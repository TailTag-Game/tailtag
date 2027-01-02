"""CI-gated Render Development deploy (#408, G3 option B)."""

from __future__ import annotations

import re
import shutil
import subprocess
import sys
from collections.abc import Sequence
from pathlib import Path
from types import SimpleNamespace
from typing import Any, cast

import pytest
import yaml
from pytest import MonkeyPatch

REPOSITORY_ROOT = Path(__file__).resolve().parents[3]
if str(REPOSITORY_ROOT) not in sys.path:
    sys.path.insert(0, str(REPOSITORY_ROOT))

from scripts import render_development_deploy as deploy

WORKFLOWS = REPOSITORY_ROOT / ".github" / "workflows"

SHA = "a" * 40
NEWER_SHA = "b" * 40
HOOK = "https://api.render.com/deploy/srv-d0development00000000?key=SyntheticHookKey"
TOKEN = "synthetic-github-token"


def workflow(
    name: str,
    status: str = "completed",
    conclusion: str | None = "success",
    event: str = "push",
) -> dict[str, object]:
    return {"name": name, "status": status, "conclusion": conclusion, "event": event}


CI_PASSED: list[object] = [
    workflow("TailTag API"),
    workflow("Mobile App Build Test"),
    workflow("Windows parity"),
]
APP_WORKFLOWS = frozenset({"TailTag API", "Mobile App Build Test", "Windows parity"})
BACKEND_CHANGE = ["services/api/config/replacement_migrate.py"]


class FakeGitHub(deploy.GitHub):
    """In-memory GitHub reads for one commit; the network boundary is replaced."""

    def __init__(self, runs: Sequence[list[object] | None], latest: str = SHA) -> None:
        super().__init__("https://api.github.com", "TailTag-Game/tailtag", TOKEN)
        self._runs = runs
        self._latest = latest
        self.calls = 0

    def changed_files(self, sha: str) -> list[str]:
        assert sha == SHA
        return BACKEND_CHANGE

    def workflow_runs(self, sha: str) -> list[object]:
        """Return each poll's runs in order; None stands for a failed poll."""
        assert sha == SHA
        runs = self._runs[min(self.calls, len(self._runs) - 1)]
        self.calls += 1
        if runs is None:
            raise deploy.DeployFailure
        return runs

    def latest_backend_sha(self) -> str:
        return self._latest


@pytest.fixture
def requests(monkeypatch: MonkeyPatch) -> list[tuple[str, str]]:
    calls: list[tuple[str, str]] = []

    def record(url: str, *, token: str | None = None, method: str = "GET") -> object:
        assert token is None
        calls.append((method, url))
        return {"deploy": {"id": "dep-synthetic"}}

    def no_wait(_: float) -> None:
        return None

    monkeypatch.setattr(deploy, "_request", record)
    monkeypatch.setattr(
        deploy, "time", SimpleNamespace(monotonic=lambda: 0.0, sleep=no_wait)
    )
    return calls


@pytest.mark.parametrize(
    ("runs", "state"),
    (
        ([workflow("Windows parity")], "pending"),
        ([CI_PASSED[0], CI_PASSED[2]], "pending"),
        ([*CI_PASSED[:2], workflow("Windows parity", "in_progress", None)], "pending"),
        (CI_PASSED, "passed"),
        ([*CI_PASSED[:2], workflow("Windows parity", conclusion="skipped")], "passed"),
        ([*CI_PASSED[:2], workflow("Windows parity", conclusion="failure")], "failed"),
        (
            [*CI_PASSED[:2], workflow("Windows parity", conclusion="cancelled")],
            "failed",
        ),
        (
            [
                *CI_PASSED,
                workflow("Render Development deploy", "in_progress", None),
            ],
            "passed",
        ),
        ([*CI_PASSED, workflow("iOS App Build Test", "queued", None)], "passed"),
        ([*CI_PASSED, workflow("iOS App Build Test", conclusion="failure")], "passed"),
        ([*CI_PASSED, "not-a-run"], "failed"),
        (
            [
                *CI_PASSED,
                workflow("Dependabot Updates", conclusion="failure", event="dynamic"),
                workflow("Dependency Graph", "in_progress", None, event="dynamic"),
            ],
            "passed",
        ),
        (
            [
                *CI_PASSED[:2],
                workflow("Windows parity", conclusion="failure", event="dynamic"),
            ],
            "pending",
        ),
    ),
    ids=(
        "api-not-started",
        "mobile-not-started",
        "one-running",
        "all-passed",
        "skipped-passes",
        "failure-blocks",
        "cancel-blocks",
        "excluded-workflow-ignored",
        "ios-without-a-runner-ignored",
        "ios-failure-ignored",
        "malformed-run",
        "non-push-runs-ignored",
        "only-a-push-run-counts",
    ),
)
def test_ci_state_requires_every_other_workflow_to_pass(
    runs: list[object], state: str
) -> None:
    """D1/D2: only push-started CI workflows gate the deploy; each must pass."""
    assert deploy.ci_state(runs, APP_WORKFLOWS) == state


@pytest.mark.parametrize(
    ("changed", "expected"),
    (
        (BACKEND_CHANGE, APP_WORKFLOWS),
        (["services/api/uv.lock"], APP_WORKFLOWS | {"TailTag Simulator"}),
        (
            ["services/api/simulation_fixtures/images/a/b.png"],
            APP_WORKFLOWS | {"TailTag Simulator"},
        ),
        ([".semgrep/rules/no-secrets.yml"], APP_WORKFLOWS | {"TailTag Simulator"}),
        (["services/api/simulation_fixtures/__init__.py"], APP_WORKFLOWS),
        (["services/api/README.md"], APP_WORKFLOWS),
        (["docs/operations/simulation-host.md"], APP_WORKFLOWS | {"TailTag Simulator"}),
        (["docs/development/getting-started.md"], frozenset[str]()),
        (["README.md", "CONTRIBUTING.md"], frozenset[str]()),
        (["docs/design/tokens.json"], frozenset({"Mobile App Build Test"})),
        (["docs/design/components.md"], frozenset({"Mobile App Build Test"})),
        (["docs/design/README.md"], frozenset[str]()),
        (["apps/site/index.html", "apps/site/t/index.html"], frozenset[str]()),
    ),
    ids=(
        "backend",
        "exact-path",
        "nested-glob",
        "dot-directory",
        "near-miss",
        "api-markdown",
        "simulator-doc",
        "docs-only",
        "root-docs-only",
        "design-tokens",
        "design-components",
        "design-readme",
        "static-site-only",
    ),
)
def test_expected_workflows_follow_each_path_filter(
    changed: list[str], expected: frozenset[str]
) -> None:
    """D2: a path-filtered workflow is expected only when the commit triggers it."""
    assert deploy.expected_workflows(changed) == expected


def test_expected_workflow_that_never_appears_keeps_ci_pending() -> None:
    """D2: a triggered path-filtered workflow must exist before CI can pass."""
    expected = deploy.expected_workflows(["Taskfile.yml"])
    assert deploy.ci_state(CI_PASSED, expected) == "pending"
    assert (
        deploy.ci_state([*CI_PASSED, workflow("TailTag Simulator")], expected)
        == "passed"
    )


def test_a_few_failed_polls_count_as_waiting(
    requests: list[tuple[str, str]],
) -> None:
    """D1: transient GitHub errors do not end the deploy; a streak does."""
    environment = {
        "TAILTAG_DEPLOY_SHA": SHA,
        "RENDER_DEVELOPMENT_DEPLOY_HOOK_URL": HOOK,
    }
    flaky = FakeGitHub([None, None, None, CI_PASSED])
    assert deploy.run(environment, flaky) is True

    broken = FakeGitHub([None, None, None, None])
    with pytest.raises(deploy.DeployFailure):
        deploy.run(environment, broken)
    assert requests == [("POST", f"{HOOK}&ref={SHA}")]


def test_passed_ci_deploys_exactly_the_commit_through_the_hook(
    requests: list[tuple[str, str]], capsys: pytest.CaptureFixture[str]
) -> None:
    """D3: the hook deploys the gated SHA and its URL never reaches output."""
    github = FakeGitHub([[workflow("TailTag API", "in_progress", None)], CI_PASSED])
    environment = {
        "TAILTAG_DEPLOY_SHA": SHA,
        "RENDER_DEVELOPMENT_DEPLOY_HOOK_URL": HOOK,
    }

    assert deploy.run(environment, github) is True

    assert requests == [("POST", f"{HOOK}&ref={SHA}")]
    captured = capsys.readouterr()
    assert "SyntheticHookKey" not in captured.out + captured.err


def test_superseded_commit_is_not_deployed(requests: list[tuple[str, str]]) -> None:
    """D5: a newer backend commit deploys itself, so the older run stays green."""
    environment = {
        "TAILTAG_DEPLOY_SHA": SHA,
        "RENDER_DEVELOPMENT_DEPLOY_HOOK_URL": HOOK,
    }

    assert deploy.run(environment, FakeGitHub([CI_PASSED], NEWER_SHA)) is False
    assert requests == []


@pytest.mark.parametrize(
    ("runs", "blocking"),
    (
        (
            [
                CI_PASSED[0],
                workflow("Mobile App Build Test", conclusion="failure"),
                workflow("Windows parity", conclusion="cancelled"),
            ],
            ("Mobile App Build Test", "Windows parity"),
        ),
        (
            [
                *CI_PASSED[:2],
                workflow("Windows parity", conclusion="failure"),
                workflow("TailTag API", conclusion="failure", event="dynamic"),
            ],
            ("Windows parity",),
        ),
        ([*CI_PASSED, workflow("::error::x", conclusion="failure")], ()),
        ([*CI_PASSED, "not-a-run"], ()),
    ),
    ids=("failed-and-cancelled", "push-runs-only", "unknown-name", "malformed-run"),
)
def test_failed_ci_blocks_the_deploy_and_names_the_known_workflows(
    requests: list[tuple[str, str]], runs: list[object], blocking: tuple[str, ...]
) -> None:
    """D5: failed CI never calls the hook. Only names from the gate table are kept."""
    environment = {
        "TAILTAG_DEPLOY_SHA": SHA,
        "RENDER_DEVELOPMENT_DEPLOY_HOOK_URL": HOOK,
    }

    with pytest.raises(deploy.CiBlocked) as caught:
        deploy.run(environment, FakeGitHub([runs]))

    assert caught.value.workflows == blocking
    assert requests == []


def test_ci_that_never_finishes_fails_the_run_without_deploying(
    requests: list[tuple[str, str]], monkeypatch: MonkeyPatch
) -> None:
    """D1: a CI wait that times out turns red, because CI may still pass later."""
    now = [0.0]

    def sleep(seconds: float) -> None:
        assert 0 < seconds <= deploy._CI_RETRY_SECONDS  # pyright: ignore[reportPrivateUsage]
        now[0] += seconds

    monkeypatch.setattr(
        deploy, "time", SimpleNamespace(monotonic=lambda: now[0], sleep=sleep)
    )
    environment = {
        "TAILTAG_DEPLOY_SHA": SHA,
        "RENDER_DEVELOPMENT_DEPLOY_HOOK_URL": HOOK,
    }

    with pytest.raises(deploy.DeployFailure):
        deploy.run(
            environment, FakeGitHub([[workflow("TailTag API", "in_progress", None)]])
        )

    assert now[0] >= deploy._CI_DEADLINE_SECONDS  # pyright: ignore[reportPrivateUsage]
    assert requests == []


def test_manual_run_of_an_older_commit_fails_before_waiting(
    requests: list[tuple[str, str]],
) -> None:
    """D5: a dispatch cancels the running deploy, so an older SHA must turn red."""
    github = FakeGitHub([CI_PASSED], latest=NEWER_SHA)
    environment = {
        "GITHUB_EVENT_NAME": "workflow_dispatch",
        "TAILTAG_DEPLOY_SHA": SHA,
        "RENDER_DEVELOPMENT_DEPLOY_HOOK_URL": HOOK,
    }

    with pytest.raises(deploy.DeployFailure):
        deploy.run(environment, github)

    assert github.calls == 0
    assert requests == []


@pytest.mark.parametrize(
    "hook",
    (
        "",
        "http://api.render.com/deploy/srv-d0development00000000?key=SyntheticHookKey",
        "https://api.render.com.example/deploy/srv-d0development00000000?key=SyntheticHookKey",
        "https://api.render.com/deploy/srv-d0development00000000?key=SyntheticHookKey&ref=main",
    ),
    ids=("missing", "http", "other-host", "extra-query"),
)
def test_unexpected_hook_url_fails_closed_without_echoing_it(
    requests: list[tuple[str, str]], hook: str
) -> None:
    """D3: only a Render service deploy hook is ever called."""
    with pytest.raises(deploy.DeployFailure) as caught:
        deploy.trigger_deploy(hook, SHA)
    assert requests == []
    assert "SyntheticHookKey" not in str(caught.value)


def test_main_writes_only_the_decision_and_hides_failure_details(
    monkeypatch: MonkeyPatch, tmp_path: Path, capsys: pytest.CaptureFixture[str]
) -> None:
    """D3/D5: the step output is a fixed decision; failures name no secret."""
    output = tmp_path / "github-output"
    monkeypatch.setenv("GITHUB_API_URL", "https://api.github.com")
    monkeypatch.setenv("GITHUB_REPOSITORY", "TailTag-Game/tailtag")
    monkeypatch.setenv("GITHUB_TOKEN", TOKEN)
    monkeypatch.setenv("GITHUB_OUTPUT", str(output))
    monkeypatch.setenv("TAILTAG_DEPLOY_SHA", SHA)
    monkeypatch.setenv("RENDER_DEVELOPMENT_DEPLOY_HOOK_URL", HOOK)

    def unreachable(*_: object, **__: object) -> object:
        raise deploy.DeployFailure

    def no_wait(_: float) -> None:
        return None

    monkeypatch.setattr(
        deploy, "time", SimpleNamespace(monotonic=lambda: 0.0, sleep=no_wait)
    )
    monkeypatch.setattr(deploy, "_request", unreachable)
    assert deploy.main() == 1
    captured = capsys.readouterr()
    assert captured.err == "FAIL Render Development deploy unavailable\n"
    assert TOKEN not in captured.out + captured.err
    assert not output.exists()

    def passed_runs(_self: deploy.GitHub, _sha: str) -> list[object]:
        return CI_PASSED

    def latest(_self: deploy.GitHub) -> str:
        return SHA

    def changed(_self: deploy.GitHub, _sha: str) -> list[str]:
        return BACKEND_CHANGE

    def accepted(*_: object, **__: object) -> object:
        return {}

    monkeypatch.setattr(deploy.GitHub, "workflow_runs", passed_runs)
    monkeypatch.setattr(deploy.GitHub, "latest_backend_sha", latest)
    monkeypatch.setattr(deploy.GitHub, "changed_files", changed)
    monkeypatch.setattr(deploy, "_request", accepted)
    assert deploy.main() == 0
    assert output.read_text() == "deployed=true\n"


@pytest.mark.parametrize(
    ("mobile", "named"),
    (
        (workflow("Mobile App Build Test", conclusion="failure"), True),
        ("not-a-run", False),
    ),
    ids=("known-workflow", "unnamed-failure"),
)
def test_main_turns_a_blocked_deploy_red_with_the_next_step(
    monkeypatch: MonkeyPatch,
    tmp_path: Path,
    capsys: pytest.CaptureFixture[str],
    requests: list[tuple[str, str]],
    mobile: object,
    named: bool,
) -> None:
    """D5: a skipped deploy fails its run and says what blocked it and what to do."""
    output = tmp_path / "github-output"
    monkeypatch.setenv("GITHUB_API_URL", "https://api.github.com")
    monkeypatch.setenv("GITHUB_REPOSITORY", "TailTag-Game/tailtag")
    monkeypatch.setenv("GITHUB_TOKEN", TOKEN)
    monkeypatch.setenv("GITHUB_OUTPUT", str(output))
    monkeypatch.setenv("TAILTAG_DEPLOY_SHA", SHA)
    monkeypatch.setenv("RENDER_DEVELOPMENT_DEPLOY_HOOK_URL", HOOK)

    def blocked_runs(_self: deploy.GitHub, _sha: str) -> list[object]:
        return [CI_PASSED[0], mobile, CI_PASSED[2], CI_PASSED[1]]

    def changed(_self: deploy.GitHub, _sha: str) -> list[str]:
        return BACKEND_CHANGE

    monkeypatch.setattr(deploy.GitHub, "workflow_runs", blocked_runs)
    monkeypatch.setattr(deploy.GitHub, "changed_files", changed)

    assert deploy.main() == 1

    captured = capsys.readouterr()
    assert captured.out.startswith("::error title=Render Development not deployed::")
    assert captured.out.count("\n") == 1  # An annotation is one line.
    assert ("Mobile App Build Test" in captured.out) is named
    assert SHA in captured.out
    assert "docs/development/backend-delivery-operations.md" in captured.out
    assert TOKEN not in captured.out + captured.err
    assert "SyntheticHookKey" not in captured.out + captured.err
    assert requests == []
    assert not output.exists()


@pytest.mark.parametrize(
    ("hook", "code", "calls"),
    (
        (HOOK, 0, [("POST", f"{HOOK}&ref={SHA}")]),
        ("", 0, []),
        ("https://x.test", 1, []),
    ),
    ids=("worker", "no-worker-yet", "unexpected-hook"),
)
def test_the_worker_deploys_the_same_commit_if_it_exists(
    monkeypatch: MonkeyPatch,
    capsys: pytest.CaptureFixture[str],
    requests: list[tuple[str, str]],
    hook: str,
    code: int,
    calls: list[tuple[str, str]],
) -> None:
    """#689 AC21b (W12): a missing worker does not fail the API deploy."""
    monkeypatch.setenv("TAILTAG_DEPLOY_SHA", SHA)
    monkeypatch.setenv("RENDER_DEVELOPMENT_WORKER_DEPLOY_HOOK_URL", hook)

    assert deploy.worker_main() == code

    captured = capsys.readouterr()
    assert requests == calls
    assert "SyntheticHookKey" not in captured.out + captured.err


def _workflow(name: str) -> dict[Any, Any]:
    return cast(dict[Any, Any], yaml.safe_load((WORKFLOWS / name).read_text()))


def test_deploy_workflow_keeps_the_secret_and_inputs_inside_the_gate() -> None:
    """D1/D3/D5: main only, least privilege, and no input inside a run script."""
    text = (WORKFLOWS / "render-development-deploy.yml").read_text()
    workflow = _workflow("render-development-deploy.yml")
    triggers = workflow[True]  # YAML 1.1 reads the "on" key as True.
    job = workflow["jobs"]["deploy"]

    assert triggers["push"] == {"branches": ["main"], "paths": ["services/api/**"]}
    assert workflow["permissions"] == {"contents": "read", "actions": "read"}
    assert job["if"] == "github.ref == 'refs/heads/main'"
    assert job["environment"] == "render-development"
    secret_steps = [step for step in job["steps"] if "secrets." in str(step)]
    assert [step["name"] for step in secret_steps] == [
        "Wait for CI and request the deploy",
        "Request the notification worker deploy",
    ]
    # #689 AC21b: the worker follows the API, whose check proves the migrations.
    names = [step.get("name") for step in job["steps"]]
    worker = job["steps"][names.index("Request the notification worker deploy")]
    assert names.index("Check pinned public Render Development identity") < (
        names.index("Request the notification worker deploy")
    )
    assert worker["if"] == (
        "steps.deploy.outputs.deployed == 'true' && steps.identity.outcome == 'success'"
    )
    assert all("inputs." not in step.get("run", "") for step in job["steps"])
    assert {match.split("@", 1)[0] for match in re.findall(r"uses: (\S+)", text)} == {
        "actions/checkout",
        "actions/setup-python",
        "astral-sh/setup-uv",
        "./.github/actions/install-go-task",
    }


def test_every_quantifier_path_filters_can_match_and_are_read() -> None:
    """With `predicate-quantifier: every`, a file must match all patterns of a
    filter. A filter with two positive patterns never matches, so each filter
    has one positive pattern, and a job output reads it."""
    checked = 0
    for path in WORKFLOWS.glob("*.yml"):
        for job in _workflow(path.name)["jobs"].values():
            outputs = " ".join(str(value) for value in job.get("outputs", {}).values())
            for step in job.get("steps", []):
                options = step.get("with", {})
                if "dorny/paths-filter" not in step.get("uses", ""):
                    continue
                if options.get("predicate-quantifier") != "every":
                    continue
                filters = cast(dict[str, list[str]], yaml.safe_load(options["filters"]))
                for name, patterns in filters.items():
                    positive = [p for p in patterns if not p.startswith("!")]
                    assert len(positive) == 1, f"{path.name} {name}: {positive}"
                    read = f"steps.{step['id']}.outputs.{name} == 'true'"
                    assert read in outputs, f"{path.name}: no output reads {name}"
                    checked += 1
    assert checked >= 3


def _mobile_filters() -> dict[str, list[str]]:
    steps = _workflow("mobile-build-test.yml")["jobs"]["changes"]["steps"]
    step = next(step for step in steps if step.get("id") == "filter")
    return cast(dict[str, list[str]], yaml.safe_load(step["with"]["filters"]))


def _runs_mobile_jobs(changed: str) -> bool:
    """Apply the mobile filters to one changed file, as `every` does: a filter
    matches a file only when all of its patterns match."""
    path = deploy.PurePosixPath(changed)
    return any(
        all(
            not path.full_match(pattern[1:])
            if pattern.startswith("!")
            else path.full_match(pattern)
            for pattern in patterns
        )
        for patterns in _mobile_filters().values()
    )


@pytest.mark.parametrize(
    ("changed", "runs"),
    (
        ("services/api/operator_console/pages.py", False),
        ("services/api/uv.lock", False),
        ("docs/development/backend-delivery-operations.md", False),
        ("services/api/openapi/schema.yaml", True),
        ("apps/mobile/lib/main.dart", True),
        ("docs/design/tokens.json", True),
        ("a-new-directory/file.txt", True),
    ),
)
def test_only_mobile_relevant_changes_start_the_mobile_jobs(
    changed: str, runs: bool
) -> None:
    """A backend-only commit builds no mobile app. Unknown paths fail safe."""
    assert _runs_mobile_jobs(changed) is runs


def test_mobile_change_detection_covers_a_push_to_main() -> None:
    """A push to main uses the pull request path rules. Only a manual run skips
    detection and always starts both platform jobs. A push never starts iOS here."""
    jobs = _workflow("mobile-build-test.yml")["jobs"]
    steps = jobs["changes"]["steps"]
    checkout, detect, force = steps

    # On a push, the filter compares Git commits, so it needs a checkout first.
    assert checkout["uses"].startswith("actions/checkout@")
    assert checkout["if"] == "github.event_name == 'push'"
    assert detect["uses"].startswith("dorny/paths-filter@")
    assert detect["if"] == "github.event_name != 'workflow_dispatch'"
    # The default base compares a push with the commit that was there before it.
    assert not {"base", "ref"} & set(detect["with"])
    assert force["if"] == "github.event_name == 'workflow_dispatch'"
    changed = "needs.changes.outputs.mobile == 'true'"
    assert jobs["android"]["if"] == changed
    assert jobs["ios"]["if"] == f"{changed} && github.event_name != 'push'"
    assert jobs["ios"]["uses"] == "./.github/workflows/ios-build-test.yml"


def test_the_deploy_gate_needs_no_macos_runner() -> None:
    """GitHub does not always have a free macOS runner. Only the iOS build needs
    one, and it is the only CI workflow outside the gate."""
    assert deploy._EXCLUDED_WORKFLOWS == {  # pyright: ignore[reportPrivateUsage]
        "Render Development deploy",
        "iOS App Build Test",
    }
    macos: list[tuple[str, str]] = []
    for path in WORKFLOWS.glob("*.yml"):
        for name, job in _workflow(path.name)["jobs"].items():
            if "macos" in str(job.get("runs-on", "")):
                macos.append((path.name, name))
            # A gated workflow can reach macOS only through a call, never on a push.
            if "uses" in job:
                assert "github.event_name != 'push'" in job["if"]
    assert macos == [("ios-build-test.yml", "ios")]


def test_ios_build_runs_on_its_own_for_the_same_pushes() -> None:
    """The iOS workflow starts for each push to main that the mobile path rules
    match. Its native path list must stay equal to those rules."""
    workflow = _workflow("ios-build-test.yml")
    triggers = workflow[True]  # YAML 1.1 reads the "on" key as True.

    assert workflow["name"] == "iOS App Build Test"
    assert set(triggers) == {"workflow_call", "push"}
    assert triggers["push"]["branches"] == ["main"]
    # The mobile workflow's own trigger already drops every Markdown file.
    assert triggers["push"]["paths"] == [
        "!**/*.md" if pattern == "!*.md" else pattern
        for patterns in _mobile_filters().values()
        for pattern in patterns
    ]
    assert workflow["permissions"] == {"contents": "read"}
    # The gate never sees this workflow, so no other job can live in it.
    assert set(workflow["jobs"]) == {"ios"}


def test_mobile_validation_reads_every_real_job_result() -> None:
    """GitHub counts a skipped required check as passed, so the job always runs.
    It reads each job's own result, and no job can hide a failure."""
    job = _workflow("mobile-build-test.yml")["jobs"]["mobile-validation"]
    (step,) = job["steps"]

    assert job["if"] == "always()"
    assert set(job["needs"]) == {"changes", "android", "ios"}
    assert step["env"] == {
        "EVENT_NAME": "${{ github.event_name }}",
        "CHANGES_RESULT": "${{ needs.changes.result }}",
        "MOBILE_CHANGED": "${{ needs.changes.outputs.mobile }}",
        "ANDROID_RESULT": "${{ needs.android.result }}",
        "IOS_RESULT": "${{ needs.ios.result }}",
    }
    for name in ("mobile-build-test.yml", "ios-build-test.yml"):
        assert "continue-on-error" not in (WORKFLOWS / name).read_text()


@pytest.mark.skipif(sys.platform == "win32", reason="the check runs in Linux Bash")
@pytest.mark.parametrize(
    ("event", "changes", "mobile", "android", "ios", "passes"),
    (
        ("pull_request", "success", "true", "success", "success", True),
        ("pull_request", "success", "true", "success", "cancelled", False),
        ("pull_request", "success", "true", "success", "skipped", False),
        ("pull_request", "success", "true", "failure", "success", False),
        ("pull_request", "success", "", "skipped", "skipped", True),
        ("pull_request", "failure", "", "skipped", "skipped", False),
        ("workflow_dispatch", "success", "true", "success", "skipped", False),
        ("push", "success", "true", "success", "skipped", True),
        ("push", "success", "true", "failure", "skipped", False),
        ("push", "success", "true", "cancelled", "skipped", False),
        ("push", "success", "", "skipped", "skipped", True),
        ("push", "failure", "", "skipped", "skipped", False),
    ),
)
def test_mobile_validation_requires_ios_except_on_a_push(
    event: str, changes: str, mobile: str, android: str, ios: str, passes: bool
) -> None:
    """The required pull request check still fails closed on every iOS result."""
    job = _workflow("mobile-build-test.yml")["jobs"]["mobile-validation"]
    (step,) = job["steps"]
    results = {
        "EVENT_NAME": event,
        "CHANGES_RESULT": changes,
        "MOBILE_CHANGED": mobile,
        "ANDROID_RESULT": android,
        "IOS_RESULT": ios,
    }
    assert set(step["env"]) == set(results)

    bash = shutil.which("bash")
    assert bash is not None
    completed = subprocess.run(
        [bash, "-e", "-c", step["run"]], env=results, capture_output=True, check=False
    )

    assert (completed.returncode == 0) is passes


def test_gate_tables_match_the_real_workflows() -> None:
    """D2: a new, renamed, or refiltered workflow cannot escape the gate."""
    excluded = deploy._EXCLUDED_WORKFLOWS  # pyright: ignore[reportPrivateUsage]
    push_workflows: dict[str, tuple[str, ...] | None] = {}
    names: set[str] = set()
    for path in WORKFLOWS.glob("*.yml"):
        workflow = _workflow(path.name)
        names.add(workflow["name"])
        push = workflow[True].get("push")  # YAML 1.1 reads "on" as True.
        if workflow["name"] in excluded or push is None:
            continue
        assert push["branches"] == ["main"]
        assert "paths-ignore" not in push
        paths = push.get("paths")
        push_workflows[workflow["name"]] = None if paths is None else tuple(paths)

    assert excluded <= names
    assert _workflow("render-development-deploy.yml")["name"] in excluded
    assert push_workflows == dict(
        deploy._PUSH_WORKFLOWS  # pyright: ignore[reportPrivateUsage]
    )


def test_required_pr_workflows_admit_static_site_changes() -> None:
    """Required PR checks must still trigger on apps/site/** so merges do not hang."""
    site_file = deploy.PurePosixPath("apps/site/index.html")
    for filename in ("api.yml", "mobile-build-test.yml"):
        pr_paths = tuple(_workflow(filename)[True]["pull_request"]["paths"])
        assert deploy._starts_workflow(site_file, pr_paths)  # pyright: ignore[reportPrivateUsage]

    assert "!apps/site/**" in _mobile_filters()["mobile"]
