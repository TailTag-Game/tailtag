"""Django application configuration for feature flags (#549)."""

from __future__ import annotations

from django.apps import AppConfig


class FeatureFlagsConfig(AppConfig):
    """Configure the feature flag application."""

    default_auto_field = "django.db.models.BigAutoField"
    name = "feature_flags"
    verbose_name = "Feature flags"
