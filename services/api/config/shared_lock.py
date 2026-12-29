"""Shared row locks (``FOR SHARE``) for rows that a transaction only reads (#662).

Many transactions can hold a shared lock on one row together. It still stops
every update, delete, and ``select_for_update`` of that row until they end.

Never write a row, or take a stronger lock on it, in the transaction that holds
its shared lock. Two transactions that both do so wait for each other.

Django has no option for ``FOR SHARE``. The helper lets Django build the whole
statement for ``FOR NO KEY UPDATE``, with its transaction check, and changes only
the lock clause. Values stay parameters.
"""

from __future__ import annotations

from typing import Any, override

from django.db import connections
from django.db.backends.base.base import BaseDatabaseWrapper
from django.db.backends.postgresql.compiler import SQLCompiler
from django.db.models import Model, QuerySet
from django.db.models.sql import Query

_DJANGO_CLAUSE = " FOR NO KEY UPDATE OF "
_SHARED_CLAUSE = " FOR SHARE OF "


class _SharedLockCompiler(SQLCompiler):
    @override
    def as_sql(
        self, with_limits: bool = True, with_col_aliases: bool = False
    ) -> tuple[str, Any]:
        sql, params = super().as_sql(with_limits, with_col_aliases)
        # Django puts the lock clause last.
        statement, clause, tables = sql.rpartition(_DJANGO_CLAUSE)
        if not clause:
            raise RuntimeError("Django built no lock clause for a shared lock.")
        return statement + _SHARED_CLAUSE + tables, params


class _SharedLockQuery(Query):
    @override
    def get_compiler(
        self,
        using: str | None = None,
        connection: BaseDatabaseWrapper | None = None,
        elide_empty: bool = True,
    ) -> SQLCompiler:
        if connection is None:
            if using is None:
                raise ValueError("Need either using or connection")
            connection = connections[using]
        return _SharedLockCompiler(self, connection, using, elide_empty)


def shared_lock[M: Model](queryset: QuerySet[M]) -> QuerySet[M]:
    """Return *queryset* with a shared lock on its own rows, not on joined rows."""
    locked = queryset.select_for_update(of=("self",), no_key=True)
    locked.query = locked.query.chain(klass=_SharedLockQuery)
    return locked
