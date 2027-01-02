"""Public behavior of the minimal V0 API foundation."""

from __future__ import annotations

import yaml
from django.apps import apps
from django.conf import settings
from django.test import Client


def test_foundation_exposes_profile_current_user_and_infrastructure_routes(
    client: Client,
) -> None:
    """The promoted service exposes only its explicitly approved route inventory."""
    schema_response = client.get("/api/schema/")

    assert settings.AUTH_USER_MODEL == "accounts.User"
    assert len(settings.AUTH_PASSWORD_VALIDATORS) == 4
    assert {"accounts", "conventions", "fursuits", "profiles"}.issubset(
        apps.app_configs
    )
    assert client.get("/admin/").status_code == 302
    assert client.get("/health/live").status_code == 200
    assert client.get("/api/docs/").status_code == 200
    assert client.post("/api/auth/signup", data={}).status_code == 404
    assert client.get("/api/fursuits").status_code == 404

    schema = yaml.safe_load(schema_response.content)
    assert schema_response.status_code == 200
    assert set(schema["paths"]) == {
        "/api/catches/",
        "/api/catches/confirm/",
        "/api/catches/preview/",
        "/api/catches/requests/",
        "/api/catches/requests/{id}/withdraw/",
        "/api/catches/incoming-requests/",
        "/api/catches/incoming-requests/summary/",
        "/api/catches/incoming-requests/{id}/approve/",
        "/api/catches/incoming-requests/{id}/decline/",
        "/api/catches/incoming-requests/{id}/undo-decline/",
        "/api/catches/incoming-requests/{id}/restore/",
        "/api/catches/incoming-requests/{id}/block/",
        "/api/me/",
        "/api/account/",
        "/api/account/apple-revocation/",
        "/api/feature-flags/",
        "/api/profile/",
        "/api/profile/avatar/",
        "/api/profile/terms/",
        "/api/reports/",
        "/api/events/read/",
        "/api/notifications/phones/",
        "/api/notifications/phones/remove/",
        "/api/notifications/settings/",
        "/api/conventions/",
        "/api/conventions/{id}/",
        "/api/conventions/active/",
        "/api/conventions/enrollments/",
        "/api/conventions/{convention_id}/fursuit-activations/",
        "/api/conventions/{convention_id}/fursuit-activations/{fursuit_id}/",
        "/api/conventions/{convention_id}/fursuit-activations/{fursuit_id}/catch-session/",
        "/api/conventions/{convention_id}/fursuit-activations/{fursuit_id}/catch-credential/",
        "/api/conventions/{convention_id}/fursuit-activations/{fursuit_id}/catch-credential/rotate/",
        "/api/conventions/{convention_id}/catch-credentials/resolve/",
        "/api/fursuits/",
        "/api/fursuits/stats/",
        "/api/fursuits/{id}/",
        "/api/fursuits/{id}/photo/",
        "/api/fursuits/{id}/tag/",
        "/api/fursuits/{id}/tag/replace/",
        "/api/schema/",
    }
