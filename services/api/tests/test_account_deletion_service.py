"""The account deletion purge on real Postgres, with Clerk and storage faked (#555)."""

from __future__ import annotations

import itertools
from collections.abc import Callable
from dataclasses import dataclass
from typing import Any

import pytest
from django.core.files.base import ContentFile
from django.db.models import Q
from django.utils import timezone

from accounts import deletion
from accounts.clerk_users import CLERK_DELETE_MAX_SECONDS, ClerkUserDeletionFailed
from accounts.deleted_identities import record_deleted_subject, subject_digest
from accounts.deletion import (
    IMAGE_DELETE_MAX_SECONDS,
    OUTSIDE_STEPS_SECONDS,
    AccountDeletion,
    AccountDeletionBlocked,
    AccountDeletionResult,
    AccountDeletionUnavailable,
    AccountNotFound,
    delete_account,
)
from accounts.deletion_sweep import sweep_unfinished_deletions
from accounts.models import DeletedClerkIdentity, UnfinishedAccountDeletion, User
from catches.models import Catch, CatchBlock, CatchRequest, CatchRequestState
from conventions.models import (
    ConventionEnrollment,
    FursuitActivation,
    FursuitCatchCredential,
    FursuitCatchSession,
)
from fursuits.models import Fursuit, FursuitTag
from notifications.models import NotificationSettings, Phone
from observability.outcomes import Reason
from operator_audit.models import (
    OperatorActorClass,
    OperatorAuditEvent,
    OperatorAuditOutcome,
    OperatorTargetType,
)
from player_events.models import PlayerEvent, PlayerEventKind
from profiles.models import PlayerProfile
from rehearsal.models import StagingResetIdentity
from tests.account_deletion_test_support import FakeDeleter
from tests.catch_credential_test_support import create_credential
from tests.fursuit_activation_test_support import create_activation_row
from tests.fursuit_catch_session_test_support import create_catch_session
from tests.fursuit_tag_test_support import (
    PREVIEW_PATH,
    PreviewScenario,
    create_player,
    create_preview_scenario,
    create_suit,
    read_payload,
)
from tests.notification_test_support import create_phone
from tests.player_event_test_support import create_event
from tests.profile_test_support import RecordingStorage

AVATAR_KEY = "images/aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.png"
SUIT_KEY = "images/0123456789abcdef0123456789abcdef.png"
OTHER_SUIT_KEY = "images/bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb.png"

# Real commits, so deferred foreign keys are checked as in production.
pytestmark = pytest.mark.django_db(transaction=True)


@pytest.fixture(autouse=True)
def gate_on(settings: Any) -> None:
    settings.CATCH_REQUESTS_ENABLED = True


class FailingDeleteStorage(RecordingStorage):
    def delete(self, name: str) -> None:
        raise OSError("synthetic storage failure")


@dataclass(frozen=True)
class World:
    scenario: PreviewScenario
    deleted: User
    other: User
    third: User
    storage: RecordingStorage
    old_tag_payload: str


def _request(player: User, activation: FursuitActivation, session: object) -> None:
    CatchRequest.objects.create(
        player=player,
        fursuit=activation.fursuit,
        convention=activation.convention,
        activation=activation,
        catch_session=session,
        state=CatchRequestState.PENDING,
        requested_at=timezone.now(),
    )


def _catch(player: User, activation: FursuitActivation, session: object) -> None:
    Catch.objects.create(
        catcher_user=player,
        fursuit=activation.fursuit,
        convention=activation.convention,
        activation=activation,
        catch_session=session,
    )


def _events(catcher: User, activation: FursuitActivation) -> None:
    """A request, an approval, and a session end for one suit (#687)."""
    for kind, player_id in (
        (PlayerEventKind.CATCH_REQUESTED, catcher.pk),
        (PlayerEventKind.CATCH_APPROVED, catcher.pk),
        (PlayerEventKind.SESSION_ENDING, None),
    ):
        create_event(
            kind,
            fursuit=activation.fursuit,
            convention=activation.convention,
            player_id=player_id,
            catch_request_number=None if player_id is None else activation.pk,
        )


def _build_world(storage: RecordingStorage | None = None) -> World:
    """The deleted player and the other player catch, ask, and block both ways.

    A third player's suit and the other player's own rows must survive.
    """
    storage = storage or RecordingStorage()
    scenario = create_preview_scenario("purge")
    deleted, other = scenario.owner, scenario.catcher
    convention = scenario.convention
    PlayerProfile.objects.filter(user=deleted).update(avatar_key=AVATAR_KEY)
    create_credential(activation=scenario.activation)

    other_suit = create_suit(other)
    other_activation = create_activation_row(
        fursuit=other_suit, convention=convention, active=True
    )
    other_session = create_catch_session(activation=other_activation)
    third, _ = create_player("purge_third")
    third_suit = create_suit(third)
    third_activation = create_activation_row(
        fursuit=third_suit, convention=convention, active=True
    )
    third_session = create_catch_session(activation=third_activation)

    _catch(other, scenario.activation, scenario.session)
    _catch(deleted, other_activation, other_session)
    _catch(other, third_activation, third_session)
    _request(other, scenario.activation, scenario.session)
    _request(deleted, other_activation, other_session)
    _request(other, third_activation, third_session)
    now = timezone.now()
    CatchBlock.objects.create(
        player=other, fursuit=scenario.fursuit, convention=convention, created_at=now
    )
    CatchBlock.objects.create(
        player=deleted, fursuit=other_suit, convention=convention, created_at=now
    )

    _events(other, scenario.activation)
    _events(deleted, other_activation)
    _events(other, third_activation)
    for player in (deleted, other):
        create_phone(player, f"phone-of-{player.pk}")
        NotificationSettings.objects.create(player_id=player.pk)

    for key in (AVATAR_KEY, SUIT_KEY, OTHER_SUIT_KEY):
        storage.save(key, ContentFile(b"image"))
    Fursuit.objects.filter(pk=other_suit.pk).update(photo_key=OTHER_SUIT_KEY)
    return World(
        scenario=scenario,
        deleted=deleted,
        other=other,
        third=third,
        storage=storage,
        old_tag_payload=scenario.payload,
    )


def _owned_row_counts(user_id: int) -> dict[str, int]:
    suits = Fursuit.objects.filter(owner_id=user_id)
    return {
        "user": User.objects.filter(pk=user_id).count(),
        "profile": PlayerProfile.objects.filter(user_id=user_id).count(),
        "enrollments": ConventionEnrollment.objects.filter(user_id=user_id).count(),
        "suits": suits.count(),
        "tags": FursuitTag.objects.filter(fursuit__owner_id=user_id).count(),
        "activations": FursuitActivation.objects.filter(
            fursuit__owner_id=user_id
        ).count(),
        "catches": Catch.objects.filter(catcher_user_id=user_id).count()
        + Catch.objects.filter(fursuit__owner_id=user_id).count(),
        "requests": CatchRequest.objects.filter(player_id=user_id).count()
        + CatchRequest.objects.filter(fursuit__owner_id=user_id).count(),
        "blocks": CatchBlock.objects.filter(player_id=user_id).count()
        + CatchBlock.objects.filter(fursuit__owner_id=user_id).count(),
        "events": PlayerEvent.objects.filter(
            Q(recipient_id=user_id)
            | Q(player_id=user_id)
            | Q(fursuit__owner_id=user_id)
        ).count(),
        "phones": Phone.objects.filter(player_id=user_id).count(),
        "settings": NotificationSettings.objects.filter(player_id=user_id).count(),
    }


def test_purge_removes_every_owned_row_and_keeps_other_players_valid() -> None:
    world = _build_world()
    deleter = FakeDeleter()
    other_before = (
        Fursuit.objects.filter(owner=world.other).count(),
        Catch.objects.filter(fursuit__owner=world.third).count(),
        CatchRequest.objects.filter(fursuit__owner=world.third).count(),
        PlayerEvent.objects.filter(fursuit__owner=world.third).count(),
        Phone.objects.filter(player_id=world.other.pk).count(),
        NotificationSettings.objects.filter(player_id=world.other.pk).count(),
    )
    assert other_before[-3:] == (3, 1, 1)
    deleted_id = world.deleted.pk
    handle = PlayerProfile.objects.get(user_id=deleted_id).handle
    assert handle is not None

    # The AC12 check below starts from a live tag.
    assert read_payload(world.deleted, world.scenario.fursuit) == world.old_tag_payload

    result = delete_account(
        world.deleted.clerk_user_id, storage=world.storage, deleter=deleter
    )

    assert result == AccountDeletion(AccountDeletionResult.DELETED)
    assert not UnfinishedAccountDeletion.objects.exists()
    assert set(_owned_row_counts(deleted_id).values()) == {0}
    assert not FursuitCatchCredential.objects.filter(
        activation_id=world.scenario.activation.pk
    ).exists()
    assert not FursuitCatchSession.objects.filter(
        activation_id=world.scenario.activation.pk
    ).exists()
    # AC6, AC8: the other player's catch, request, and block of the deleted
    # suit are gone. Their catch and request of the third suit stay.
    assert Catch.objects.filter(catcher_user=world.other).count() == 1
    assert CatchRequest.objects.filter(player=world.other).count() == 1
    assert not CatchBlock.objects.exists()
    # The other and third players keep everything that never touched the account.
    assert (
        Fursuit.objects.filter(owner=world.other).count(),
        Catch.objects.filter(fursuit__owner=world.third).count(),
        CatchRequest.objects.filter(fursuit__owner=world.third).count(),
        PlayerEvent.objects.filter(fursuit__owner=world.third).count(),
        Phone.objects.filter(player_id=world.other.pk).count(),
        NotificationSettings.objects.filter(player_id=world.other.pk).count(),
    ) == other_before
    assert PlayerProfile.objects.filter(user=world.other).exists()
    assert world.storage.exists(OTHER_SUIT_KEY)
    # AC13: the avatar and suit photo objects are gone.
    assert not world.storage.exists(AVATAR_KEY)
    assert not world.storage.exists(SUIT_KEY)
    # AC15, AC1: one tombstone with no raw ID, and one Clerk call.
    tombstone = DeletedClerkIdentity.objects.get()
    assert tombstone.subject_digest == subject_digest(world.deleted.clerk_user_id)
    assert world.deleted.clerk_user_id not in tombstone.subject_digest
    assert deleter.calls == [world.deleted.clerk_user_id]
    # AC14: someone else can take the handle at once.
    PlayerProfile.objects.filter(user=world.third).update(handle=handle)
    # AC12: the old tag shows no player data.
    response = world.scenario.catcher_client().post(
        PREVIEW_PATH, {"payload": world.old_tag_payload}, format="json"
    )
    assert response.status_code == 404, response.content
    assert response.json()["code"] == "catch_target_unavailable"
    assert handle not in response.content.decode()


def test_a_failed_commit_changes_nothing_outside(
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    """#559 AC12: a late row fails the deferred foreign key check at the commit."""
    world = _build_world()
    deleted_id = world.deleted.pk
    before = _owned_row_counts(deleted_id)
    deleter = FakeDeleter()

    def record_with_late_row(clerk_user_id: str) -> None:
        record_deleted_subject(clerk_user_id)
        ConventionEnrollment.objects.create(
            user_id=deleted_id, convention=world.scenario.convention, is_active=False
        )

    monkeypatch.setattr(deletion, "record_deleted_subject", record_with_late_row)

    with pytest.raises(AccountDeletionUnavailable) as raised:
        delete_account(
            world.deleted.clerk_user_id, storage=world.storage, deleter=deleter
        )

    assert raised.value.reason is Reason.DATABASE_UNAVAILABLE
    assert _owned_row_counts(deleted_id) == before
    assert not DeletedClerkIdentity.objects.exists()
    assert not UnfinishedAccountDeletion.objects.exists()
    assert deleter.calls == []
    assert world.storage.exists(AVATAR_KEY)


@pytest.mark.parametrize(
    ("storage_factory", "deleter_error", "clock", "reason", "clerk_calls", "images"),
    [
        (FailingDeleteStorage, None, None, Reason.STORAGE_UNAVAILABLE, 1, True),
        (
            RecordingStorage,
            ClerkUserDeletionFailed("x"),
            None,
            Reason.CLERK_UNAVAILABLE,
            1,
            False,
        ),
        (RecordingStorage, RuntimeError("x"), None, Reason.OTHER, 1, False),
        # The clock reads are the start, the Clerk step, and each image step.
        (
            RecordingStorage,
            None,
            [0.0, OUTSIDE_STEPS_SECONDS - CLERK_DELETE_MAX_SECONDS + 1],
            Reason.DEADLINE_EXCEEDED,
            0,
            True,
        ),
        (
            RecordingStorage,
            None,
            [0.0, 0.0, OUTSIDE_STEPS_SECONDS - IMAGE_DELETE_MAX_SECONDS + 1],
            Reason.DEADLINE_EXCEEDED,
            1,
            True,
        ),
    ],
    ids=["storage", "clerk", "unexpected", "deadline-clerk", "deadline-images"],
)
def test_an_outside_failure_leaves_an_accepted_deletion_for_the_sweep(
    storage_factory: type[RecordingStorage],
    deleter_error: Exception | None,
    clock: list[float] | None,
    reason: Reason,
    clerk_calls: int,
    images: bool,
) -> None:
    """#559 AC7, AC8, AC18: the rows stay gone, and one failure stops no other step."""
    world = _build_world(storage_factory())
    deleted_id = world.deleted.pk
    subject = world.deleted.clerk_user_id
    deleter = FakeDeleter(error=deleter_error)
    options = {}
    if clock is not None:
        reads = itertools.chain(clock, itertools.repeat(clock[-1]))
        options = {"monotonic": reads.__next__}

    result = delete_account(subject, storage=world.storage, deleter=deleter, **options)

    assert result == AccountDeletion(AccountDeletionResult.UNFINISHED, reason)
    assert set(_owned_row_counts(deleted_id).values()) == {0}
    assert DeletedClerkIdentity.objects.count() == 1
    record = UnfinishedAccountDeletion.objects.get()
    assert record.clerk_user_id == subject
    assert sorted(record.image_keys) == sorted([AVATAR_KEY, SUIT_KEY])
    assert len(deleter.calls) == clerk_calls
    assert world.storage.exists(AVATAR_KEY) is images
    assert subject not in str(record)

    # A later sweep repeats every step, also the ones that already worked.
    sweep_storage = world.storage if not images else _storage_with_images()
    again = sweep_unfinished_deletions(storage=sweep_storage, deleter=FakeDeleter())

    assert (again.finished, again.unfinished) == (1, 0)
    assert not UnfinishedAccountDeletion.objects.exists()
    assert not sweep_storage.exists(AVATAR_KEY)
    assert not sweep_storage.exists(SUIT_KEY)


def _storage_with_images() -> RecordingStorage:
    storage = RecordingStorage()
    for key in (AVATAR_KEY, SUIT_KEY):
        storage.save(key, ContentFile(b"image"))
    return storage


def test_a_worker_killed_after_the_commit_leaves_work_for_the_sweep() -> None:
    """#559 AC1, AC18: SystemExit stands in for the Gunicorn timeout.

    It fires in the first outside step, so the rows are gone only if the
    commit came first.
    """
    world = _build_world()
    subject = world.deleted.clerk_user_id

    with pytest.raises(SystemExit):
        delete_account(
            subject, storage=world.storage, deleter=FakeDeleter(error=SystemExit(1))
        )
    assert not User.objects.filter(clerk_user_id=subject).exists()
    deleter = FakeDeleter()
    result = sweep_unfinished_deletions(storage=world.storage, deleter=deleter)

    assert (result.finished, result.unfinished) == (1, 0)
    assert deleter.calls == [subject]
    assert not world.storage.exists(AVATAR_KEY)


def test_a_repeat_call_finishes_an_unfinished_deletion_and_then_does_nothing() -> None:
    """#559 AC30: the operator command uses this path."""
    world = _build_world()
    subject = world.deleted.clerk_user_id
    delete_account(
        subject,
        storage=world.storage,
        deleter=FakeDeleter(error=ClerkUserDeletionFailed("x")),
    )
    deleter = FakeDeleter()

    results = [
        delete_account(subject, storage=world.storage, deleter=deleter).result
        for _ in range(2)
    ]

    assert results == [
        AccountDeletionResult.DELETED,
        AccountDeletionResult.ALREADY_DELETED,
    ]
    assert deleter.calls == [subject]
    assert not UnfinishedAccountDeletion.objects.exists()


def _make_staff(user: User) -> None:
    User.objects.filter(pk=user.pk).update(is_staff=True)


def _make_audit_actor(user: User) -> None:
    OperatorAuditEvent.objects.create(
        action="set_profile_enabled",
        actor=user,
        actor_class=OperatorActorClass.OPERATOR,
        affected_record_type=OperatorTargetType.PLAYER_PROFILE,
        affected_record_id=1,
        outcome=OperatorAuditOutcome.SUCCEEDED,
    )


def _rehearsal(role: str) -> Callable[[User], None]:
    def link(user: User) -> None:
        stand_in, _ = create_player(f"rehearsal_{role}")
        owner, catcher = (user, stand_in) if role == "owner" else (stand_in, user)
        StagingResetIdentity.objects.create(
            id=1,
            environment_id="00000000-0000-0000-0000-000000000001",
            cluster_identifier="cluster",
            database_name="database",
            owner=owner,
            catcher=catcher,
            media_key=SUIT_KEY,
        )

    return link


@pytest.mark.parametrize(
    "block",
    [_make_staff, _make_audit_actor, _rehearsal("owner"), _rehearsal("catcher")],
    ids=["staff", "audit-actor", "rehearsal-owner", "rehearsal-catcher"],
)
def test_a_blocked_account_changes_nothing(block: Callable[[User], None]) -> None:
    world = _build_world()
    block(world.deleted)
    before = _owned_row_counts(world.deleted.pk)
    deleter = FakeDeleter()

    with pytest.raises(AccountDeletionBlocked):
        delete_account(
            world.deleted.clerk_user_id, storage=world.storage, deleter=deleter
        )

    assert _owned_row_counts(world.deleted.pk) == before
    assert deleter.calls == []
    assert world.storage.exists(AVATAR_KEY)
    assert not UnfinishedAccountDeletion.objects.exists()


@pytest.mark.parametrize("profile", ["disabled", "none"])
def test_disabled_and_unonboarded_players_can_delete(profile: str) -> None:
    """AC19, AC20."""
    if profile == "disabled":
        user, _ = create_player("disabled", enabled=False)
    else:
        user = User.objects.create_user(clerk_user_id="user_no_profile")

    result = delete_account(
        user.clerk_user_id, storage=RecordingStorage(), deleter=FakeDeleter()
    )

    assert result == AccountDeletion(AccountDeletionResult.DELETED)
    assert not User.objects.filter(pk=user.pk).exists()


def test_an_unknown_account_is_not_found_and_a_tombstone_is_already_deleted() -> None:
    with pytest.raises(AccountNotFound):
        delete_account(
            "user_unknown", storage=RecordingStorage(), deleter=FakeDeleter()
        )

    record_deleted_subject("user_gone")
    result = delete_account(
        "user_gone", storage=RecordingStorage(), deleter=FakeDeleter()
    )
    assert result == AccountDeletion(AccountDeletionResult.ALREADY_DELETED)
