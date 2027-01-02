"""Real PostgreSQL races for phones and notification settings (#688)."""

from __future__ import annotations

import datetime
from collections.abc import Callable
from concurrent.futures import ThreadPoolExecutor
from typing import Any

import pytest
from django.db import transaction

from accounts.deletion import AccountDeletion, AccountDeletionResult, delete_account
from accounts.models import User
from notifications.models import NotificationSettings, Phone
from notifications.services import (
    change_settings,
    delete_old_phones,
    delete_player_notifications,
    register_phone,
    remove_phone,
)
from profiles.models import PlayerProfile
from tests.account_deletion_test_support import FakeDeleter
from tests.authentication_support import force_authenticated_client
from tests.fursuit_test_support import create_eligible_user
from tests.lock_race_support import RESULT_SECONDS, race, start_blocked
from tests.notification_test_support import (
    INSTALLATION_ID,
    create_phone,
    create_phones,
)
from tests.profile_test_support import RecordingStorage

type Action = Callable[[], Any]

_DELETED = AccountDeletion(AccountDeletionResult.DELETED)

pytestmark = pytest.mark.django_db(transaction=True)


def _finish_first(first: Action, second: Action) -> Any:
    """Run *first* up to its commit, let *second* wait for it, and then commit."""
    with ThreadPoolExecutor(max_workers=1) as pool:
        with transaction.atomic():
            first()
            waiting = start_blocked(pool, second)
        return waiting.result(timeout=RESULT_SECONDS)


def _register(player: User, installation_id: str = INSTALLATION_ID) -> Action:
    return lambda: register_phone(player, installation_id)


def _change(player: User) -> Action:
    return lambda: change_settings(player, {"catch_results": False})


def _call(player: User, method: str, path: str, body: dict[str, object]) -> Action:
    def call() -> Any:
        client = force_authenticated_client(user=player)
        return getattr(client, method)(path, body, format="json").status_code

    return call


def _delete(player: User) -> Action:
    return lambda: delete_account(
        player.clerk_user_id, storage=RecordingStorage(), deleter=FakeDeleter()
    )


def test_two_players_who_register_one_new_phone_leave_one_row() -> None:
    """AC14a: the last registration to finish owns the phone."""
    first, second = create_eligible_user(), create_eligible_user()

    _finish_first(_register(first), _register(second))

    assert Phone.objects.get().player_id == second.pk


def test_two_players_at_the_limit_can_take_a_phone_from_each_other() -> None:
    """AC14a: without the shared lock order, this ends in a deadlock.

    The second player waits for the oldest phone of the first one. The first player
    then needs the oldest phone of the second one.
    """
    first, second = create_eligible_user(), create_eligible_user()
    oldest_of_first = create_phones(first, 10, prefix="first")[0]
    oldest_of_second = create_phones(second, 10, prefix="second")[0]

    race(
        lambda: Phone.objects.select_for_update().get(pk=oldest_of_first.pk),
        _register(second, oldest_of_first.installation_id),
        _register(first, oldest_of_second.installation_id),
    )

    owners = dict(Phone.objects.values_list("installation_id", "player_id"))
    assert owners[oldest_of_first.installation_id] == second.pk
    assert owners[oldest_of_second.installation_id] == first.pk
    assert sorted(owners.values()) == [first.pk] * 10 + [second.pk] * 10


def test_a_removal_by_the_former_player_keeps_a_phone_that_moved() -> None:
    """AC13a, AC14: the removal waits for the move and then finds no own phone."""
    former, current = create_eligible_user(), create_eligible_user()
    create_phone(former)

    _finish_first(_register(current), lambda: remove_phone(former, INSTALLATION_ID))

    assert Phone.objects.get().player_id == current.pk


def test_two_new_phones_at_the_same_moment_keep_the_limit() -> None:
    """AC19a: the second registration counts the phone of the first one."""
    player = create_eligible_user()
    phones = create_phones(player, 9, prefix="phone")

    _finish_first(_register(player, "new-one"), _register(player, "new-two"))

    kept = set(Phone.objects.values_list("installation_id", flat=True))
    assert kept == {"new-one", "new-two"} | {p.installation_id for p in phones[1:]}


def test_a_refresh_during_the_cleanup_keeps_the_phone() -> None:
    """AC15a."""
    player = create_eligible_user()
    create_phone(player, age=datetime.timedelta(days=61))

    deleted = _finish_first(_register(player), delete_old_phones)

    assert deleted == 0
    assert Phone.objects.get().player_id == player.pk


@pytest.mark.parametrize("write", [_register, _change])
def test_an_account_deletion_removes_a_row_that_was_added_first(
    write: Callable[[User], Action],
) -> None:
    """AC16."""
    player = create_eligible_user()

    assert _finish_first(write(player), _delete(player)) == _DELETED

    assert not Phone.objects.exists()
    assert not NotificationSettings.objects.exists()


@pytest.mark.parametrize(
    ("method", "path", "body"),
    [
        ("post", "/api/notifications/phones/", {"installation_id": "new-phone"}),
        ("patch", "/api/notifications/settings/", {"catch_results": False}),
    ],
)
def test_a_write_behind_an_account_deletion_is_refused(
    method: str, path: str, body: dict[str, object]
) -> None:
    """AC16: the deletion holds the profile and waits for the phone here."""
    player = create_eligible_user()
    phone = create_phone(player)

    deletion, status = race(
        lambda: Phone.objects.select_for_update().get(pk=phone.pk),
        _delete(player),
        _call(player, method, path, body),
    )

    assert (deletion, status) == (_DELETED, 403)
    assert not Phone.objects.exists()
    assert not NotificationSettings.objects.exists()
    assert not PlayerProfile.objects.filter(pk=player.pk).exists()


def test_a_phone_that_moved_survives_the_deletion_of_its_former_player() -> None:
    """AC14, AC16."""
    former, current = create_eligible_user(), create_eligible_user()
    create_phone(former)

    assert _finish_first(_register(current), _delete(former)) == _DELETED

    assert Phone.objects.get().player_id == current.pk


def test_a_registration_waits_for_a_cleanup_that_changes_the_profile_later() -> None:
    """AC20b: the simulation cleanup deletes the phones and then clears the avatar."""
    player = create_eligible_user()
    create_phone(player)

    with ThreadPoolExecutor(max_workers=1) as pool:
        with transaction.atomic():
            delete_player_notifications([player.pk])
            waiting = start_blocked(pool, _register(player))
            PlayerProfile.objects.filter(pk=player.pk).update(avatar_key=None)
        waiting.result(timeout=RESULT_SECONDS)

    assert Phone.objects.get().player_id == player.pk
