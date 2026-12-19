"""Add the terms of use acceptance to player profiles (#567 G21)."""

from django.contrib.postgres.operations import AddConstraintNotValid
from django.db import migrations, models


class Migration(migrations.Migration):
    dependencies = [
        ("profiles", "0004_validate_handle_changed_needs_onboarding"),
    ]

    operations = [
        migrations.AddField(
            model_name="playerprofile",
            name="terms_accepted_at",
            field=models.DateTimeField(null=True),
        ),
        migrations.AddField(
            model_name="playerprofile",
            name="terms_version",
            field=models.PositiveSmallIntegerField(null=True),
        ),
        AddConstraintNotValid(
            model_name="playerprofile",
            constraint=models.CheckConstraint(
                condition=models.Q(
                    ("terms_accepted_at__isnull", True),
                    ("terms_version__isnull", True),
                )
                | models.Q(
                    ("terms_accepted_at__isnull", False),
                    ("terms_version__gte", 1),
                    ("terms_version__isnull", False),
                ),
                name="profiles_player_profile_terms_acceptance_complete",
            ),
        ),
    ]
