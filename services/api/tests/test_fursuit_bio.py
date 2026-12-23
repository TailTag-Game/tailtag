"""Acceptance tests for fursuit bios, bio reporting, admin, and policy pages (#574)."""

from __future__ import annotations

from typing import Any, cast
from urllib.parse import urlencode

import pytest
from django.core.files.storage import default_storage
from django.test import Client, override_settings
from django.urls import reverse

from accounts.models import User
from catches.models import Catch
from fursuits.models import Fursuit
from fursuits.normalization import (
    FURSUIT_BIO_MAX_LENGTH,
    FursuitBioError,
    normalize_fursuit_bio,
)
from profiles.models import PlayerProfile
from profiles.terms import CURRENT_TERMS_VERSION
from reports.models import Report, ReportReason
from tests.authentication_support import force_authenticated_client
from tests.fursuit_tag_test_support import (
    create_preview_scenario,
    owner_client,
)
from tests.fursuit_test_support import (
    assert_fursuit_response,
    create_eligible_user,
    create_fursuit_record,
    raw_client_request,
)
from tests.observability_test_support import (
    capture_json_stdout,
    identity,
    recorded_outcomes,
    sentry_capturing,
)
from tests.profile_test_support import (
    RECORDING_STORAGES,
    RecordingStorage,
    image_upload,
)

pytestmark = pytest.mark.django_db


# --- AC2: bio normalization ---------------------------------------------------


@pytest.mark.parametrize(
    ("raw", "expected"),
    [
        ("", ""),
        ("   \n\r\n  ", ""),
        ("  Blue fox\r\nLikes hugs  ", "Blue fox\nLikes hugs"),
        ("Line 1\rLine 2", "Line 1\nLine 2"),
        ("Para 1\n\n\n\nPara 2", "Para 1\n\nPara 2"),
        ("Cafe\u0301", "Caf\u00e9"),
        ("\U0001f43e" * FURSUIT_BIO_MAX_LENGTH, "\U0001f43e" * FURSUIT_BIO_MAX_LENGTH),
    ],
)
def test_normalize_fursuit_bio_accepts_and_normalizes_valid_input(
    raw: str, expected: str
) -> None:
    assert normalize_fursuit_bio(raw) == expected


@pytest.mark.parametrize(
    ("raw", "expected_code"),
    [
        ("secret\x00bio", "invalid"),
        ("secret\tbio", "invalid"),
        ("secret\u2028bio", "invalid"),
        ("secret\u2029bio", "invalid"),
        ("secret" + ("a" * FURSUIT_BIO_MAX_LENGTH), "invalid_length"),
    ],
)
def test_normalize_fursuit_bio_rejects_disallowed_or_overlong_without_echo(
    raw: str, expected_code: str
) -> None:
    with pytest.raises(FursuitBioError) as exc_info:
        normalize_fursuit_bio(raw)
    assert exc_info.value.code == expected_code
    assert "secret" not in exc_info.value.safe_message


# --- AC1, AC3, AC4: create and patch API --------------------------------------


@override_settings(STORAGES=RECORDING_STORAGES)
def test_create_fursuit_supports_optional_bio_and_rejects_invalid_or_duplicate() -> (
    None
):
    owner = create_eligible_user()
    client = force_authenticated_client(user=owner)

    # Backward-compatible create without bio (AC3, G7).
    without_bio = client.post(
        "/api/fursuits/",
        {"name": "No Bio", "photo": image_upload()},
    )
    assert without_bio.status_code == 201
    assert assert_fursuit_response(without_bio)["bio"] == ""

    # Create with valid multiline bio normalized by server (AC3).
    with_bio = client.post(
        "/api/fursuits/",
        {
            "name": "With Bio",
            "bio": "  Line 1\r\n\r\n\r\nLine 2  ",
            "photo": image_upload(),
        },
    )
    assert with_bio.status_code == 201
    assert assert_fursuit_response(with_bio)["bio"] == "Line 1\n\nLine 2"

    # Invalid bio passes DRF CharField but fails normalize_fursuit_bio before
    # storing media, returning 400 with a fixed message and persisting nothing.
    storage = cast(RecordingStorage, default_storage)
    events_before = len(storage.events)
    invalid = client.post(
        "/api/fursuits/",
        {"name": "Bad Bio", "bio": "bad\ttext", "photo": image_upload()},
    )
    assert invalid.status_code == 400
    assert "bio" in invalid.json()
    assert "bad" not in str(invalid.json())
    assert Fursuit.objects.filter(owner=owner).count() == 2
    assert len(storage.events) == events_before

    # Duplicate bio multipart parts are rejected by ClosedMultiPartParser.
    boundary = "----tailtagbio"
    body = (
        (
            f"--{boundary}\r\n"
            'Content-Disposition: form-data; name="name"\r\n\r\nDup\r\n'
            f"--{boundary}\r\n"
            'Content-Disposition: form-data; name="bio"\r\n\r\nOne\r\n'
            f"--{boundary}\r\n"
            'Content-Disposition: form-data; name="bio"\r\n\r\nTwo\r\n'
            f"--{boundary}\r\n"
            'Content-Disposition: form-data; name="photo"; filename="p.png"\r\n'
            "Content-Type: image/png\r\n\r\n"
        ).encode()
        + image_upload().read()
        + f"\r\n--{boundary}--\r\n".encode()
    )
    duplicate = raw_client_request(
        client,
        method="POST",
        path="/api/fursuits/",
        data=body,
        content_type=f"multipart/form-data; boundary={boundary}",
    )
    assert duplicate.status_code == 400


def test_patch_fursuit_updates_preserves_clears_and_validates_bio() -> None:
    owner = create_eligible_user()
    suit = create_fursuit_record(owner=owner, name="Alpha", bio="Original bio")
    client = force_authenticated_client(user=owner)
    path = f"/api/fursuits/{suit.pk}/"

    # Omitting bio preserves the stored bio.
    renamed = client.patch(path, {"name": "Beta"}, content_type="application/json")
    assert renamed.status_code == 200
    assert assert_fursuit_response(renamed)["bio"] == "Original bio"

    # Updating bio normalizes it; a no-op patch writes nothing.
    updated = client.patch(
        path, {"bio": "  New\r\n\r\n\r\nbio  "}, content_type="application/json"
    )
    assert updated.status_code == 200
    assert assert_fursuit_response(updated)["bio"] == "New\n\nbio"
    suit.refresh_from_db()
    updated_at = suit.updated_at

    noop = client.patch(path, {"bio": "New\n\nbio"}, content_type="application/json")
    assert noop.status_code == 200
    suit.refresh_from_db()
    assert suit.updated_at == updated_at

    # Sending blank or whitespace clears bio to "".
    cleared = client.patch(path, {"bio": "   "}, content_type="application/json")
    assert cleared.status_code == 200
    assert assert_fursuit_response(cleared)["bio"] == ""
    suit.refresh_from_db()
    assert suit.bio == ""

    # Invalid bio returns 400 and changes nothing.
    invalid = client.patch(
        path,
        {"bio": "x" * (FURSUIT_BIO_MAX_LENGTH + 1)},
        content_type="application/json",
    )
    assert invalid.status_code == 400
    assert "bio" in invalid.json()


# --- AC5: preview and catch history projections -------------------------------


def test_preview_and_catch_history_project_bio_and_hide_when_unavailable(
    settings: Any,
) -> None:
    settings.CATCH_REQUESTS_ENABLED = True
    scenario = create_preview_scenario("bio_proj")
    Fursuit.objects.filter(pk=scenario.fursuit.pk).update(bio="Friendly panther.")

    preview = scenario.catcher_client().post(
        "/api/catches/preview/",
        {"payload": scenario.payload},
        content_type="application/json",
    )
    assert preview.status_code == 200
    assert preview.json()["fursuit"]["bio"] == "Friendly panther."

    Catch.objects.create(
        catcher_user=scenario.catcher,
        fursuit=scenario.fursuit,
        convention=scenario.convention,
        activation=scenario.activation,
        catch_session=scenario.session,
    )
    history = scenario.catcher_client().get("/api/catches/")
    assert history.status_code == 200
    assert history.json()["results"][0]["fursuit"]["bio"] == "Friendly panther."

    # Disabling the owner hides the bio as null.
    PlayerProfile.objects.filter(pk=scenario.owner_profile.pk).update(is_enabled=False)
    hidden = scenario.catcher_client().get("/api/catches/")
    assert hidden.status_code == 200
    fursuit_json = hidden.json()["results"][0]["fursuit"]
    assert fursuit_json["available"] is False
    assert fursuit_json["bio"] is None


# --- AC7, AC8, AC9: reporting bio reason, bio_snapshot, and admin -------------


def test_inappropriate_bio_report_snapshots_bio_without_telemetry_leak(
    settings: Any,
) -> None:
    settings.CATCH_REQUESTS_ENABLED = True
    scenario = create_preview_scenario("bio_report")
    Fursuit.objects.filter(pk=scenario.fursuit.pk).update(
        bio="Reported bio secret text"
    )

    with sentry_capturing(identity()) as transport, capture_json_stdout() as logs:
        created = scenario.catcher_client().post(
            "/api/reports/",
            {
                "target": "suit",
                "tag_payload": scenario.payload,
                "reason": ReportReason.INAPPROPRIATE_BIO,
            },
            content_type="application/json",
        )
    assert created.status_code == 201
    report = Report.objects.get()
    assert report.reason == ReportReason.INAPPROPRIATE_BIO
    assert report.bio_snapshot == "Reported bio secret text"

    # Editing or clearing the suit bio later preserves the report snapshot.
    Fursuit.objects.filter(pk=scenario.fursuit.pk).update(bio="")
    report.refresh_from_db()
    assert report.bio_snapshot == "Reported bio secret text"

    # Telemetry records the reason without leaking bio text.
    assert recorded_outcomes(logs, transport) == [
        ("tailtag.reports.created", "succeeded", "inappropriate_bio")
    ]
    assert "Reported bio secret text" not in logs.text
    assert "Reported bio secret text" not in str(transport.events)

    # Player reports reject inappropriate_bio and store empty bio_snapshot.
    req = scenario.catcher_client().post(
        "/api/catches/requests/",
        {"payload": scenario.payload},
        content_type="application/json",
    )
    request_id = int(req.json()["request"]["id"])
    refused = owner_client(scenario.owner).post(
        "/api/reports/",
        {
            "target": "player",
            "catch_request_id": request_id,
            "reason": ReportReason.INAPPROPRIATE_BIO,
        },
        content_type="application/json",
    )
    assert refused.status_code == 400

    player_report = owner_client(scenario.owner).post(
        "/api/reports/",
        {
            "target": "player",
            "catch_request_id": request_id,
            "reason": ReportReason.HARASSMENT,
        },
        content_type="application/json",
    )
    assert player_report.status_code == 201
    assert Report.objects.get(target_type="player").bio_snapshot == ""


@override_settings(STORAGES=RECORDING_STORAGES)
def test_admin_displays_readonly_fursuit_bio_and_report_bio_snapshot(
    settings: Any,
) -> None:
    settings.CATCH_REQUESTS_ENABLED = True
    operator = User.objects.create_superuser("bio_op", password="safe-local-password")
    scenario = create_preview_scenario("bio_admin")
    Fursuit.objects.filter(pk=scenario.fursuit.pk).update(bio="Inspectable bio text")
    scenario.catcher_client().post(
        "/api/reports/",
        {
            "target": "suit",
            "tag_payload": scenario.payload,
            "reason": ReportReason.INAPPROPRIATE_BIO,
        },
        content_type="application/json",
    )
    report = Report.objects.get()

    admin_client = Client()
    admin_client.force_login(operator)

    fursuit_change = reverse(
        "admin:fursuits_fursuit_change", args=(scenario.fursuit.pk,)
    )
    fursuit_detail = admin_client.get(fursuit_change)
    assert fursuit_detail.status_code == 200
    assert b"Inspectable bio text" in fursuit_detail.content
    assert b'name="bio"' not in fursuit_detail.content

    # Forged bio change on admin POST leaves bio unchanged.
    admin_client.post(
        fursuit_change,
        urlencode({"is_enabled": "on", "bio": "Tampered"}),
        content_type="application/x-www-form-urlencoded",
    )
    scenario.fursuit.refresh_from_db()
    assert scenario.fursuit.bio == "Inspectable bio text"

    report_change = reverse("admin:reports_report_change", args=(report.pk,))
    report_detail = admin_client.get(report_change)
    assert report_detail.status_code == 200
    assert b"Inspectable bio text" in report_detail.content
    assert b'name="bio_snapshot"' not in report_detail.content


# --- AC15: privacy and terms pages --------------------------------------------


def test_privacy_and_terms_pages_cover_suit_bios_and_version_two() -> None:
    client = Client()
    privacy = client.get("/privacy/").content.decode()
    assert "Last updated: 12-22-2026" in privacy
    assert "Your suits: their names, bios, photos, and tags" in privacy
    assert "a copy of the reported suit name and bio" in privacy
    assert "the suit name, the suit bio, the suit photo, and the convention." in privacy
    assert "the current suit bio, and the suit photo in their catch history." in privacy

    terms = client.get("/terms/").content.decode()
    assert CURRENT_TERMS_VERSION == 2
    assert "Version 2. Last updated: 12-20-2026" in terms
    assert "suit names, suit bios, and suit photos are your content." in terms
