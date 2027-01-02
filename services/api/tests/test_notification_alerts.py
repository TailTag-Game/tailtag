"""Which alerts go out, when, and with which number (#689).

The criteria are in the refinement of #689. They keep the numbers of #575.
"""

from __future__ import annotations

import dataclasses
import datetime
from typing import Any

import pytest
from django.db import IntegrityError, OperationalError, connection, transaction
from django.test.utils import CaptureQueriesContext
from django.utils import timezone

from catches import request_actions
from catches.catch_requests import submit_catch_request
from catches.models import CatchRequest
from conventions.catch_sessions import terminate_session_as_operator
from conventions.models import Convention
from feature_flags.models import FeatureFlag
from fursuits.models import Fursuit
from notifications import reminders
from notifications.claims import (
    alerts_on_since,
    finish_alert,
    first_recent_event_id,
    waiting_events,
)
from notifications.models import NotificationSettings, Phone, WorkerStatus
from notifications.reminders import create_session_events
from notifications.senders import FakeSender, SendOutcome, SendResult
from player_events.models import PlayerEvent, PlayerEventKind
from profiles.models import PlayerProfile
from tests.fursuit_activation_test_support import create_activation_row
from tests.fursuit_catch_session_test_support import create_catch_session
from tests.fursuit_tag_test_support import (
    PreviewScenario,
    create_preview_scenario,
    create_suit,
)
from tests.notification_test_support import create_phone
from tests.notification_worker_test_support import (
    APPROVED,
    AUTOMATIC,
    REQUESTED,
    SESSION,
    add_event,
    claim,
    end_session_in,
    pass_time,
    results,
    run_round,
    sender_with,
    turn_switch,
)
from tests.observability_test_support import (
    capture_json_stdout,
    identity,
    recorded_outcome_counts,
    sentry_capturing,
)

SIGNAL = "tailtag.notifications.alert"
MINUTE = datetime.timedelta(minutes=1)
KINDS = [REQUESTED, AUTOMATIC, APPROVED, SESSION]

pytestmark = pytest.mark.django_db


@pytest.fixture(autouse=True)
def gate_on(settings: Any) -> None:
    settings.CATCH_REQUESTS_ENABLED = True


@pytest.fixture
def scenario() -> PreviewScenario:
    """A suit owner and a catcher with one phone each, with the switch on."""
    found = create_preview_scenario("alerts")
    create_phone(found.owner, "owner-phone")
    create_phone(found.catcher, "catcher-phone")
    end_session_in(found, 29 * MINUTE)
    turn_switch(on=True, ago=datetime.timedelta(hours=3))
    return found


def _settings(scenario: PreviewScenario, **values: Any) -> None:
    for user in (scenario.owner, scenario.catcher):
        NotificationSettings.objects.create(player_id=user.pk, **values)


def _second_suit(
    scenario: PreviewScenario, left: datetime.timedelta
) -> PreviewScenario:
    """Give the owner one more suit that is out for *left*."""
    fursuit = create_suit(scenario.owner)
    activation = create_activation_row(
        fursuit=fursuit, convention=scenario.convention, active=True
    )
    session = create_catch_session(activation=activation)
    second = dataclasses.replace(
        scenario, fursuit=fursuit, activation=activation, session=session
    )
    end_session_in(second, left)
    return second


# --- Texts, number, and lifetime ------------------------------------------------


@pytest.mark.parametrize(
    ("kind", "title", "one", "two"),
    [
        (
            REQUESTED,
            "Catch requests",
            "1 catch request to review",
            "2 catch requests to review",
        ),
        (
            AUTOMATIC,
            "New catch",
            "Your suit was caught",
            "2 new catches of your suits",
        ),
        (
            APPROVED,
            "Catch approved",
            "Your catch was approved",
            "2 of your catches were approved",
        ),
        (
            SESSION,
            "Out for catching ends soon",
            "Your suit is out for less than 30 more minutes",
            "2 suits are out for less than 30 more minutes",
        ),
    ],
)
def test_each_kind_has_a_fixed_text_with_the_number(
    scenario: PreviewScenario, kind: PlayerEventKind, title: str, one: str, two: str
) -> None:
    """AC25, AC26: the message names its kind, and the second alert has the total."""
    add_event(scenario, kind)
    [first] = run_round()
    pass_time(31)
    add_event(
        _second_suit(scenario, 29 * MINUTE) if kind == SESSION else scenario, kind
    )
    [second] = run_round()

    assert (first.kind, first.title, first.text, first.number) == (kind, title, one, 1)
    assert (second.title, second.text, second.number) == (title, two, 2)
    assert not first.quiet


def test_a_declined_catch_causes_no_alert(scenario: PreviewScenario) -> None:
    """#575 G6: it goes to the inbox only, so the worker leaves it alone."""
    request = submit_catch_request(scenario.catcher, payload=scenario.payload).request
    assert request is not None
    run_round()
    request_actions.decline(scenario.owner, request.pk, block=False)
    pass_time(40)

    assert run_round() == []
    assert results() == ["sent", None]


def test_a_request_alert_shows_every_pending_request_in_an_open_window(
    scenario: PreviewScenario,
) -> None:
    """AC26: older requests count, and those of a closed convention do not."""
    add_event(scenario, REQUESTED, is_read=True, alert_result="sent")
    closed = create_preview_scenario("alerts_closed")
    Fursuit.objects.filter(pk=closed.fursuit.pk).update(owner=scenario.owner)
    add_event(closed, REQUESTED, recipient_id=scenario.owner.pk)
    Convention.objects.filter(pk=closed.convention.pk).update(
        review_deadline_at=timezone.now() - MINUTE
    )
    add_event(scenario, REQUESTED)

    assert [message.number for message in run_round()] == [2]


def test_a_reminder_counts_only_suits_that_are_still_out(
    scenario: PreviewScenario,
) -> None:
    """AC26 (W1): an unread reminder of an ended session does not count."""
    ended = _second_suit(scenario, 20 * MINUTE)
    add_event(ended, SESSION, alert_result="sent")
    terminate_session_as_operator(ended.session.pk)
    ends_first = _second_suit(scenario, 5 * MINUTE)
    add_event(ends_first, SESSION, alert_result="sent")
    add_event(scenario, SESSION)

    [message] = run_round()

    assert message.number == 2
    ends_first.session.refresh_from_db()
    assert message.expires_at == ends_first.session.expires_at


def test_a_catch_alert_expires_after_six_hours(scenario: PreviewScenario) -> None:
    """AC30."""
    add_event(scenario, APPROVED)

    [message] = run_round()

    left = message.expires_at - timezone.now()
    assert datetime.timedelta(hours=5, minutes=59) < left <= datetime.timedelta(hours=6)


# --- Which events deserve an alert ----------------------------------------------


@pytest.mark.parametrize("kind", KINDS)
def test_a_read_event_causes_no_alert(
    scenario: PreviewScenario, kind: PlayerEventKind
) -> None:
    """AC26a."""
    add_event(scenario, kind, is_read=True)

    assert run_round() == []
    assert results() == ["skipped"]


def test_one_unread_event_is_enough_for_the_whole_kind(
    scenario: PreviewScenario,
) -> None:
    """AC26a."""
    add_event(scenario, REQUESTED, is_read=True)
    add_event(scenario, REQUESTED)

    assert [message.number for message in run_round()] == [2]
    assert results() == ["sent", "sent"]


@pytest.mark.parametrize("sent_again", [False, True])
def test_a_withdrawn_request_needs_a_new_pending_one(
    scenario: PreviewScenario, *, sent_again: bool
) -> None:
    """AC26a (W7): the newest request of the trio decides, not the first one.

    Another old request keeps the total above zero.
    """
    add_event(scenario, REQUESTED, is_read=True, alert_result="sent")
    request = submit_catch_request(scenario.catcher, payload=scenario.payload).request
    assert request is not None
    request_actions.withdraw(scenario.catcher, request.pk)
    if sent_again:
        CatchRequest.objects.update(requested_at=timezone.now() - 11 * MINUTE)
        submit_catch_request(scenario.catcher, payload=scenario.payload)

    messages = run_round()

    assert [message.number for message in messages] == ([2] if sent_again else [])
    assert results() == ["sent", "sent" if sent_again else "skipped"]


@pytest.mark.parametrize(
    ("values", "quiet", "silent"),
    [
        ({}, (), ()),
        ({"catch_requests": "quiet"}, (REQUESTED, AUTOMATIC), ()),
        ({"catch_requests": "off"}, (), (REQUESTED, AUTOMATIC)),
        ({"catch_results": False}, (), (APPROVED,)),
        ({"session_reminders": False}, (), (SESSION,)),
    ],
)
def test_each_setting_controls_its_own_kinds(
    scenario: PreviewScenario,
    values: dict[str, Any],
    quiet: tuple[PlayerEventKind, ...],
    silent: tuple[PlayerEventKind, ...],
) -> None:
    """AC27, AC27a: the events exist in every setting."""
    _settings(scenario, **values)

    for kind in KINDS:
        event = add_event(scenario, kind)
        messages = run_round()
        event.refresh_from_db()
        if kind in silent:
            assert messages == []
            assert event.alert_result == "skipped"
        else:
            assert [message.quiet for message in messages] == [kind in quiet]
        pass_time(31)


def _disable(scenario: PreviewScenario) -> None:
    PlayerProfile.objects.filter(pk=scenario.owner.pk).update(is_enabled=False)


def _require_terms(scenario: PreviewScenario) -> None:
    FeatureFlag.objects.filter(key="terms_required").update(enabled=True)


def _remove_phone(scenario: PreviewScenario) -> None:
    Phone.objects.filter(player_id=scenario.owner.pk).delete()


@pytest.mark.parametrize("change", [_disable, _require_terms, _remove_phone])
def test_a_player_who_can_get_no_alert_is_skipped_for_good(
    scenario: PreviewScenario, change: Any
) -> None:
    """AC27a: a phone that the player registers later gets no old alert."""
    add_event(scenario, REQUESTED)
    change(scenario)

    assert run_round() == []
    assert results() == ["skipped"]


# --- The wait between alerts ----------------------------------------------------


@pytest.mark.parametrize("setting", ["balanced", "quiet"])
def test_the_next_alert_waits_30_seconds_and_covers_everything(
    scenario: PreviewScenario, setting: str
) -> None:
    """AC24: a quiet alert starts the same wait."""
    _settings(scenario, catch_requests=setting)
    add_event(scenario, REQUESTED)
    assert len(run_round()) == 1
    add_event(scenario, REQUESTED)
    add_event(scenario, REQUESTED)

    pass_time(29)
    assert run_round() == []
    assert results() == ["sent", None, None]

    pass_time(2)
    assert [message.number for message in run_round()] == [3]
    assert results() == ["sent"] * 3


def test_the_wait_starts_when_a_slow_send_ends(scenario: PreviewScenario) -> None:
    """AC24: the phone can get the alert at the end of the send."""
    add_event(scenario, REQUESTED)
    [slow] = claim()
    pass_time(10)
    slow = dataclasses.replace(
        slow, claimed_at=slow.claimed_at - datetime.timedelta(seconds=10)
    )
    finish_alert(slow, [(phone, ACCEPTED) for phone in slow.phones])
    add_event(scenario, REQUESTED)

    pass_time(25)
    assert run_round() == []
    pass_time(6)
    assert len(run_round()) == 1


def test_a_skipped_event_starts_no_wait(scenario: PreviewScenario) -> None:
    """AC24."""
    add_event(scenario, REQUESTED, is_read=True)
    assert run_round() == []
    add_event(scenario, REQUESTED)

    assert len(run_round()) == 1


def test_waiting_kinds_take_turns_with_the_oldest_event_first(
    scenario: PreviewScenario,
) -> None:
    """AC24, AC24a: a newer request never moves the requests ahead."""
    add_event(scenario, SESSION)
    add_event(scenario, AUTOMATIC)
    add_event(scenario, REQUESTED)
    add_event(scenario, AUTOMATIC)

    sent: list[str] = []
    for _ in range(4):
        sent += [message.kind for message in run_round()]
        assert run_round() == []
        pass_time(31)

    assert sent == ["session_ending", "catch_automatic", "catch_requested"]


def test_a_kind_that_deserves_no_alert_gives_its_turn_away(
    scenario: PreviewScenario,
) -> None:
    """AC24a, AC26a."""
    add_event(scenario, AUTOMATIC, is_read=True)
    add_event(scenario, REQUESTED)

    assert [message.kind for message in run_round()] == ["catch_requested"]


def test_players_do_not_wait_for_each_other(scenario: PreviewScenario) -> None:
    """AC24: the limit belongs to one player, and a full worker leaves the rest."""
    add_event(scenario, REQUESTED)
    add_event(scenario, APPROVED)

    first = claim(free_sends=1)
    second = claim(free_sends=1)

    assert [item.player_id for item in first + second] == [
        scenario.owner.pk,
        scenario.catcher.pk,
    ]


# --- Old events and the switch --------------------------------------------------


def test_an_event_older_than_one_hour_is_skipped(scenario: PreviewScenario) -> None:
    """AC30."""
    add_event(scenario, REQUESTED)
    pass_time(3_605)
    add_event(scenario, APPROVED)

    assert [message.kind for message in run_round()] == ["catch_approved"]
    assert results() == ["skipped", "sent"]


@pytest.mark.parametrize("worker_ran", [False, True])
def test_an_event_from_the_off_time_never_causes_an_alert(
    scenario: PreviewScenario, *, worker_ran: bool
) -> None:
    """AC32, AC32a: this holds also if no worker ran while the switch was off."""
    turn_switch(on=False)
    add_event(scenario, REQUESTED)
    if worker_ran:
        assert run_round() == []
    pass_time(60)

    turn_switch(on=True, ago=datetime.timedelta(seconds=30))
    assert run_round() == []

    add_event(scenario, REQUESTED)
    assert len(run_round()) == 1
    assert results() == ["skipped", "sent"]


def test_the_switch_starts_off_and_a_missing_one_counts_as_off() -> None:
    """AC32."""
    assert FeatureFlag.objects.get(key="notifications_enabled").enabled is False
    assert alerts_on_since() is None
    FeatureFlag.objects.all().delete()
    assert alerts_on_since() is None


def test_an_event_hidden_by_the_review_deadline_causes_no_alert(
    scenario: PreviewScenario,
) -> None:
    """AC28b, #687 AC8a: the worker uses the shared visibility rule."""
    add_event(scenario, APPROVED)
    Convention.objects.update(review_deadline_at=timezone.now() - MINUTE)

    assert run_round() == []


# --- Results of a send ----------------------------------------------------------

ACCEPTED = SendResult(SendOutcome.ACCEPTED)
TEMPORARY = SendResult(SendOutcome.TEMPORARY)
GONE = SendResult(SendOutcome.GONE)
REFUSED = SendResult(SendOutcome.REFUSED)
UNKNOWN = SendResult(SendOutcome.UNKNOWN)


@pytest.mark.parametrize(
    ("first", "second", "result", "reason"),
    [
        (ACCEPTED, ACCEPTED, "sent", None),
        (ACCEPTED, TEMPORARY, "sent", None),
        (ACCEPTED, GONE, "sent", None),
        (TEMPORARY, TEMPORARY, None, None),
        (TEMPORARY, GONE, None, None),
        (TEMPORARY, REFUSED, None, None),
        (TEMPORARY, UNKNOWN, "failed", "unknown_result"),
        (UNKNOWN, UNKNOWN, "failed", "unknown_result"),
        (REFUSED, GONE, "failed", "refused"),
        (GONE, GONE, "failed", "phone_gone"),
    ],
)
def test_the_worker_tries_again_only_if_no_phone_can_have_the_alert(
    scenario: PreviewScenario,
    django_capture_on_commit_callbacks: Any,
    first: SendResult,
    second: SendResult,
    result: str | None,
    reason: str | None,
) -> None:
    """AC29, AC29a, AC31, AC33."""
    create_phone(scenario.owner, "owner-tablet")
    answers = {"owner-phone": first, "owner-tablet": second}
    add_event(scenario, REQUESTED)

    with (
        sentry_capturing(identity()) as transport,
        capture_json_stdout() as logs,
        django_capture_on_commit_callbacks(execute=True),
    ):
        run_round(FakeSender(lambda phone, _: answers[phone]))
        pass_time(29)
        assert run_round() == []
    counts = recorded_outcome_counts(logs, transport)

    assert results() == [result]
    assert counts == ([] if result is None else [(SIGNAL, result, reason, 1)])
    gone = {phone for phone, answer in answers.items() if answer is GONE}
    assert (
        set(
            Phone.objects.filter(player_id=scenario.owner.pk).values_list(
                "installation_id", flat=True
            )
        )
        == set(answers) - gone
    )


def test_a_new_try_reads_the_number_again_and_waits_longer_each_time(
    scenario: PreviewScenario,
) -> None:
    """AC29a: 30 seconds, then the double, and 5 minutes at most."""
    add_event(scenario, REQUESTED)
    busy = sender_with(TEMPORARY)
    numbers: list[int] = []

    for wait in (30, 60, 120, 240, 300, 300):
        numbers += [message.number for message in run_round(busy)]
        pass_time(wait - 2)
        assert run_round(busy) == [], wait
        pass_time(3)
        add_event(scenario, REQUESTED, visible_at=timezone.now() - MINUTE / 2)

    assert numbers == [1, 2, 3, 4, 5, 6]
    assert [message.number for message in run_round()] == [7]
    assert set(results()) == {"sent"}


def test_the_wait_of_the_provider_wins_if_it_is_longer(
    scenario: PreviewScenario,
) -> None:
    """AC29a: no other kind goes to the same player in that time."""
    add_event(scenario, REQUESTED)
    run_round(sender_with(SendResult(SendOutcome.TEMPORARY, retry_after=7 * MINUTE)))
    add_event(scenario, AUTOMATIC)

    pass_time(6.9 * 60)
    assert run_round() == []
    pass_time(10)
    assert [message.kind for message in run_round()] == ["catch_requested"]


def test_a_phone_that_registered_again_stays(scenario: PreviewScenario) -> None:
    """AC31: the worker read an older registration."""
    add_event(scenario, REQUESTED)

    def answer(installation_id: str, _: object) -> SendResult:
        Phone.objects.filter(installation_id=installation_id).update(
            refreshed_at=timezone.now()
        )
        return GONE

    run_round(FakeSender(answer))

    assert Phone.objects.filter(installation_id="owner-phone").exists()


def test_a_repeated_old_result_does_not_touch_a_later_claim(
    scenario: PreviewScenario,
) -> None:
    """AC29: the first write worked, but the worker saw a broken connection."""
    add_event(scenario, REQUESTED)
    [first] = claim()
    temporary = [(phone, TEMPORARY) for phone in first.phones]
    finish_alert(first, temporary)
    pass_time(31)
    [second] = claim()

    finish_alert(first, temporary)
    finish_alert(second, [(phone, ACCEPTED) for phone in second.phones])

    assert results() == ["sent"]
    pass_time(31)
    assert claim() == []


def test_a_claim_without_a_result_is_never_sent_again(
    scenario: PreviewScenario,
) -> None:
    """AC29: the worker stopped between the claim and the send."""
    add_event(scenario, REQUESTED)
    assert len(claim()) == 1

    pass_time(300)
    assert claim() == []
    add_event(scenario, REQUESTED)

    assert len(run_round()) == 1
    assert results() == ["claimed", "sent"]


# --- Reminders ------------------------------------------------------------------


@pytest.mark.parametrize(
    ("minutes", "created"), [(31, False), (29.9, True), (10.1, True), (9.9, False)]
)
def test_a_session_gets_its_event_in_the_last_30_to_10_minutes(
    scenario: PreviewScenario, minutes: float, *, created: bool
) -> None:
    """AC28, AC28a: a repeat creates no second event."""
    end_session_in(scenario, minutes * MINUTE)

    create_session_events()
    create_session_events()

    assert list(
        PlayerEvent.objects.values_list(
            "kind",
            "recipient_id",
            "fursuit_id",
            "convention_id",
            "catch_session_number",
        )
    ) == (
        [
            (
                "session_ending",
                scenario.owner.pk,
                scenario.fursuit.pk,
                scenario.convention.pk,
                scenario.session.pk,
            )
        ]
        if created
        else []
    )


def test_a_failure_of_one_session_does_not_stop_the_next_one(
    scenario: PreviewScenario, monkeypatch: pytest.MonkeyPatch
) -> None:
    """AC21d: the worker still learns about the failure."""
    second = _second_suit(scenario, 29 * MINUTE)
    end_session_in(scenario, 20 * MINUTE)
    create = reminders._create_session_event  # pyright: ignore[reportPrivateUsage]

    def flaky(session_id: int) -> None:
        if session_id == scenario.session.pk:
            raise OperationalError("synthetic")
        create(session_id)

    monkeypatch.setattr(reminders, "_create_session_event", flaky)
    with pytest.raises(OperationalError):
        create_session_events()

    assert PlayerEvent.objects.get().fursuit_id == second.fursuit.pk


def _stop(scenario: PreviewScenario) -> None:
    terminate_session_as_operator(scenario.session.pk)


def _close_window(scenario: PreviewScenario) -> None:
    Convention.objects.update(review_deadline_at=timezone.now() - MINUTE)


def _remove_zone(scenario: PreviewScenario) -> None:
    Convention.objects.update(time_zone=None, review_deadline_at=None)


def _pause(scenario: PreviewScenario) -> None:
    Convention.objects.update(status="paused")


@pytest.mark.parametrize(
    "change", [_stop, _disable, _close_window, _remove_zone, _pause]
)
def test_a_session_that_does_not_count_gets_no_event(
    scenario: PreviewScenario, change: Any
) -> None:
    """AC28, AC28b."""
    change(scenario)

    create_session_events()

    assert not PlayerEvent.objects.exists()


def test_the_database_allows_one_event_for_each_session(
    scenario: PreviewScenario,
) -> None:
    """AC28a (W4)."""
    add_event(scenario, SESSION)

    with (
        pytest.raises(IntegrityError, match="player_events_one_per_session"),
        transaction.atomic(),
    ):
        add_event(scenario, SESSION)
    for kind, number in ((SESSION, None), (APPROVED, 5)):
        with (
            pytest.raises(IntegrityError, match="player_events_kind_fields"),
            transaction.atomic(),
        ):
            add_event(scenario, kind, catch_session_number=number)


@pytest.mark.parametrize(("minutes", "sent"), [(10.1, True), (9.9, False)])
def test_a_late_reminder_needs_10_minutes(
    scenario: PreviewScenario, minutes: float, *, sent: bool
) -> None:
    """AC28d."""
    add_event(scenario, SESSION)
    end_session_in(scenario, minutes * MINUTE)

    assert len(run_round()) == int(sent)
    assert results() == ["sent" if sent else "skipped"]


# --- Status, counts, and cost ---------------------------------------------------


def test_each_skip_has_a_reason(
    scenario: PreviewScenario, django_capture_on_commit_callbacks: Any
) -> None:
    """AC33: a count for each reason, from the logs and from Sentry."""
    turn_switch(on=True, ago=90 * MINUTE)
    add_event(scenario, REQUESTED)
    add_event(scenario, REQUESTED)
    pass_time(3_700)
    add_event(scenario, APPROVED)
    _remove_phone(scenario)
    add_event(scenario, AUTOMATIC)

    with (
        sentry_capturing(identity()) as transport,
        capture_json_stdout() as logs,
        django_capture_on_commit_callbacks(execute=True),
    ):
        run_round()

    assert sorted(recorded_outcome_counts(logs, transport), key=str) == [
        (SIGNAL, "sent", None, 1),
        (SIGNAL, "skipped", "no_phone", 1),
        (SIGNAL, "skipped", "too_old", 2),
    ]


@pytest.mark.parametrize("on", [True, False])
def test_each_round_stores_its_run(scenario: PreviewScenario, *, on: bool) -> None:
    """AC33a: a worker runs also while the switch is off."""
    turn_switch(on=on)

    run_round()
    run_round()

    last = WorkerStatus.objects.get().last_run_at
    assert last is not None
    assert timezone.now() - last < MINUTE


def test_a_round_with_no_waiting_event_runs_five_queries(
    scenario: PreviewScenario,
) -> None:
    """AC33c: the worker asks each second, so a new query needs a decision."""
    add_event(scenario, REQUESTED)
    run_round()
    pass_time(40)

    with CaptureQueriesContext(connection) as queries:
        assert claim() == []

    sql = [query["sql"] for query in queries if "SAVEPOINT" not in query["sql"]]
    assert len(sql) == 5, sql


def test_a_submission_writes_no_alert_field(scenario: PreviewScenario) -> None:
    """AC33c: no new query, and no new index covers the event of a submission."""
    submit_catch_request(scenario.catcher, payload=scenario.payload)

    event = PlayerEvent.objects.get()
    assert (
        event.alert_result,
        event.alert_tried_at,
        event.alert_retry_at,
        event.catch_session_number,
    ) == (None,) * 4
    with connection.cursor() as cursor:
        cursor.execute(
            "SELECT indexdef FROM pg_indexes WHERE tablename = 'player_events_playerevent'"
        )
        indexes = [row[0] for row in cursor.fetchall()]
    assert len(indexes) == 7
    assert [line for line in indexes if "alert_" in line] == []
    [session_index] = [line for line in indexes if "catch_session_number" in line]
    assert "WHERE ((kind)::text = 'session_ending'::text)" in session_index


def test_the_first_recent_event_number_never_hides_a_waiting_event(
    scenario: PreviewScenario,
) -> None:
    """The worker reads from this number, so a late commit must stay above it."""
    now = timezone.now()
    old = now - datetime.timedelta(hours=5)
    event = add_event(scenario, REQUESTED)
    PlayerEvent.objects.bulk_create(
        PlayerEvent(
            pk=event.pk + number,
            recipient_id=scenario.owner.pk,
            kind=APPROVED,
            player_id=scenario.catcher.pk,
            fursuit=scenario.fursuit,
            convention=scenario.convention,
            catch_request_number=10_000 + number,
            occurred_at=old,
            visible_at=old,
        )
        for number in range(1, 2_001)
    )
    PlayerEvent.objects.filter(pk=event.pk).update(occurred_at=old, visible_at=old)

    first = first_recent_event_id()
    assert first == event.pk + 2_000 - 1_000
    PlayerEvent.objects.filter(pk=event.pk + 5).update(occurred_at=now, visible_at=now)
    assert first_recent_event_id() == 0
    assert first_recent_event_id(first) == first
    assert waiting_events(now=now + MINUTE, since=now - MINUTE).count() == 1
