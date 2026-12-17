"""#336 AC8/AC12: credential and container-user rules with no person present."""

import os
import time
from collections.abc import Iterator
from pathlib import Path

import pytest

from tailtag_simulator.clerk import SECRET_PREFIX
from tailtag_simulator.unattended import (
    MAX_SECRET_BYTES,
    check_key_file,
    parse_container_user,
    read_secret_file,
    read_secret_pipe,
    secret_pipe,
)

SECRET = SECRET_PREFIX.encode() + b"SENTINEL"


@pytest.fixture
def pipe() -> Iterator[tuple[int, int]]:
    reader, writer = os.pipe()
    yield reader, writer
    for descriptor in (reader, writer):
        try:
            os.close(descriptor)
        except OSError:
            pass  # The test closed it.


def test_the_secret_is_read_once(pipe: tuple[int, int]) -> None:
    reader, writer = pipe
    os.write(writer, SECRET + b"\n")
    os.close(writer)
    assert read_secret_pipe(reader) == SECRET.decode()
    with pytest.raises(ValueError, match="rejected"):
        read_secret_pipe(reader)


@pytest.mark.parametrize(
    "raw",
    [
        b"",
        b"\n",
        b"x" * (MAX_SECRET_BYTES + 1),
        SECRET + b"\nextra",
        SECRET + b" extra\n",
    ],
    ids=["empty", "blank", "oversized", "line", "word"],
)
def test_bad_input_fails_the_same_way_in_the_pipe_and_in_the_file(
    pipe: tuple[int, int], tmp_path: Path, raw: bytes
) -> None:
    reader, writer = pipe
    os.write(writer, raw)
    os.close(writer)
    with pytest.raises(ValueError, match="rejected"):
        read_secret_pipe(reader)
    path = tmp_path / "secret"
    path.write_bytes(raw)
    path.chmod(0o600)
    with pytest.raises(ValueError, match="rejected"):
        read_secret_file(path)


def test_the_longest_accepted_secret_also_passes_the_pipe(tmp_path: Path) -> None:
    """A secret that only the pipe refuses would leave a hold behind."""
    path = tmp_path / "secret"
    path.write_bytes(SECRET.ljust(MAX_SECRET_BYTES, b"x"))
    path.chmod(0o600)
    secret = read_secret_file(path)
    reader = secret_pipe(secret)
    try:
        assert read_secret_pipe(reader).encode() == secret
    finally:
        os.close(reader)


@pytest.mark.parametrize("raw", [SECRET + b"\nextra", b"x" * 600])
def test_extra_input_fails_at_once_while_the_writer_stays_open(
    pipe: tuple[int, int], raw: bytes
) -> None:
    os.write(pipe[1], raw)
    started = time.monotonic()
    with pytest.raises(ValueError, match="rejected"):
        read_secret_pipe(pipe[0])
    assert time.monotonic() - started < 5


def test_only_a_pipe_can_carry_the_secret(tmp_path: Path) -> None:
    path = tmp_path / "secret"
    path.write_bytes(SECRET + b"\n")
    with path.open("rb") as stream, pytest.raises(ValueError, match="rejected"):
        read_secret_pipe(stream.fileno())


@pytest.mark.parametrize("mode", [0o604, 0o640])
def test_a_credential_file_that_others_can_read_is_refused(
    tmp_path: Path, mode: int
) -> None:
    path = tmp_path / "credential"
    path.write_bytes(SECRET)
    path.chmod(0o400)
    assert read_secret_file(path) == SECRET
    check_key_file(path)
    link = tmp_path / "link"
    link.symlink_to(path)
    with pytest.raises(OSError):
        read_secret_file(link)
    path.chmod(mode)
    for read in (read_secret_file, check_key_file):
        with pytest.raises(ValueError, match="rejected"):
            read(path)


def test_the_container_user_is_a_third_user_in_a_shared_group() -> None:
    uid, gid = os.getuid(), os.getgid()
    assert parse_container_user(f"{uid + 1}:{gid}") == (uid + 1, gid)
    foreign = max(gid, *os.getgroups()) + 1
    for value in (f"{uid}:{gid}", f"0:{gid}", f"{uid + 1}:0", f"{uid + 1}:{foreign}"):
        with pytest.raises(ValueError, match="rejected"):
            parse_container_user(value)
    for value in ("", "tailtag", f"{uid + 1}", f"{uid + 1}:{gid}:1"):
        with pytest.raises(ValueError, match="rejected"):
            parse_container_user(value)
