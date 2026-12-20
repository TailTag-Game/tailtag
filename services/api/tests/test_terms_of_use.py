"""Terms of use page, acceptance, and the flagged terms gate (#567 AC1 to AC7)."""

from __future__ import annotations

import re
from typing import TYPE_CHECKING

import pytest
from django.test import Client, override_settings
from django.utils import timezone
from rest_framework.test import APIClient

from accounts.models import User
from feature_flags.models import FeatureFlag
from profiles.eligibility import is_participation_eligible
from profiles.models import PlayerProfile
from profiles.terms import CURRENT_TERMS_VERSION
from tests.authentication_support import create_test_user, force_authenticated_client
from tests.fursuit_test_support import create_eligible_user
from tests.profile_test_support import RECORDING_STORAGES, image_upload

if TYPE_CHECKING:
    from rest_framework.response import (
        _MonkeyPatchedResponse,  # pyright: ignore[reportPrivateUsage]
    )

pytestmark = pytest.mark.django_db

TERMS_PATH = "/terms/"
TERMS_CODE = "terms_acceptance_required"


def _set_gate(*, enabled: bool) -> None:
    FeatureFlag.objects.filter(key="terms_required").update(enabled=enabled)


def _onboard(client: APIClient, **extra: object) -> _MonkeyPatchedResponse:
    return client.put(
        "/api/profile/",
        {"handle": "finn_42", "display_name": "Finn", **extra},
        format="json",
    )


def _accept(client: APIClient, version: object) -> _MonkeyPatchedResponse:
    return client.post("/api/profile/terms/", {"terms_version": version}, format="json")


def test_the_terms_page_is_public_static_html_with_no_cookie() -> None:
    response = Client().get(TERMS_PATH)

    assert response.status_code == 200
    assert response["Content-Type"].startswith("text/html")
    assert not response.cookies
    page = response.content.decode()
    for active_content in ("<script", "<form", "<iframe"):
        assert active_content not in page
    assert re.search(
        rf"Version {CURRENT_TERMS_VERSION}\. Last updated: \d{{2}}-\d{{2}}-\d{{4}}",
        page,
    )


_REQUIRED_STATEMENTS = (
    "TailTag is for people 18 and over.",
    "zero tolerance for objectionable content and for players who abuse others",
    "use Report in the app",
    "We review reports within 24 hours.",
    "disable a suit, remove catches, or disable the account",
    'href="mailto:finn@finnthepanther.com"',
    'href="/privacy/"',
)


def test_the_terms_hold_each_required_statement() -> None:
    """AC1: age, zero tolerance, reporting, operator actions, and contact."""
    page = Client().get(TERMS_PATH).content.decode()
    missing = [s for s in _REQUIRED_STATEMENTS if s not in page]
    assert missing == []


def test_the_privacy_policy_links_the_terms() -> None:
    assert f'href="{TERMS_PATH}"' in Client().get("/privacy/").content.decode()


@pytest.mark.parametrize("gate", [False, True], ids=["gate-off", "gate-on"])
def test_onboarding_with_the_current_terms_records_acceptance(gate: bool) -> None:
    """AC3: one transaction saves the profile and the acceptance."""
    _set_gate(enabled=gate)
    user = create_test_user()

    response = _onboard(
        force_authenticated_client(user=user), terms_version=CURRENT_TERMS_VERSION
    )

    assert response.status_code == 200, response.content
    assert response.json()["terms_acceptance_required"] is False
    profile = PlayerProfile.objects.get(user=user)
    assert profile.onboarding_complete
    assert profile.terms_version == CURRENT_TERMS_VERSION
    assert profile.terms_accepted_at is not None


@pytest.mark.parametrize(
    ("gate", "extra"),
    [
        pytest.param(True, {}, id="gate-on-missing"),
        pytest.param(
            True, {"terms_version": CURRENT_TERMS_VERSION - 1}, id="gate-on-old"
        ),
        pytest.param(
            False, {"terms_version": CURRENT_TERMS_VERSION + 1}, id="gate-off-future"
        ),
    ],
)
def test_onboarding_refuses_missing_or_wrong_terms_and_saves_nothing(
    gate: bool, extra: dict[str, object]
) -> None:
    """AC3: a refused onboarding leaves the profile incomplete."""
    _set_gate(enabled=gate)
    user = create_test_user()

    response = _onboard(force_authenticated_client(user=user), **extra)

    assert response.status_code == 400
    errors = response.json()["terms_version"]
    assert errors == ["Accept the current terms of use."]
    assert not PlayerProfile.objects.filter(
        user=user, onboarding_completed_at__isnull=False
    ).exists()
    assert not PlayerProfile.objects.filter(
        user=user, terms_version__isnull=False
    ).exists()


def test_onboarding_with_prior_terms_version_works_while_gate_is_off() -> None:
    """An older app build still onboards while the gate is off, recording its version."""
    prior_version = CURRENT_TERMS_VERSION - 1
    user = create_test_user()

    response = _onboard(
        force_authenticated_client(user=user), terms_version=prior_version
    )

    assert response.status_code == 200, response.content
    assert response.json()["terms_acceptance_required"] is True
    profile = PlayerProfile.objects.get(user=user)
    assert profile.onboarding_complete
    assert profile.terms_version == prior_version
    assert profile.terms_accepted_at is not None
    assert is_participation_eligible(user)

    # Turning the gate on requires the player to accept the current version.
    _set_gate(enabled=True)
    assert not is_participation_eligible(user)
    accepted = _accept(force_authenticated_client(user=user), CURRENT_TERMS_VERSION)
    assert accepted.status_code == 200
    assert accepted.json()["terms_acceptance_required"] is False
    profile.refresh_from_db()
    assert profile.terms_version == CURRENT_TERMS_VERSION


def test_onboarding_without_terms_still_works_while_the_gate_is_off() -> None:
    """AC3, AC6: old app builds keep onboarding until an operator turns the gate on."""
    user = create_test_user()

    response = _onboard(force_authenticated_client(user=user))

    assert response.status_code == 200
    assert response.json()["terms_acceptance_required"] is True
    assert is_participation_eligible(user)


def test_the_accept_endpoint_records_once_and_refuses_other_versions() -> None:
    """AC4, AC5: a repeat keeps the first time, and a wrong version saves nothing."""
    user = create_eligible_user()
    client = force_authenticated_client(user=user)
    assert client.get("/api/profile/").json()["terms_acceptance_required"] is True

    outdated = _accept(client, CURRENT_TERMS_VERSION + 1)
    assert outdated.status_code == 400
    assert PlayerProfile.objects.get(user=user).terms_version is None

    first = _accept(client, CURRENT_TERMS_VERSION)
    accepted_at = PlayerProfile.objects.get(user=user).terms_accepted_at
    repeat = _accept(client, CURRENT_TERMS_VERSION)

    assert (first.status_code, repeat.status_code) == (200, 200)
    assert repeat.json()["terms_acceptance_required"] is False
    assert PlayerProfile.objects.get(user=user).terms_accepted_at == accepted_at
    assert APIClient().post(
        "/api/profile/terms/", {"terms_version": CURRENT_TERMS_VERSION}
    ).status_code in {
        401,
        403,
    }


def test_a_disabled_player_cannot_accept_terms() -> None:
    user = create_eligible_user()
    PlayerProfile.objects.filter(user=user).update(is_enabled=False)

    response = _accept(force_authenticated_client(user=user), CURRENT_TERMS_VERSION)

    assert response.status_code == 403
    assert PlayerProfile.objects.get(user=user).terms_version is None


@override_settings(STORAGES=RECORDING_STORAGES)
def test_the_gate_blocks_participation_and_writes_until_the_player_accepts() -> None:
    """AC7: with the gate on, an unaccepted player is ineligible and writes get 403."""
    user = create_eligible_user()
    client = force_authenticated_client(user=user)
    assert is_participation_eligible(user)

    _set_gate(enabled=True)

    assert not is_participation_eligible(user)
    refused = {
        "patch": client.patch("/api/profile/", {"display_name": "W"}, format="json"),
        "put": client.put(
            "/api/profile/",
            {"handle": "other_1", "display_name": "W"},
            format="json",
        ),
        "avatar": client.put(
            "/api/profile/avatar/", {"avatar": image_upload()}, format="multipart"
        ),
        "suit": client.post("/api/fursuits/", {}, format="multipart"),
    }
    for name, response in refused.items():
        assert response.status_code == 403, name
        assert response.json()["code"] == TERMS_CODE, name
    assert PlayerProfile.objects.get(user=user).display_name == "Eligible Player"

    assert _accept(client, CURRENT_TERMS_VERSION).status_code == 200

    assert is_participation_eligible(user)
    patched = client.patch("/api/profile/", {"display_name": "W"}, format="json")
    assert patched.status_code == 200


@override_settings(STORAGES=RECORDING_STORAGES)
def test_the_gate_lets_onboarding_upload_an_avatar_before_accepting() -> None:
    """AC7 covers writes after onboarding only. Onboarding sends the terms last."""
    _set_gate(enabled=True)
    client = force_authenticated_client(user=create_test_user())

    response = client.put(
        "/api/profile/avatar/", {"avatar": image_upload()}, format="multipart"
    )

    assert response.status_code == 200


def test_the_terms_code_names_only_a_terms_block() -> None:
    """A disabled player gets the plain 403, so the app shows the right screen."""
    _set_gate(enabled=True)
    disabled: User = create_eligible_user()
    PlayerProfile.objects.filter(user=disabled).update(is_enabled=False)

    response = force_authenticated_client(user=disabled).post(
        "/api/fursuits/", {}, format="multipart"
    )

    assert response.status_code == 403
    assert response.json().get("code") != TERMS_CODE


def test_the_terms_constraint_rejects_half_an_acceptance() -> None:
    """A version with no time, or a time with no version, never persists."""
    from django.db import IntegrityError, transaction

    user = create_eligible_user()
    halves = ({"terms_accepted_at": timezone.now()}, {"terms_version": 1})
    for half in halves:
        with pytest.raises(IntegrityError), transaction.atomic():
            PlayerProfile.objects.filter(user=user).update(**half)
