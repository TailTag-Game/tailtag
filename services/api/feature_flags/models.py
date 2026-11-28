"""Stored on or off switches, one set per environment database (#549 G2)."""

from __future__ import annotations

import datetime
from typing import ClassVar

from django.db import models


class FeatureFlag(models.Model):
    """One flag. Only migrations add or delete flags. Operators change ``enabled``."""

    id: int
    pk: int
    key: models.CharField[str, str] = models.CharField(
        max_length=64,
        unique=True,
        editable=False,
        help_text="The stable flag name that code reads.",
    )
    enabled: models.BooleanField[bool, bool] = models.BooleanField(default=False)
    updated_at: models.DateTimeField[datetime.datetime, datetime.datetime] = (
        models.DateTimeField(auto_now=True)
    )

    class Meta:
        default_permissions = ("view",)
        permissions: ClassVar[list[tuple[str, str]]] = [
            ("set_feature_flag", "Can set a feature flag"),
        ]
        ordering: ClassVar[list[str]] = ["key"]
        constraints: ClassVar[list[models.BaseConstraint]] = [
            models.CheckConstraint(
                condition=~models.Q(key=""),
                name="feature_flags_featureflag_key_not_empty",
            ),
        ]

    def __str__(self) -> str:
        return self.key
