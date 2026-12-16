"""Test-only fakes for account deletion (#555)."""

from __future__ import annotations

from dataclasses import dataclass, field


@dataclass
class FakeDeleter:
    """The Clerk boundary: records each call and can fail."""

    error: BaseException | None = None
    calls: list[str] = field(default_factory=list[str])

    def delete(self, clerk_user_id: str) -> None:
        self.calls.append(clerk_user_id)
        if self.error is not None:
            raise self.error
