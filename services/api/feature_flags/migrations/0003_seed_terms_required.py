"""Seed the terms gate flag as off in every environment (#567 G23).

An operator turns it on after players have an app build that can accept the
terms of use.
"""

from __future__ import annotations

from typing import Any

from django.db import migrations

TERMS_REQUIRED = "terms_required"


def seed(apps: Any, schema_editor: Any) -> None:
    flag = apps.get_model("feature_flags", "FeatureFlag")
    flag.objects.get_or_create(key=TERMS_REQUIRED, defaults={"enabled": False})


def unseed(apps: Any, schema_editor: Any) -> None:
    flag = apps.get_model("feature_flags", "FeatureFlag")
    flag.objects.filter(key=TERMS_REQUIRED).delete()


class Migration(migrations.Migration):
    dependencies = [
        ("feature_flags", "0002_seed_passkeys_enabled"),
    ]

    operations = [
        migrations.RunPython(seed, unseed),
    ]
