"""The operator console overview on the admin home page (#549 G8, G9, #576).

Each value appears only when the user holds its view permission. The overview
holds counts and convention fields only. It never holds a player, suit,
request, token, or Clerk identifier.
"""

from __future__ import annotations

import datetime
from dataclasses import dataclass
from typing import Final

from django.db.models import Count, QuerySet

from accounts.models import User
from catches.models import CatchRequest, CatchRequestState, CleanupRun
from conventions.models import (
    Convention,
    ConventionEnrollment,
    ConventionStatus,
    FursuitActivation,
)
from conventions.review_deadline import database_now
from fursuits.models import Fursuit
from notifications.status import AlertStatus, read_alert_status
from profiles.models import PlayerProfile
from reports.models import Report, ReportStatus

VIEW_CONVENTION: Final = "conventions.view_convention"
VIEW_ENROLLMENT: Final = "conventions.view_conventionenrollment"
VIEW_ACTIVATION: Final = "conventions.view_fursuitactivation"
VIEW_REQUEST: Final = "catches.view_catchrequest"
VIEW_PROFILE: Final = "profiles.view_playerprofile"
VIEW_FURSUIT: Final = "fursuits.view_fursuit"
VIEW_CLEANUP_RUN: Final = "catches.view_cleanuprun"
VIEW_REPORT: Final = "reports.view_report"
# The notification worker has no own permission. Its switch is a feature flag (#689).
VIEW_FLAG: Final = "feature_flags.view_featureflag"


@dataclass(frozen=True)
class ConventionSummary:
    """One Active convention. A count is None when the user cannot see it."""

    id: int
    name: str
    start_date: datetime.date
    end_date: datetime.date
    time_zone: str | None
    enrolled_players: int | None
    active_activations: int | None
    pending_requests: int | None


@dataclass(frozen=True)
class CleanupSummary:
    """The latest cleanup run. ``run`` is None when no run is recorded."""

    run: CleanupRun | None


@dataclass(frozen=True)
class Overview:
    """The overview values. A value is None when the user cannot see it."""

    conventions: list[ConventionSummary] | None
    show_enrolled: bool
    show_activations: bool
    show_pending: bool
    enabled_profiles: int | None
    enabled_fursuits: int | None
    cleanup: CleanupSummary | None
    open_reports: int | None
    alerts: AlertStatus | None

    @property
    def without_time_zone(self) -> list[ConventionSummary]:
        """Return the Active conventions that need a time zone."""
        return [row for row in self.conventions or [] if not row.time_zone]

    @property
    def needs_attention(self) -> bool:
        """Return whether an operator has something to act on."""
        return bool(self.open_reports or self.without_time_zone or self.alert_problem)

    @property
    def alert_problem(self) -> str | None:
        """Return why players miss alerts, if the user can see it."""
        return None if self.alerts is None else self.alerts.problem


def build_overview(user: User) -> Overview:
    """Compute the overview for one staff user on each page load."""
    return Overview(
        conventions=_active_conventions(user)
        if user.has_perm(VIEW_CONVENTION)
        else None,
        show_enrolled=user.has_perm(VIEW_ENROLLMENT),
        show_activations=user.has_perm(VIEW_ACTIVATION),
        show_pending=user.has_perm(VIEW_REQUEST),
        enabled_profiles=(
            PlayerProfile.objects.filter(is_enabled=True).count()
            if user.has_perm(VIEW_PROFILE)
            else None
        ),
        enabled_fursuits=(
            Fursuit.objects.filter(is_enabled=True).count()
            if user.has_perm(VIEW_FURSUIT)
            else None
        ),
        cleanup=(
            CleanupSummary(
                run=CleanupRun.objects.order_by("-started_at", "-pk").first()
            )
            if user.has_perm(VIEW_CLEANUP_RUN)
            else None
        ),
        open_reports=(
            Report.objects.filter(status=ReportStatus.OPEN).count()
            if user.has_perm(VIEW_REPORT)
            else None
        ),
        alerts=read_alert_status() if user.has_perm(VIEW_FLAG) else None,
    )


def _active_conventions(user: User) -> list[ConventionSummary]:
    conventions = list(
        Convention.objects.filter(status=ConventionStatus.ACTIVE).order_by(
            "start_date", "name", "pk"
        )
    )
    ids = [convention.pk for convention in conventions]
    # Every enrollment row counts. ``is_active`` marks the player's selected
    # convention, and removing an enrollment deletes its row.
    enrolled = (
        _counts(ConventionEnrollment.objects.filter(convention_id__in=ids))
        if user.has_perm(VIEW_ENROLLMENT)
        else None
    )
    activations = (
        _counts(FursuitActivation.objects.filter(convention_id__in=ids, is_active=True))
        if user.has_perm(VIEW_ACTIVATION)
        else None
    )
    pending = None
    if user.has_perm(VIEW_REQUEST):
        # Rows past the deadline are hidden from players, so they never count.
        pending = _counts(
            CatchRequest.objects.filter(
                convention_id__in=ids,
                state=CatchRequestState.PENDING,
                convention__review_deadline_at__gt=database_now(),
            )
        )
    return [
        ConventionSummary(
            id=convention.pk,
            name=convention.name,
            start_date=convention.start_date,
            end_date=convention.end_date,
            time_zone=convention.time_zone,
            enrolled_players=None
            if enrolled is None
            else enrolled.get(convention.pk, 0),
            active_activations=(
                None if activations is None else activations.get(convention.pk, 0)
            ),
            pending_requests=None if pending is None else pending.get(convention.pk, 0),
        )
        for convention in conventions
    ]


def _counts(
    rows: QuerySet[ConventionEnrollment]
    | QuerySet[FursuitActivation]
    | QuerySet[CatchRequest],
) -> dict[int, int]:
    """Count rows per convention in one grouped query."""
    return {
        convention_id: count
        for convention_id, count in rows.order_by()
        .values("convention_id")
        .annotate(rows=Count("pk"))
        .values_list("convention_id", "rows")
    }
