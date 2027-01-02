"""Registered phones and notification settings (#688).

The criteria are in the refinement of #688. They keep the numbers of #575.
"""

from __future__ import annotations

import datetime
from collections.abc import Callable
from typing import Any

import pytest
import sentry_sdk
import yaml
from django.contrib import admin
from django.db import connection
from django.utils import timezone
from rest_framework.test import APIClient

from accounts.models import User
from config import openapi_components
from feature_flags.models import FeatureFlag
from notifications.models import (
    INSTALLATION_ID_MAX_LENGTH,
    CatchRequestAlerts,
    NotificationSettings,
    Phone,
)
from profiles.models import PlayerProfile
from tests.authentication_support import create_test_user, force_authenticated_client
from tests.fursuit_test_support import create_eligible_user
from tests.notification_test_support import (
    INSTALLATION_ID,
    create_phone,
    create_phones,
)
from tests.observability_test_support import (
    capture_json_stdout,
    identity,
    sentry_capturing,
)

REGISTER = "/api/notifications/phones/"
REMOVE = "/api/notifications/phones/remove/"
SETTINGS = "/api/notifications/settings/"
DEFAULTS = {
    "catch_requests": "balanced",
    "catch_results": True,
    "session_reminders": True,
}
INVALID = {"code": "invalid_request", "detail": "The request body is invalid."}

pytestmark = pytest.mark.django_db


def _post(user: User, path: str, installation_id: object = INSTALLATION_ID) -> Any:
    return force_authenticated_client(user=user).post(
        path, {"installation_id": installation_id}, format="json"
    )


def _owners() -> dict[str, int]:
    return dict(Phone.objects.values_list("installation_id", "player_id"))


# --- Phones -------------------------------------------------------------------


def test_a_player_registers_and_removes_their_own_phone() -> None:
    """AC13, AC13a."""
    player = create_eligible_user()
    before = timezone.now()

    registered = _post(player, REGISTER)

    assert (registered.status_code, registered.content) == (204, b"")
    phone = Phone.objects.get()
    assert (phone.player_id, phone.installation_id) == (player.pk, INSTALLATION_ID)
    assert before <= phone.refreshed_at <= timezone.now()

    removed = _post(player, REMOVE)

    assert (removed.status_code, removed.content) == (204, b"")
    assert not Phone.objects.exists()


def test_a_refresh_keeps_one_row_and_stores_the_new_time() -> None:
    """AC15: a refresh is a second registration of the same phone."""
    player = create_eligible_user()
    phone = create_phone(player, age=datetime.timedelta(days=30))

    assert _post(player, REGISTER).status_code == 204

    refreshed = Phone.objects.get()
    assert refreshed.pk == phone.pk
    assert refreshed.refreshed_at > phone.refreshed_at


def test_a_phone_moves_to_the_player_who_registers_it_last() -> None:
    """AC14, AC13a: the answer does not show that the server knew the phone."""
    first, second = create_eligible_user(), create_eligible_user()
    create_phone(first, age=datetime.timedelta(days=1))
    other = create_phone(first, "other-phone-of-first")

    moved = _post(second, REGISTER)

    assert (moved.status_code, moved.content) == (204, b"")
    assert _owners() == {INSTALLATION_ID: second.pk, other.installation_id: first.pk}


def test_removal_of_an_unknown_phone_or_of_another_player_changes_nothing() -> None:
    """AC13a."""
    owner, stranger = create_eligible_user(), create_eligible_user()
    create_phone(owner)

    answers = [_post(stranger, REMOVE), _post(stranger, REMOVE, "never-registered")]

    assert [(a.status_code, a.content) for a in answers] == [(204, b"")] * 2
    assert _owners() == {INSTALLATION_ID: owner.pk}


def test_an_eleventh_phone_replaces_the_one_with_the_oldest_refresh() -> None:
    """AC19a: the age is the last refresh, not the first registration."""
    player, other = create_eligible_user(), create_eligible_user()
    create_phone(other, "phone-of-other", age=datetime.timedelta(days=50))
    phones = create_phones(player, 10, prefix="phone")
    # The phone that was registered first is in daily use.
    assert _post(player, REGISTER, phones[0].installation_id).status_code == 204

    assert _post(player, REGISTER).status_code == 204

    kept = {phone.installation_id for phone in phones if phone != phones[1]}
    assert _owners() == {
        "phone-of-other": other.pk,
        **dict.fromkeys(kept | {INSTALLATION_ID}, player.pk),
    }


def test_a_refresh_at_the_limit_removes_no_phone() -> None:
    """AC19a."""
    player = create_eligible_user()
    phones = create_phones(player, 10, prefix="phone")

    assert _post(player, REGISTER, phones[0].installation_id).status_code == 204

    assert Phone.objects.filter(player_id=player.pk).count() == 10


@pytest.mark.parametrize(
    "body",
    [
        {},
        {"installation_id": None},
        {"installation_id": ""},
        {"installation_id": 1234567890},
        {"installation_id": "x" * 65},
        {"installation_id": f"{INSTALLATION_ID}\n"},
        {"installation_id": f" {INSTALLATION_ID}"},
        # An old push token: an ID, a colon, and a long second part.
        {"installation_id": f"{INSTALLATION_ID}:APA91b"},
        {"installation_id": INSTALLATION_ID, "title": "Hello"},
        {"installation_id": INSTALLATION_ID, "player_id": 1},
        [INSTALLATION_ID],
        INSTALLATION_ID,
    ],
)
def test_an_invalid_body_gets_one_fixed_answer(body: object) -> None:
    """AC13c, and permanent rule 1: no text, no recipient, and no push token."""
    client = force_authenticated_client(user=create_eligible_user())

    response = client.post(REGISTER, body, format="json")

    assert (response.status_code, response.json()) == (400, INVALID)
    assert not Phone.objects.exists()


@pytest.mark.parametrize("path", [REGISTER, REMOVE])
@pytest.mark.parametrize(
    ("body", "content_type"),
    [
        (f'{{"installation_id": "{INSTALLATION_ID}"', "application/json"),
        (f"installation_id={INSTALLATION_ID}", "application/x-www-form-urlencoded"),
        (f'{{"installation_id": "{INSTALLATION_ID}:x"}}', "application/json"),
    ],
    ids=["truncated", "form", "push-token"],
)
def test_a_body_that_is_not_valid_json_gets_the_same_answer(
    path: str, body: str, content_type: str
) -> None:
    """AC13c: both phone endpoints use the same rules."""
    player = create_eligible_user()
    create_phone(player)

    response = force_authenticated_client(user=player).post(
        path, body, content_type=content_type
    )

    assert (response.status_code, response.json()) == (400, INVALID)
    assert _owners() == {INSTALLATION_ID: player.pk}


@pytest.mark.parametrize("installation_id", ["a", "-" * 64, "AZaz09_-"])
def test_each_documented_installation_id_is_valid(installation_id: str) -> None:
    """AC13c."""
    player = create_eligible_user()

    assert _post(player, REGISTER, installation_id).status_code == 204
    assert _owners() == {installation_id: player.pk}


# --- Who can call ---------------------------------------------------------------


def _disabled() -> User:
    player = create_eligible_user()
    PlayerProfile.objects.filter(pk=player.pk).update(is_enabled=False)
    return player


def _not_onboarded() -> User:
    player = create_test_user()
    PlayerProfile.objects.create(user=player)
    return player


def _without_current_terms() -> User:
    FeatureFlag.objects.filter(key="terms_required").update(enabled=True)
    return create_eligible_user()


@pytest.mark.parametrize(
    "create_player", [_disabled, _not_onboarded, _without_current_terms]
)
def test_a_player_who_cannot_take_part_can_only_remove_a_phone(
    create_player: Callable[[], User],
) -> None:
    """AC13b, AC17b."""
    player = create_player()
    client = force_authenticated_client(user=player)
    create_phone(player)

    refused = [
        _post(player, REGISTER, "a-new-phone"),
        client.get(SETTINGS),
        client.patch(SETTINGS, {"catch_results": False}, format="json"),
    ]

    assert [response.status_code for response in refused] == [403, 403, 403]
    assert _owners() == {INSTALLATION_ID: player.pk}
    assert not NotificationSettings.objects.exists()
    assert _post(player, REMOVE).status_code == 204
    assert not Phone.objects.exists()


def test_every_operation_needs_a_sign_in() -> None:
    """AC13b, AC17b."""
    create_phone(create_eligible_user())
    client = APIClient()
    body = {"installation_id": INSTALLATION_ID}

    responses = [
        client.post(REGISTER, body, format="json"),
        client.post(REMOVE, body, format="json"),
        client.get(SETTINGS),
        client.patch(SETTINGS, {"catch_results": False}, format="json"),
    ]

    assert [response.status_code for response in responses] == [401] * 4
    assert Phone.objects.count() == 1


# --- Settings -------------------------------------------------------------------


def test_a_player_with_no_row_reads_the_defaults() -> None:
    """AC17, AC17a: a read creates no row."""
    response = force_authenticated_client(user=create_eligible_user()).get(SETTINGS)

    assert (response.status_code, response.json()) == (200, DEFAULTS)
    assert not NotificationSettings.objects.exists()


def test_a_change_affects_only_its_own_settings_and_player() -> None:
    """AC17, AC17a."""
    player, other = create_eligible_user(), create_eligible_user()
    client = force_authenticated_client(user=player)

    first = client.patch(
        SETTINGS, {"catch_requests": "quiet", "catch_results": False}, format="json"
    )
    second = client.patch(SETTINGS, {"session_reminders": False}, format="json")

    assert (first.status_code, first.json()) == (
        200,
        {"catch_requests": "quiet", "catch_results": False, "session_reminders": True},
    )
    everything = {
        "catch_requests": "quiet",
        "catch_results": False,
        "session_reminders": False,
    }
    assert second.json() == client.get(SETTINGS).json() == everything
    assert NotificationSettings.objects.get().player_id == player.pk
    assert force_authenticated_client(user=other).get(SETTINGS).json() == DEFAULTS


@pytest.mark.parametrize("value", ["balanced", "quiet", "off"])
def test_each_catch_request_setting_is_stored(value: str) -> None:
    """AC17: a saved default is a stored choice too."""
    client = force_authenticated_client(user=create_eligible_user())

    response = client.patch(SETTINGS, {"catch_requests": value}, format="json")

    assert response.json() == {**DEFAULTS, "catch_requests": value}
    assert NotificationSettings.objects.get().catch_requests == value


@pytest.mark.parametrize(
    "body",
    [
        {},
        [],
        "quiet",
        {"catch_requests": "every_catch"},
        {"catch_requests": "Quiet"},
        {"catch_requests": None},
        {"catch_results": None},
        {"catch_results": "yes"},
        {"session_reminders": 1},
        {"session_reminders": False, "announcements": True},
    ],
)
def test_an_invalid_change_stores_nothing(body: object) -> None:
    """AC17b."""
    client = force_authenticated_client(user=create_eligible_user())

    response = client.patch(SETTINGS, body, format="json")

    assert (response.status_code, response.json()) == (400, INVALID)
    assert not NotificationSettings.objects.exists()


# --- Privacy --------------------------------------------------------------------


def _register(player: User) -> Any:
    return _post(player, REGISTER)


def _move(player: User) -> Any:
    create_phone(create_eligible_user())
    return _post(player, REGISTER)


def _remove(player: User) -> Any:
    create_phone(player)
    return _post(player, REMOVE)


def _refuse_player(player: User) -> Any:
    PlayerProfile.objects.filter(pk=player.pk).update(is_enabled=False)
    return _post(player, REGISTER)


def _refuse_body(player: User) -> Any:
    return _post(player, REGISTER, f"{INSTALLATION_ID}:APA91b")


def _fail_in_the_database(player: User) -> Any:
    # PostgreSQL repeats the whole row in the error of this constraint.
    with connection.cursor() as cursor:
        cursor.execute(
            "ALTER TABLE notifications_phone "
            "ADD CONSTRAINT forced_failure CHECK (installation_id = '')"
        )
    client = force_authenticated_client(user=player)
    client.raise_request_exception = False
    return client.post(REGISTER, {"installation_id": INSTALLATION_ID}, format="json")


@pytest.mark.parametrize(
    ("act", "status"),
    [
        (_register, 204),
        (_move, 204),
        (_remove, 204),
        (_refuse_player, 403),
        (_refuse_body, 400),
        (_fail_in_the_database, 500),
    ],
)
def test_no_log_sentry_data_or_response_shows_an_installation_id(
    act: Callable[[User], Any], status: int
) -> None:
    """AC19."""
    player = create_eligible_user()
    with (
        sentry_capturing(identity(), traces_sample_rate=1.0) as transport,
        capture_json_stdout() as stdout,
    ):
        with sentry_sdk.start_transaction(name="synthetic-notifications"):
            response = act(player)
        # It carries the breadcrumbs of the request.
        sentry_sdk.capture_message("synthetic-event-after-the-call")
        sentry_sdk.flush()

    assert response.status_code == status
    sent = transport.serialized()
    # Both channels saw the request, so the check below means something. A refused
    # request never reaches the table.
    assert ("notifications_phone" in sent) is (status not in (400, 403))
    assert "api/notifications/phones/" in stdout.text
    assert INSTALLATION_ID not in sent + stdout.text + response.content.decode()
    if status == 500:
        assert "PhoneStorageError" in sent
        assert "IntegrityError (SQLSTATE 23514)" in sent


def test_no_operator_page_and_no_text_of_a_phone_shows_its_id() -> None:
    """AC19."""
    phone = create_phone(create_eligible_user())

    assert INSTALLATION_ID not in f"{phone} {phone!r}"
    assert not admin.site.is_registered(Phone)
    assert not admin.site.is_registered(NotificationSettings)


def test_only_two_request_bodies_have_an_installation_id() -> None:
    """AC13, AC20c, and permanent rule 1."""
    response = APIClient().get("/api/schema/")
    schema = yaml.safe_load(response.content)

    schemas = schema["components"]["schemas"]
    assert [name for name, body in schemas.items() if "installation" in str(body)] == [
        "PhonePayload"
    ]
    users = {
        (path, method, part)
        for path, operations in schema["paths"].items()
        for method, operation in operations.items()
        for part, content in operation.items()
        if "PhonePayload" in str(content) or "installation_id" in str(content)
    }
    assert users == {
        (REGISTER, "post", "requestBody"),
        (REMOVE, "post", "requestBody"),
    }


def test_the_api_components_match_the_models() -> None:
    """AC20c."""
    assert tuple(CatchRequestAlerts.values) == openapi_components.CATCH_REQUEST_ALERTS
    assert openapi_components.INSTALLATION_ID_LENGTH == INSTALLATION_ID_MAX_LENGTH
