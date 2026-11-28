"""Seed the passkeys flag as off in every environment (#549 G4).

The app reads it only after #548 ships. An operator turns it on per
environment in the console.
"""

from __future__ import annotations

from typing import Any

from django.db import migrations

PASSKEYS_ENABLED = "passkeys_enabled"


def seed(apps: Any, schema_editor: Any) -> None:
    flag = apps.get_model("feature_flags", "FeatureFlag")
    flag.objects.get_or_create(key=PASSKEYS_ENABLED, defaults={"enabled": False})


def unseed(apps: Any, schema_editor: Any) -> None:
    flag = apps.get_model("feature_flags", "FeatureFlag")
    flag.objects.filter(key=PASSKEYS_ENABLED).delete()


class Migration(migrations.Migration):
    dependencies = [
        ("feature_flags", "0001_initial"),
    ]

    operations = [
        migrations.RunPython(seed, unseed),
    ]
