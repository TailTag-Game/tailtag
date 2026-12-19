"""Validate the handle-changed onboarding constraint in its own transaction."""

from django.contrib.postgres.operations import ValidateConstraint
from django.db import migrations


class Migration(migrations.Migration):
    dependencies = [
        ("profiles", "0003_playerprofile_handle_changed_at_and_more"),
    ]

    operations = [
        ValidateConstraint(
            model_name="playerprofile",
            name="profiles_player_profile_handle_changed_needs_onboarding",
        ),
    ]
