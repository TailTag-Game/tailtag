"""Django application configuration for the V0 operator console (#549)."""

from __future__ import annotations

from django.apps import AppConfig
from django.contrib.admin.apps import AdminConfig


class OperatorConsoleConfig(AppConfig):
    """Hold the console templates, which load before Django's admin templates."""

    default_auto_field = "django.db.models.BigAutoField"
    name = "operator_console"


class OperatorConsoleAdminConfig(AdminConfig):
    """Make the TailTag operator console the default admin site."""

    default_site = "operator_console.site.TailTagAdminSite"
