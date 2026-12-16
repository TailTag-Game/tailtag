"""The account deletion endpoint, operator command, and public page (#555)."""

from __future__ import annotations

from io import StringIO

import pytest
from django.core.management import call_command
from django.test import Client
from pytest import MonkeyPatch
from pytest_django.fixtures import SettingsWrapper

from accounts import deletion
from accounts.clerk_users import (
    AccountDeletionNotConfigured,
    ClerkUserDeletionFailed,
)
from accounts.models import DeletedClerkIdentity, UnfinishedAccountDeletion, User
from tests.account_deletion_test_support import FakeDeleter
from tests.authentication_support import (
    create_test_user,
    fake_clerk_session_verification,
    force_authenticated_client,
)

ACCOUNT_PATH = "/api/account/"
PAGE_PATH = "/account-deletion/"

pytestmark = pytest.mark.django_db


@pytest.fixture
def deleter(monkeypatch: MonkeyPatch) -> FakeDeleter:
    fake = FakeDeleter()
    monkeypatch.setattr(deletion, "get_clerk_user_deleter", lambda: fake)
    return fake


def test_delete_removes_only_the_caller(deleter: FakeDeleter) -> None:
    caller = create_test_user()
    bystander = create_test_user()

    response = force_authenticated_client(user=caller).delete(ACCOUNT_PATH)

    assert response.status_code == 204
    assert response.content == b""
    assert not User.objects.filter(pk=caller.pk).exists()
    assert User.objects.filter(pk=bystander.pk).exists()
    assert deleter.calls == [caller.clerk_user_id]
    assert DeletedClerkIdentity.objects.count() == 1


def test_an_anonymous_request_gets_401_and_deletes_nothing(
    deleter: FakeDeleter,
) -> None:
    user = create_test_user()

    response = Client().delete(ACCOUNT_PATH)

    assert response.status_code == 401
    assert User.objects.filter(pk=user.pk).exists()
    assert deleter.calls == []


def test_a_blocked_account_gets_409(deleter: FakeDeleter) -> None:
    staff = create_test_user()
    User.objects.filter(pk=staff.pk).update(is_staff=True)
    staff.refresh_from_db()

    response = force_authenticated_client(user=staff).delete(ACCOUNT_PATH)

    assert response.status_code == 409
    assert response.json() == {
        "code": "account_deletion_blocked",
        "detail": "This account cannot be deleted in the app.",
    }
    assert User.objects.filter(pk=staff.pk).exists()


def test_a_missing_secret_key_gets_503(settings: SettingsWrapper) -> None:
    settings.CLERK_SECRET_KEY = None
    user = create_test_user()

    response = force_authenticated_client(user=user).delete(ACCOUNT_PATH)

    assert response.status_code == 503
    assert response.json()["code"] == "account_deletion_unavailable"
    assert User.objects.filter(pk=user.pk).exists()
    assert not UnfinishedAccountDeletion.objects.exists()


def test_an_unfinished_deletion_gets_204_and_the_token_then_gets_401(
    deleter: FakeDeleter, monkeypatch: MonkeyPatch
) -> None:
    """#559 AC11, AC14: the Clerk user still exists, so its tokens stay valid."""
    subject = "user_unfinished_sentinel"
    create_test_user(clerk_user_id=subject)
    fake_clerk_session_verification(monkeypatch, subject=subject)
    deleter.error = ClerkUserDeletionFailed("x")
    headers = {"Authorization": "Bearer synthetic"}

    deleted = Client().delete(ACCOUNT_PATH, headers=headers)
    after = [
        Client().get("/api/me/", headers=headers),
        Client().delete(ACCOUNT_PATH, headers=headers),
    ]

    assert (deleted.status_code, deleted.content) == (204, b"")
    assert [(r.status_code, r.json()["code"]) for r in after] == [
        (401, "account_deleted")
    ] * 2
    assert not User.objects.exists()
    assert UnfinishedAccountDeletion.objects.count() == 1


def _no_key() -> FakeDeleter:
    raise AccountDeletionNotConfigured()


@pytest.mark.parametrize(
    ("prepare", "output", "code"),
    [
        ("user", "deleted", 0),
        ("tombstone", "already deleted", 0),
        ("nothing", "not found", 1),
        ("staff", "blocked", 2),
        ("no-key", "unavailable: deletion_not_configured", 3),
        ("clerk-failure", "unfinished: clerk_unavailable", 4),
        ("unfinished", "deleted", 0),
    ],
)
def test_the_command_prints_one_result_without_personal_data(
    deleter: FakeDeleter,
    monkeypatch: MonkeyPatch,
    prepare: str,
    output: str,
    code: int,
) -> None:
    subject = "user_command_sentinel"
    if prepare in {"user", "staff", "no-key", "clerk-failure", "unfinished"}:
        create_test_user(clerk_user_id=subject)
    if prepare == "staff":
        User.objects.filter(clerk_user_id=subject).update(is_staff=True)
    if prepare == "tombstone":
        deletion.record_deleted_subject(subject)
    if prepare == "no-key":
        monkeypatch.setattr(deletion, "get_clerk_user_deleter", _no_key)
    if prepare in {"clerk-failure", "unfinished"}:
        deleter.error = ClerkUserDeletionFailed("x")
    if prepare == "unfinished":
        deletion.delete_account(subject)
        deleter.error = None
    stdout = StringIO()

    exit_code = 0
    try:
        call_command("delete_player_account", "--clerk-user-id", subject, stdout=stdout)
    except SystemExit as error:
        exit_code = int(str(error.code))

    assert (stdout.getvalue().strip(), exit_code) == (output, code)
    assert subject not in stdout.getvalue()


def test_the_page_is_public_static_html() -> None:
    response = Client().get(PAGE_PATH)

    assert response.status_code == 200
    page = response.content.decode()
    assert "Delete your TailTag account" in page
    assert "within 30 days" in page
    assert "https://support.apple.com/en-us/102571" in page
    assert "mailto:finn@finnthepanther.com" in page
    assert (
        "TailTag deletes your game data at once. Your sign-in account and photos "
        "can take about a day longer."
    ) in page
    for active_content in ("<script", "<form", "<iframe"):
        assert active_content not in page
