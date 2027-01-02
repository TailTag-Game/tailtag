"""Project URL configuration; application routes are registered by their apps."""

from __future__ import annotations

from django.contrib import admin
from django.urls import URLPattern, URLResolver, include, path
from drf_spectacular.views import SpectacularAPIView, SpectacularSwaggerView
from rest_framework.permissions import AllowAny

from accounts.views import (
    AccountDeletionPageView,
    AccountDeletionView,
    AppleRevocationView,
    CurrentUserView,
    PrivacyPolicyPageView,
    TermsOfUsePageView,
)
from feature_flags.views import PublicFeatureFlagsView
from health import views as health_views

urlpatterns: list[URLPattern | URLResolver] = [
    path("admin/", admin.site.urls),
    path("api/me/", CurrentUserView.as_view(), name="current-user"),
    path("api/account/", AccountDeletionView.as_view(), name="account"),
    path(
        "api/account/apple-revocation/",
        AppleRevocationView.as_view(),
        name="account-apple-revocation",
    ),
    path(
        "account-deletion/",
        AccountDeletionPageView.as_view(),
        name="account-deletion-page",
    ),
    path(
        "privacy/",
        PrivacyPolicyPageView.as_view(),
        name="privacy-policy-page",
    ),
    path(
        "terms/",
        TermsOfUsePageView.as_view(),
        name="terms-of-use-page",
    ),
    path(
        "api/feature-flags/",
        PublicFeatureFlagsView.as_view(),
        name="feature-flags",
    ),
    path("api/", include("profiles.urls")),
    path("api/fursuits/", include("fursuits.urls")),
    path("api/conventions/", include("conventions.urls")),
    path("api/catches/", include("catches.urls")),
    path("api/reports/", include("reports.urls")),
    path("api/events/", include("player_events.urls")),
    path("api/notifications/", include("notifications.urls")),
    path(
        "api/schema/",
        SpectacularAPIView.as_view(permission_classes=[AllowAny]),
        name="schema",
    ),
    path(
        "api/docs/",
        SpectacularSwaggerView.as_view(
            url_name="schema", permission_classes=[AllowAny]
        ),
        name="docs",
    ),
    path("health/live", health_views.live),
    path("health/ready", health_views.ready),
    path("health/identity", health_views.identity),
]
