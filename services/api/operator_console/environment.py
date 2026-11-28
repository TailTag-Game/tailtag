"""The environment badge that every console page shows (#549 G11)."""

from __future__ import annotations

from typing import Final, TypedDict

from config import build_identity

_COMMIT_LENGTH: Final = 12
_UNKNOWN: Final = "unknown"
# Build identity environment name -> (badge label, badge tone).
_KNOWN_ENVIRONMENTS: Final = {
    "development": ("Development", "development"),
    "staging": ("Staging", "staging"),
}


class ConsoleEnvironment(TypedDict):
    """The badge fields. They never hold a secret or a deployment ID."""

    label: str
    tone: str
    commit: str


def console_environment() -> ConsoleEnvironment:
    """Return the badge for the running build. A failed read never raises."""
    try:
        identity = build_identity.get_identity()
    except Exception:  # noqa: BLE001 - the console must load without an identity.
        return {"label": _UNKNOWN, "tone": "unknown", "commit": _UNKNOWN}
    environment = identity.get("environment")
    source_sha = identity.get("source_sha")
    if environment is None:
        label, tone = "Local", "unknown"
    else:
        label, tone = _KNOWN_ENVIRONMENTS.get(environment, (_UNKNOWN, "unknown"))
    commit = source_sha[:_COMMIT_LENGTH] if source_sha else _UNKNOWN
    return {"label": label, "tone": tone, "commit": commit}
