"""Credential and container-user rules for runs with no person present (#336, ADR 0015)."""

import os
import re
import select
import stat
import time
from pathlib import Path
from typing import Final

from .clerk import SECRET_PREFIX

SSH_KEY_VARIABLE: Final = "TAILTAG_SIM_SSH_KEY_FILE"  # Read by the Render relay.
MAX_SECRET_BYTES: Final = 512
MAX_KEY_BYTES: Final = 16_384
_PIPE_SECONDS: Final = 10.0
_SECRET: Final = re.compile(rb"[!-~]+\n?")
_KEY_PATH: Final = re.compile(
    r"(/[A-Za-z0-9._@-]+)+"
)  # As the Render relay accepts it.
_CHECKIN_URL: Final = re.compile(
    r"https://[a-z0-9.-]+\.sentry\.io/api/[0-9]+/cron/[a-z0-9_-]+/[0-9a-f]{32}/"
)


def _secret(raw: bytes) -> bytes:
    """One printable line; a longer, empty or second line is not a secret."""
    if len(raw) > MAX_SECRET_BYTES or _SECRET.fullmatch(raw) is None:
        raise ValueError("unattended_secret_rejected")
    return raw.rstrip(b"\n")


def read_secret_pipe(descriptor: int = 0) -> str:
    """Read the secret once from a dedicated pipe that its writer has closed."""
    if not stat.S_ISFIFO(os.fstat(descriptor).st_mode):
        raise ValueError("unattended_secret_rejected")
    deadline = time.monotonic() + _PIPE_SECONDS
    raw = b""
    while len(raw) <= MAX_SECRET_BYTES and b"\n" not in raw[:-1]:
        remaining = max(0.0, deadline - time.monotonic())
        if not select.select([descriptor], [], [], remaining)[0]:
            raise ValueError("unattended_secret_rejected")
        chunk = os.read(descriptor, MAX_SECRET_BYTES + 1 - len(raw))
        if not chunk:
            break
        raw += chunk
    return _secret(raw).decode("ascii")


def secret_pipe(secret: bytes) -> int:
    """Return the read end of a closed pipe that holds exactly the secret."""
    reader, writer = os.pipe()
    try:
        # MAX_SECRET_BYTES is far below the pipe buffer, so this cannot block.
        os.write(writer, secret)
    except BaseException:
        os.close(reader)
        raise
    finally:
        os.close(writer)
    return reader


def _open_credential(path: Path, limit: int) -> int:
    """Open a credential file that only this user, or root on its behalf, controls.

    systemd can leave a credential owned by root and grant this user read access
    with an ACL, which shows as group permission bits.
    """
    descriptor = os.open(path, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK)
    info = os.fstat(descriptor)
    if (
        not stat.S_ISREG(info.st_mode)
        or info.st_uid not in (0, os.getuid())
        or info.st_mode & (0o007 if info.st_uid == 0 else 0o077)
        or not 0 < info.st_size <= limit
    ):
        os.close(descriptor)
        raise ValueError("unattended_credential_rejected")
    return descriptor


def read_secret_file(path: Path) -> bytes:
    descriptor = _open_credential(path, MAX_SECRET_BYTES)
    try:
        secret = _secret(os.read(descriptor, MAX_SECRET_BYTES + 1))
    finally:
        os.close(descriptor)
    if not secret.startswith(SECRET_PREFIX.encode()):
        raise ValueError("unattended_secret_rejected")
    return secret


def read_checkin_url(path: Path) -> str:
    """The Sentry Cron address of the nightly monitor; it holds a project key."""
    descriptor = _open_credential(path, MAX_SECRET_BYTES)
    try:
        url = _secret(os.read(descriptor, MAX_SECRET_BYTES + 1)).decode("ascii")
    finally:
        os.close(descriptor)
    if _CHECKIN_URL.fullmatch(url) is None:
        raise ValueError("unattended_secret_rejected")
    return url


def check_key_file(path: Path) -> None:
    """Refuse an unusable SSH key early; only ssh reads its content."""
    if _KEY_PATH.fullmatch(str(path)) is None:
        raise ValueError("unattended_credential_rejected")
    os.close(_open_credential(path, MAX_KEY_BYTES))


def parse_container_user(value: str) -> tuple[int, int]:
    """UID:GID of the workload container: a third user that shares one group with us."""
    if re.fullmatch(r"[1-9][0-9]{0,9}:[1-9][0-9]{0,9}", value) is None:
        raise ValueError("container_user_rejected")
    uid, gid = map(int, value.split(":"))
    if uid == os.getuid() or gid not in {os.getgid(), *os.getgroups()}:
        raise ValueError("container_user_rejected")
    return uid, gid
