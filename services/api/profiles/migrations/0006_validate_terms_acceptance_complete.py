"""Validate the terms acceptance constraint in its own transaction."""

from django.contrib.postgres.operations import ValidateConstraint
from django.db import migrations


class Migration(migrations.Migration):
    dependencies = [
        ("profiles", "0005_playerprofile_terms_acceptance"),
    ]

    operations = [
        ValidateConstraint(
            model_name="playerprofile",
            name="profiles_player_profile_terms_acceptance_complete",
        ),
    ]
