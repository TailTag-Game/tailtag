"""Seed the notification switch as off in every environment (#575 G20, #689).

While it is off, the notification worker sends no alert, and the app asks no
notification question. An operator turns it on for each environment in the console.
"""

from __future__ import annotations

from typing import Any

from django.db import migrations

NOTIFICATIONS_ENABLED = "notifications_enabled"


def seed(apps: Any, schema_editor: Any) -> None:
    flag = apps.get_model("feature_flags", "FeatureFlag")
    flag.objects.get_or_create(key=NOTIFICATIONS_ENABLED, defaults={"enabled": False})


def unseed(apps: Any, schema_editor: Any) -> None:
    flag = apps.get_model("feature_flags", "FeatureFlag")
    flag.objects.filter(key=NOTIFICATIONS_ENABLED).delete()


class Migration(migrations.Migration):
    dependencies = [
        ("feature_flags", "0003_seed_terms_required"),
    ]

    operations = [
        migrations.RunPython(seed, unseed),
    ]
