"""Clients and readers shared by the operator console page tests (#576)."""

from __future__ import annotations

from typing import Any, Protocol, cast

from django.contrib.auth.models import Permission
from django.contrib.messages import get_messages
from django.http import HttpResponse
from django.test import Client
from django.urls import reverse

from accounts.management.commands.bootstrap_staging_operator import (
    EXPECTED_PERMISSION_NAMES,
)
from accounts.models import User
from operator_audit.models import OperatorAuditEvent
from tests.fursuit_tag_test_support import create_player


class _PermissionManager(Protocol):
    def add(self, *permissions: Permission) -> None: ...


class _UserWithPermissions(Protocol):
    user_permissions: _PermissionManager


def staff_client(*permissions: str) -> Client:
    user, _ = create_player(f"console_staff_{User.objects.count()}")
    user.is_staff = True
    user.save(update_fields=["is_staff"])
    cast(_UserWithPermissions, user).user_permissions.add(
        *[
            Permission.objects.get(
                content_type__app_label=name.split(".")[0],
                codename=name.split(".")[1],
            )
            for name in permissions
        ]
    )
    client = Client()
    client.force_login(User.objects.get(pk=user.pk))
    return client


def managed_client() -> Client:
    return staff_client(*sorted(EXPECTED_PERMISSION_NAMES))


def superuser_client() -> Client:
    client = Client()
    client.force_login(
        User.objects.create_superuser("console_owner", password="safe-local-pw-1")
    )
    return client


def console_url(name: str, *args: object) -> str:
    return reverse(f"admin:console_{name}", args=args)


def html_of(response: Any) -> str:
    return cast(HttpResponse, response).content.decode()


def messages_of(response: Any) -> list[str]:
    return [str(message) for message in get_messages(response.wsgi_request)]


def audit_events() -> list[tuple[str, str, str, str, int]]:
    return list(
        OperatorAuditEvent.objects.order_by("occurred_at", "id").values_list(
            "action",
            "actor_class",
            "outcome",
            "affected_record_type",
            "affected_record_id",
        )
    )
