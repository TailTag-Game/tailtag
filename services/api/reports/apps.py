"""Django application configuration for player reports (#567)."""

from __future__ import annotations

from django.apps import AppConfig


class ReportsConfig(AppConfig):
    """Configure the reports application."""

    default_auto_field = "django.db.models.BigAutoField"
    name = "reports"
    verbose_name = "Reports"
