"""Acceptance contract for durable, privacy-safe operator audit evidence."""

from __future__ import annotations

import uuid
from collections.abc import Callable
from typing import Any, Protocol, cast

import pytest
from django.contrib.auth.models import Permission
from django.contrib.contenttypes.models import ContentType
from django.core.exceptions import PermissionDenied
from django.db import IntegrityError, models, transaction
from django.http import Http404, HttpResponse
from django.test import Client, RequestFactory
from django.urls import reverse

from accounts.models import User
from operator_audit.admin_actions import (
    execute_bound_operator_transition,
    run_sensitive_admin_attempt,
)
from operator_audit.models import (
    OperatorAction,
    OperatorActorClass,
    OperatorAuditEvent,
    OperatorAuditOutcome,
    OperatorTargetType,
)
from operator_audit.services import OperatorTransition
from profiles.models import PlayerProfile
from profiles.services import set_profile_enabled
from tests.authentication_support import create_test_user
from tests.fursuit_activation_test_support import (
    create_activation_row,
    create_activation_scenario,
)
from tests.fursuit_catch_session_test_support import create_catch_session

PROFILE_PERMISSION = "profiles.set_profile_enabled"


class ExpectedDomainRejection(Exception):
    """Model a known domain rejection that must leave no partial transition."""


class _PermissionRelation(Protocol):
    """The only dynamic M2M manager capability this test module requires."""

    def add(self, *permissions: Permission) -> None: ...


def _request(user: User, method: str = "post") -> Any:
    """Build one authenticated request at the public coordinator boundary."""
    factory = RequestFactory()
    request = getattr(factory, method)("/admin/profiles/playerprofile/1/change/")
    request.user = user
    return request


def _operator() -> User:
    """Create the normal non-superuser operator path with its one authority."""
    user = create_test_user()
    user.is_staff = True
    user.save(update_fields={"is_staff"})
    cast(
        _PermissionRelation,
        user.user_permissions,  # pyright: ignore[reportUnknownMemberType]
    ).add(
        Permission.objects.get(
            content_type__app_label="profiles", codename="set_profile_enabled"
        )
    )
    return user


def _profile() -> PlayerProfile:
    return PlayerProfile.objects.create(user=create_test_user())


def _run(
    request: Any,
    profile: PlayerProfile,
    handler: Callable[[], HttpResponse],
    *,
    rejected_exceptions: tuple[type[Exception], ...] = (),
) -> HttpResponse:
    return run_sensitive_admin_attempt(
        request,
        permission=PROFILE_PERMISSION,
        action=OperatorAction.SET_PROFILE_ENABLED,
        target_type=OperatorTargetType.PLAYER_PROFILE,
        target_id=profile.pk,
        handler=handler,
        rejected_exceptions=rejected_exceptions,
    )


def _event_values() -> list[dict[str, object]]:
    return list(
        OperatorAuditEvent.objects.order_by("occurred_at").values(
            "action",
            "actor_id",
            "actor_class",
            "affected_record_type",
            "affected_record_id",
            "outcome",
        )
    )


def _permission_details(permission: Permission) -> tuple[str, str, str]:
    """Project Django's dynamically typed Permission relation to its public values."""
    content_type = cast(
        ContentType,
        permission.content_type,  # pyright: ignore[reportUnknownMemberType]
    )
    return (
        cast(str, content_type.app_label),  # pyright: ignore[reportUnknownMemberType]
        cast(str, permission.codename),  # pyright: ignore[reportUnknownMemberType]
        cast(str, permission.name),  # pyright: ignore[reportUnknownMemberType]
    )


def _operator_with_sensitive_permission(permission: str) -> User:
    """Create the normal non-superuser path for one sensitive admin operation."""
    app_label, codename = permission.split(".", maxsplit=1)
    operator = create_test_user()
    operator.is_staff = True
    operator.save(update_fields={"is_staff"})
    cast(
        _PermissionRelation,
        operator.user_permissions,  # pyright: ignore[reportUnknownMemberType]
    ).add(
        Permission.objects.get(
            content_type__app_label=app_label,
            codename=codename,
        )
    )
    return operator


@pytest.mark.django_db
@pytest.mark.parametrize(
    ("view_name", "permission", "post_data"),
    (
        ("admin:catches_catch_delete", "catches.delete_catch", {"post": "yes"}),
        (
            "admin:conventions_convention_change",
            "conventions.set_convention_playability",
            {"status": "active", "_save": "Save"},
        ),
        (
            "admin:conventions_conventionenrollment_delete",
            "conventions.remove_convention_enrollment",
            {"post": "yes"},
        ),
        (
            "admin:conventions_fursuitactivation_change",
            "conventions.deactivate_fursuit_activation",
            {"is_active": ""},
        ),
        (
            "admin:conventions_fursuitcatchcredential_change",
            "conventions.revoke_catch_credential",
            {"revoke": "on"},
        ),
        (
            "admin:conventions_fursuitcatchsession_change",
            "conventions.terminate_catch_session",
            {"terminate": "on"},
        ),
        (
            "admin:profiles_playerprofile_change",
            "profiles.set_profile_enabled",
            {"is_enabled": "on"},
        ),
        (
            "admin:fursuits_fursuit_change",
            "fursuits.set_fursuit_enabled",
            {"is_enabled": "on"},
        ),
    ),
    ids=(
        "catch-delete",
        "convention-change",
        "enrollment-delete",
        "activation-change",
        "credential-change",
        "session-change",
        "profile-change",
        "fursuit-change",
    ),
)
@pytest.mark.parametrize(
    "object_id",
    (
        "not-a-record-id",
        "-1",
        "+1",
        "١",
        "9223372036854775808",
    ),
    ids=("nonnumeric", "negative", "plus-signed", "non-ascii", "int64-overflow"),
)
def test_malformed_sensitive_admin_object_id_is_not_an_audited_attempt(
    view_name: str,
    permission: str,
    post_data: dict[str, str],
    object_id: str,
) -> None:
    """AC-4/6: malformed IDs never reach the sensitive boundary or mutate a session."""
    operator = _operator_with_sensitive_permission(permission)
    assert cast(bool, operator.is_superuser) is False  # pyright: ignore[reportUnknownMemberType]
    client = Client(raise_request_exception=False)
    client.force_login(operator)
    session_before = dict(client.session.items())

    response = client.post(
        reverse(view_name, args=(object_id,)),
        post_data,
    )

    assert response.status_code == 404
    assert OperatorAuditEvent.objects.count() == 0
    assert dict(client.session.items()) == session_before


@pytest.mark.django_db
def test_audit_schema_is_closed_and_uses_server_generated_identity_and_time() -> None:
    """AC-6/10: audit evidence is a minimal durable record, not a request dump."""
    operator = _operator()
    profile = _profile()

    event = OperatorAuditEvent.objects.create(
        action=OperatorAction.SET_PROFILE_ENABLED,
        actor=operator,
        actor_class=OperatorActorClass.OPERATOR,
        affected_record_type=OperatorTargetType.PLAYER_PROFILE,
        affected_record_id=profile.pk,
        outcome=OperatorAuditOutcome.SUCCEEDED,
    )

    assert isinstance(event.pk, uuid.UUID) and event.pk.version == 4
    assert event.occurred_at is not None
    assert {field.name for field in OperatorAuditEvent._meta.fields} == {
        "id",
        "action",
        "actor",
        "actor_class",
        "affected_record_type",
        "affected_record_id",
        "outcome",
        "occurred_at",
    }
    id_field = OperatorAuditEvent._meta.get_field("id")
    assert isinstance(id_field, models.UUIDField)
    assert (
        cast(Callable[[], uuid.UUID], id_field.default)  # pyright: ignore[reportUnknownMemberType]
        is uuid.uuid4
        and id_field.editable is False
    )
    action_field = OperatorAuditEvent._meta.get_field("action")
    actor_class_field = OperatorAuditEvent._meta.get_field("actor_class")
    target_type_field = OperatorAuditEvent._meta.get_field("affected_record_type")
    outcome_field = OperatorAuditEvent._meta.get_field("outcome")
    for field, choices in (
        (action_field, OperatorAction.choices),
        (actor_class_field, OperatorActorClass.choices),
        (target_type_field, OperatorTargetType.choices),
        (outcome_field, OperatorAuditOutcome.choices),
    ):
        assert isinstance(field, models.CharField)
        assert field.choices is not None
        assert tuple(field.choices) == tuple(choices)
    assert isinstance(
        OperatorAuditEvent._meta.get_field("affected_record_id"),
        models.PositiveBigIntegerField,
    )
    occurred_at_field = OperatorAuditEvent._meta.get_field("occurred_at")
    assert isinstance(occurred_at_field, models.DateTimeField)
    assert occurred_at_field.auto_now_add is True  # pyright: ignore[reportUnknownMemberType]
    actor_field = OperatorAuditEvent._meta.get_field("actor")
    assert isinstance(actor_field, models.ForeignKey)
    assert actor_field.remote_field.on_delete is models.PROTECT  # pyright: ignore[reportUnknownMemberType, reportOptionalMemberAccess, reportAttributeAccessIssue]


@pytest.mark.django_db
def test_database_rejects_a_negative_affected_record_id() -> None:
    """AC-6: the planned positive database identifier field rejects negative IDs."""
    with pytest.raises(IntegrityError), transaction.atomic():
        OperatorAuditEvent.objects.create(
            action=OperatorAction.SET_PROFILE_ENABLED,
            actor=create_test_user(),
            actor_class=OperatorActorClass.OPERATOR,
            affected_record_type=OperatorTargetType.PLAYER_PROFILE,
            affected_record_id=-1,
            outcome=OperatorAuditOutcome.SUCCEEDED,
        )
    assert OperatorAuditEvent.objects.count() == 0


@pytest.mark.django_db
def test_audit_enums_are_the_closed_sensitive_action_and_target_vocabulary() -> None:
    """AC-6: future request text cannot expand audit action or target vocabulary."""
    assert tuple(OperatorAction.values) == (
        "remove_catch",
        "revoke_catch_credential",
        "terminate_catch_session",
        "deactivate_fursuit_activation",
        "remove_convention_enrollment",
        "set_profile_enabled",
        "set_fursuit_enabled",
        "set_convention_playability",
        "revoke_fursuit_tag",
        "invalidate_catch_request",
        "set_feature_flag",
        "close_report",
    )
    assert tuple(OperatorTargetType.values) == (
        "catches.catch",
        "conventions.fursuitcatchcredential",
        "conventions.fursuitcatchsession",
        "conventions.fursuitactivation",
        "conventions.conventionenrollment",
        "profiles.playerprofile",
        "fursuits.fursuit",
        "conventions.convention",
        "fursuits.fursuittag",
        "catches.catchrequest",
        "feature_flags.featureflag",
        "reports.report",
    )
    assert tuple(OperatorActorClass.values) == (
        "operator",
        "emergency_superuser",
        "unauthorized_actor",
    )
    assert tuple(OperatorAuditOutcome.values) == (
        "succeeded",
        "denied",
        "rejected",
        "failed",
    )


@pytest.mark.django_db
@pytest.mark.parametrize(
    ("actor_class", "outcome"),
    (
        (OperatorActorClass.UNAUTHORIZED_ACTOR, OperatorAuditOutcome.SUCCEEDED),
        (OperatorActorClass.UNAUTHORIZED_ACTOR, OperatorAuditOutcome.REJECTED),
        (OperatorActorClass.UNAUTHORIZED_ACTOR, OperatorAuditOutcome.FAILED),
        (OperatorActorClass.OPERATOR, OperatorAuditOutcome.DENIED),
        (OperatorActorClass.EMERGENCY_SUPERUSER, OperatorAuditOutcome.DENIED),
    ),
)
def test_database_rejects_invalid_actor_and_outcome_pairings(
    actor_class: OperatorActorClass, outcome: OperatorAuditOutcome
) -> None:
    """AC-4/6: a denied attempt can never be persisted as operator activity."""
    with pytest.raises(IntegrityError), transaction.atomic():
        OperatorAuditEvent.objects.create(
            action=OperatorAction.SET_PROFILE_ENABLED,
            actor=create_test_user(),
            actor_class=actor_class,
            affected_record_type=OperatorTargetType.PLAYER_PROFILE,
            affected_record_id=1,
            outcome=outcome,
        )
    assert OperatorAuditEvent.objects.count() == 0


@pytest.mark.django_db
def test_only_the_seven_sensitive_permissions_and_catch_delete_permission_exist() -> (
    None
):
    """AC-4: the audit foundation creates the exact operation authorities it records."""
    expected = {
        (
            "conventions",
            "revoke_catch_credential",
            "Can revoke a current catch credential",
        ),
        (
            "conventions",
            "terminate_catch_session",
            "Can terminate an active catch session",
        ),
        (
            "conventions",
            "deactivate_fursuit_activation",
            "Can deactivate a fursuit activation",
        ),
        (
            "conventions",
            "remove_convention_enrollment",
            "Can remove a convention enrollment",
        ),
        (
            "conventions",
            "set_convention_playability",
            "Can change Convention playability",
        ),
        ("profiles", "set_profile_enabled", "Can set player profile enabled state"),
        ("fursuits", "set_fursuit_enabled", "Can set fursuit enabled state"),
        ("catches", "delete_catch", "Can delete catch"),
    }
    codenames = {codename for _, codename, _ in expected}
    permissions = Permission.objects.filter(codename__in=codenames).select_related(
        "content_type"
    )

    assert {_permission_details(permission) for permission in permissions} == expected


@pytest.mark.django_db
def test_audit_evidence_survives_deletion_of_its_domain_target() -> None:
    """AC-7/10: audit keeps one top-level intent without target-FK reset coupling."""
    operator = _operator()
    profile = _profile()
    event = OperatorAuditEvent.objects.create(
        action=OperatorAction.SET_PROFILE_ENABLED,
        actor=operator,
        actor_class=OperatorActorClass.OPERATOR,
        affected_record_type=OperatorTargetType.PLAYER_PROFILE,
        affected_record_id=profile.pk,
        outcome=OperatorAuditOutcome.SUCCEEDED,
    )
    profile_id = profile.pk

    profile.delete()

    persisted = OperatorAuditEvent.objects.get(pk=event.pk)
    assert persisted.affected_record_type == OperatorTargetType.PLAYER_PROFILE
    assert persisted.affected_record_id == profile_id
    assert persisted.actor.pk == operator.pk


@pytest.mark.django_db(transaction=True)
@pytest.mark.parametrize(
    ("user_factory", "expected_actor_class"),
    (
        (_operator, OperatorActorClass.OPERATOR),
        (
            lambda: User.objects.create_superuser(
                "emergency-superuser", password="safe-local-admin-password"
            ),
            OperatorActorClass.EMERGENCY_SUPERUSER,
        ),
    ),
)
def test_authorized_paths_commit_one_success_event_with_the_correct_actor_class(
    user_factory: Callable[[], User], expected_actor_class: OperatorActorClass
) -> None:
    """AC-4/5/7: normal operators and bypassing superusers retain distinct evidence."""
    user = user_factory()
    profile = _profile()
    committed: list[str] = []

    def operation() -> OperatorTransition[None]:
        profile.is_enabled = False
        profile.save(update_fields={"is_enabled"})
        transaction.on_commit(lambda: committed.append("domain-and-audit"))
        return OperatorTransition(value=None, changed=True)

    # The transition must be bound to this exact request, not a lookalike request.
    request = _request(user)

    def bound_handler() -> HttpResponse:
        execute_bound_operator_transition(request, operation)
        return HttpResponse(status=204)

    response = _run(request, profile, bound_handler)
    profile.refresh_from_db()

    assert response.status_code == 204
    assert profile.is_enabled is False
    assert committed == ["domain-and-audit"]
    assert _event_values() == [
        {
            "action": OperatorAction.SET_PROFILE_ENABLED,
            "actor_id": user.pk,
            "actor_class": expected_actor_class,
            "affected_record_type": OperatorTargetType.PLAYER_PROFILE,
            "affected_record_id": profile.pk,
            "outcome": OperatorAuditOutcome.SUCCEEDED,
        }
    ]


@pytest.mark.django_db(transaction=True)
def test_missing_permission_records_denied_before_calling_the_domain_handler() -> None:
    """AC-4: staff without this operation authority is an unauthorized actor."""
    unauthorized_staff = create_test_user()
    unauthorized_staff.is_staff = True
    unauthorized_staff.save(update_fields={"is_staff"})
    profile = _profile()

    def handler() -> HttpResponse:
        pytest.fail("denied mutations must not invoke their domain handler")

    with pytest.raises(PermissionDenied):
        _run(_request(unauthorized_staff), profile, handler)

    assert _event_values() == [
        {
            "action": OperatorAction.SET_PROFILE_ENABLED,
            "actor_id": unauthorized_staff.pk,
            "actor_class": OperatorActorClass.UNAUTHORIZED_ACTOR,
            "affected_record_type": OperatorTargetType.PLAYER_PROFILE,
            "affected_record_id": profile.pk,
            "outcome": OperatorAuditOutcome.DENIED,
        }
    ]


@pytest.mark.django_db(transaction=True)
def test_forged_request_user_flags_cannot_escalate_a_persisted_ordinary_actor() -> None:
    """AC-1/4: coordinator authority comes from the persisted actor, not request flags."""
    ordinary_user = create_test_user()
    profile = _profile()
    forged_user = User(
        pk=ordinary_user.pk,
        clerk_user_id=ordinary_user.clerk_user_id,
        is_staff=True,
        is_superuser=True,
    )

    def handler() -> HttpResponse:
        pytest.fail("a forged request user must not reach the sensitive handler")

    with pytest.raises(PermissionDenied):
        _run(_request(forged_user), profile, handler)

    assert _event_values() == [
        {
            "action": OperatorAction.SET_PROFILE_ENABLED,
            "actor_id": ordinary_user.pk,
            "actor_class": OperatorActorClass.UNAUTHORIZED_ACTOR,
            "affected_record_type": OperatorTargetType.PLAYER_PROFILE,
            "affected_record_id": profile.pk,
            "outcome": OperatorAuditOutcome.DENIED,
        }
    ]


@pytest.mark.django_db(transaction=True)
def test_generic_profile_change_permission_cannot_substitute_for_sensitive_authority() -> (
    None
):
    """AC-1: generic change permission must not grant profile enablement control."""
    staff_with_generic_change = create_test_user()
    staff_with_generic_change.is_staff = True
    staff_with_generic_change.save(update_fields={"is_staff"})
    cast(
        _PermissionRelation,
        staff_with_generic_change.user_permissions,  # pyright: ignore[reportUnknownMemberType]
    ).add(
        Permission.objects.get(
            content_type__app_label="profiles", codename="change_playerprofile"
        )
    )
    profile = _profile()

    def handler() -> HttpResponse:
        pytest.fail("generic profile change permission must not reach the handler")

    with pytest.raises(PermissionDenied):
        _run(_request(staff_with_generic_change), profile, handler)

    assert _event_values() == [
        {
            "action": OperatorAction.SET_PROFILE_ENABLED,
            "actor_id": staff_with_generic_change.pk,
            "actor_class": OperatorActorClass.UNAUTHORIZED_ACTOR,
            "affected_record_type": OperatorTargetType.PLAYER_PROFILE,
            "affected_record_id": profile.pk,
            "outcome": OperatorAuditOutcome.DENIED,
        }
    ]


@pytest.mark.django_db(transaction=True)
def test_nested_attempt_is_rejected_atomically_and_request_binding_is_reusable() -> (
    None
):
    """AC-4/5: nested coordinators cannot corrupt the outer request's audit unit."""
    operator = _operator()
    profile = _profile()
    request = _request(operator)

    def outer_operation() -> OperatorTransition[None]:
        profile.is_enabled = False
        profile.save(update_fields={"is_enabled"})
        return OperatorTransition(value=None, changed=True)

    def inner_handler() -> HttpResponse:
        pytest.fail("a nested coordinator must reject before invoking its handler")

    def outer_handler() -> HttpResponse:
        execute_bound_operator_transition(request, outer_operation)
        return _run(request, profile, inner_handler)

    with pytest.raises(PermissionDenied):
        _run(request, profile, outer_handler)

    profile.refresh_from_db()
    assert profile.is_enabled is True
    assert _event_values() == [
        {
            "action": OperatorAction.SET_PROFILE_ENABLED,
            "actor_id": operator.pk,
            "actor_class": OperatorActorClass.OPERATOR,
            "affected_record_type": OperatorTargetType.PLAYER_PROFILE,
            "affected_record_id": profile.pk,
            "outcome": OperatorAuditOutcome.REJECTED,
        }
    ]

    def fresh_operation() -> OperatorTransition[None]:
        profile.is_enabled = False
        profile.save(update_fields={"is_enabled"})
        return OperatorTransition(value=None, changed=True)

    def fresh_handler() -> HttpResponse:
        execute_bound_operator_transition(request, fresh_operation)
        return HttpResponse(status=204)

    assert _run(request, profile, fresh_handler).status_code == 204
    profile.refresh_from_db()
    assert profile.is_enabled is False
    assert [event["outcome"] for event in _event_values()] == [
        OperatorAuditOutcome.REJECTED,
        OperatorAuditOutcome.SUCCEEDED,
    ]


@pytest.mark.django_db(transaction=True)
def test_changed_false_rolls_back_and_records_rejected() -> None:
    """AC-4/5: a no-op must not become a success audit event."""
    operator = _operator()
    profile = _profile()

    def handler() -> HttpResponse:
        execute_bound_operator_transition(
            request,
            lambda: OperatorTransition(value=None, changed=False),
        )
        pytest.fail("a changed=False transition must not return normally")

    request = _request(operator)
    with pytest.raises(PermissionDenied):
        _run(request, profile, handler)

    assert profile.is_enabled is True
    assert _event_values()[0]["outcome"] == OperatorAuditOutcome.REJECTED
    assert OperatorAuditEvent.objects.count() == 1


@pytest.mark.django_db(transaction=True)
def test_form_response_without_a_bound_transition_records_rejected() -> None:
    """AC-4: invalid form handling cannot silently omit a submitted attempt."""
    operator = _operator()
    profile = _profile()

    with pytest.raises(PermissionDenied):
        _run(
            _request(operator),
            profile,
            lambda: HttpResponse("invalid form", status=200),
        )

    assert _event_values()[0]["outcome"] == OperatorAuditOutcome.REJECTED
    assert OperatorAuditEvent.objects.count() == 1


@pytest.mark.django_db(transaction=True)
def test_unexpected_exception_after_state_write_rolls_back_and_records_only_failed() -> (
    None
):
    """AC-4/5: a post-success handler failure rolls back its state and success row."""
    operator = _operator()
    profile = _profile()
    committed: list[str] = []
    request = _request(operator)

    def operation() -> OperatorTransition[None]:
        profile.is_enabled = False
        profile.save(update_fields={"is_enabled"})
        transaction.on_commit(lambda: committed.append("must-not-commit"))
        return OperatorTransition(value=None, changed=True)

    def handler() -> HttpResponse:
        execute_bound_operator_transition(request, operation)
        assert (
            OperatorAuditEvent.objects.filter(
                outcome=OperatorAuditOutcome.SUCCEEDED
            ).count()
            == 1
        )
        raise RuntimeError("simulated post-success handler failure")

    with pytest.raises(RuntimeError, match="simulated post-success handler failure"):
        _run(request, profile, handler)

    profile.refresh_from_db()
    assert profile.is_enabled is True
    assert committed == []
    assert _event_values()[0]["outcome"] == OperatorAuditOutcome.FAILED
    assert OperatorAuditEvent.objects.count() == 1


@pytest.mark.django_db(transaction=True)
def test_known_domain_rejection_rolls_back_state_and_records_rejected() -> None:
    """AC-4/5: the frozen rejected_exceptions seam is sanitized and atomic."""
    operator = _operator()
    profile = _profile()
    committed: list[str] = []
    request = _request(operator)

    def operation() -> OperatorTransition[None]:
        profile.is_enabled = False
        profile.save(update_fields={"is_enabled"})
        transaction.on_commit(lambda: committed.append("must-not-commit"))
        raise ExpectedDomainRejection("untrusted domain detail")

    def handler() -> HttpResponse:
        execute_bound_operator_transition(request, operation)
        return HttpResponse(status=204)

    with pytest.raises(PermissionDenied) as captured:
        _run(
            request,
            profile,
            handler,
            rejected_exceptions=(ExpectedDomainRejection,),
        )

    profile.refresh_from_db()
    assert profile.is_enabled is True
    assert committed == []
    assert "untrusted domain detail" not in str(captured.value)
    assert _event_values()[0]["outcome"] == OperatorAuditOutcome.REJECTED
    assert OperatorAuditEvent.objects.count() == 1


@pytest.mark.django_db(transaction=True)
def test_missing_target_http404_is_a_rejected_authorized_attempt() -> None:
    """AC-4: an authorized POST for a gone target is rejection, never a failure."""
    operator = _operator()
    profile = _profile()

    def missing_target() -> HttpResponse:
        raise Http404("target no longer exists")

    with pytest.raises(PermissionDenied) as captured:
        _run(_request(operator), profile, missing_target)

    assert "target no longer exists" not in str(captured.value)
    assert _event_values() == [
        {
            "action": OperatorAction.SET_PROFILE_ENABLED,
            "actor_id": operator.pk,
            "actor_class": OperatorActorClass.OPERATOR,
            "affected_record_type": OperatorTargetType.PLAYER_PROFILE,
            "affected_record_id": profile.pk,
            "outcome": OperatorAuditOutcome.REJECTED,
        }
    ]


@pytest.mark.django_db(transaction=True)
def test_profile_disable_cascade_writes_one_top_level_operator_event() -> None:
    """AC-7: one profile-disable intent retains its session cascade without child events."""
    operator = _operator()
    scenario = create_activation_scenario(clerk_user_id="audit-cascade-owner")
    activation = create_activation_row(
        fursuit=scenario.fursuit,
        convention=scenario.convention,
        active=True,
    )
    session = create_catch_session(activation=activation)
    request = _request(operator)

    def operation() -> OperatorTransition[None]:
        set_profile_enabled(profile_id=scenario.profile.pk, is_enabled=False)
        return OperatorTransition(value=None, changed=True)

    def handler() -> HttpResponse:
        execute_bound_operator_transition(request, operation)
        return HttpResponse(status=204)

    assert _run(request, scenario.profile, handler).status_code == 204
    scenario.profile.refresh_from_db()
    session.refresh_from_db()

    assert scenario.profile.is_enabled is False
    assert session.ended_at is not None and session.end_reason == "eligibility_lost"
    assert _event_values() == [
        {
            "action": OperatorAction.SET_PROFILE_ENABLED,
            "actor_id": operator.pk,
            "actor_class": OperatorActorClass.OPERATOR,
            "affected_record_type": OperatorTargetType.PLAYER_PROFILE,
            "affected_record_id": scenario.profile.pk,
            "outcome": OperatorAuditOutcome.SUCCEEDED,
        }
    ]


@pytest.mark.django_db(transaction=True)
def test_get_never_creates_an_operator_audit_event() -> None:
    """AC-4: a coordinator accidentally reached by a browse request emits no evidence."""
    operator = _operator()
    profile = _profile()

    try:
        _run(_request(operator, "get"), profile, lambda: HttpResponse(status=200))
    except PermissionDenied:
        pass

    assert OperatorAuditEvent.objects.count() == 0


@pytest.mark.django_db(transaction=True)
def test_audit_insert_failure_cannot_commit_the_domain_state(
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    """AC-5: writing audit after separately committed domain work is forbidden."""
    operator = _operator()
    profile = _profile()
    request = _request(operator)

    def audit_insert_fails(*_: object, **__: object) -> None:
        raise IntegrityError("simulated audit persistence failure")

    monkeypatch.setattr(OperatorAuditEvent, "save", audit_insert_fails)

    def operation() -> OperatorTransition[None]:
        profile.is_enabled = False
        profile.save(update_fields={"is_enabled"})
        return OperatorTransition(value=None, changed=True)

    def handler() -> HttpResponse:
        execute_bound_operator_transition(request, operation)
        return HttpResponse(status=204)

    with pytest.raises(IntegrityError, match="simulated audit persistence failure"):
        _run(request, profile, handler)

    profile.refresh_from_db()
    assert profile.is_enabled is True
    assert not OperatorAuditEvent.objects.filter(
        outcome=OperatorAuditOutcome.SUCCEEDED
    ).exists()
