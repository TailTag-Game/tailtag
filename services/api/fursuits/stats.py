"""How often players caught each suit, for its owner only (#647).

The numbers cover every convention. One statement reads all suits, so the cost
does not grow by one statement for each suit (#499).
"""

from __future__ import annotations

import datetime
from dataclasses import dataclass

from django.db.models import (
    Count,
    DateTimeField,
    IntegerField,
    Max,
    OuterRef,
    Subquery,
)
from django.db.models.functions import Coalesce

from accounts.models import User
from catches.models import Catch
from conventions.models import FursuitCatchSession
from fursuits.models import Fursuit

_COUNT: IntegerField[int, int] = IntegerField()
_TIME: DateTimeField[datetime.datetime, datetime.datetime] = DateTimeField()


@dataclass(frozen=True)
class FursuitStats:
    """The numbers of one suit. They name no catch and no catcher."""

    fursuit_id: int
    catch_count: int
    session_count: int
    last_session_started_at: datetime.datetime | None


def owner_fursuit_stats(owner: User) -> list[FursuitStats]:
    """Return one row for each suit of *owner*, in ascending suit ID.

    Separate subqueries keep the two counts from multiplying each other.
    """
    catches = (
        Catch.objects.filter(fursuit_id=OuterRef("pk"))
        .order_by()
        .values("fursuit_id")
        .annotate(total=Count("pk"))
        .values("total")
    )
    sessions = (
        FursuitCatchSession.objects.filter(activation__fursuit_id=OuterRef("pk"))
        .order_by()
        .values("activation__fursuit_id")
    )
    rows = (
        Fursuit.objects.filter(owner=owner)
        .order_by("id")
        .annotate(
            catch_count=Coalesce(Subquery(catches, output_field=_COUNT), 0),
            session_count=Coalesce(
                Subquery(
                    sessions.annotate(total=Count("pk")).values("total"),
                    output_field=_COUNT,
                ),
                0,
            ),
            last_session_started_at=Subquery(
                sessions.annotate(last=Max("started_at")).values("last"),
                output_field=_TIME,
            ),
        )
        .values_list("pk", "catch_count", "session_count", "last_session_started_at")
    )
    return [FursuitStats(*row) for row in rows]
