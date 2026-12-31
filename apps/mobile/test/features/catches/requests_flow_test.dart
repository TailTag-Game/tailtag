import "package:flutter_test/flutter_test.dart";
import "package:material_ui/material_ui.dart";
import "package:tailtag_mobile/app/router.dart";
import "package:tailtag_mobile/core/auth/auth_state.dart";
import "package:tailtag_mobile/core/session/foreground_signal.dart";
import "package:tailtag_mobile/core/session/player_scope.dart";
import "package:tailtag_mobile/core/ui/tailtag_theme.dart";
import "package:tailtag_mobile/core/ui/ui_strings.dart";
import "package:tailtag_mobile/core/ui/widgets/status_badge.dart";
import "package:tailtag_mobile/features/catches/catch_strings.dart";
import "package:tailtag_mobile/features/catches/requests_controller.dart";

import "../../support/app_test_support.dart";
import "../../support/auth_test_support.dart";

const _list = "GET /api/catches/requests/";

String _withdrawPath(int id) => "POST /api/catches/requests/$id/withdraw/";

String _request({
  required int id,
  bool available = true,
  String state = "pending",
  int conventionId = 10,
  String name = "Alpha",
  String requestedAt = "2026-11-09T15:00:00Z",
  String deadline = "2026-11-13T05:00:00Z",
}) =>
    '{"id": $id, "fursuit": {"id": ${id + 100}, '
    '"tailtag_id": "00000000-0000-4000-8000-000000000005", '
    '"available": $available, '
    '"name": ${available ? '"$name"' : "null"}, '
    '"photo_url": ${available ? '"https://media.test/$id.jpg"' : "null"}}, '
    '"convention_id": $conventionId, "state": "$state", '
    '"requested_at": "$requestedAt", "review_deadline_at": "$deadline"}';

ConventionReply _requests(List<String> items) =>
    ConventionReply(body: '{"results": [${items.join(", ")}]}');

ConventionReply _error(int status, String? code) => ConventionReply(
  status: status,
  body: code == null
      ? '{"detail": "Not found."}'
      : '{"code": "$code", "detail": "x", "state": "approved"}',
);

Finder _key(String key) => find.byKey(Key(key));

/// The app on the Requests section, with the selected convention 10 and
/// its enrollment, and [lists] queued for the request reads.
Future<AppHarness> _openRequests(
  WidgetTester tester,
  List<ConventionReply> lists, {
  void Function(ScriptedNetwork network)? setUp,
}) async {
  tester.view.physicalSize = const Size(1200, 7200);
  addTearDown(tester.view.resetPhysicalSize);
  final convention = conventionJson(reviewOpen: true);
  final network = ScriptedNetwork.withConventions(
    [200],
    const [],
    selections: [
      ConventionReply.selection(enrollmentJson(convention: convention)),
    ],
  );
  for (var i = 0; i < 6; i++) {
    network.enqueueEnrollments(
      ConventionReply.list([enrollmentJson(convention: convention)]),
    );
  }
  for (final reply in lists) {
    network.enqueueCatch(_list, reply);
  }
  setUp?.call(network);
  final app = await pumpApp(
    tester,
    session: FakeAuthSession(initial: const AuthSignedIn()),
    network: network,
  );
  await app.tap("nav-requests");
  return app;
}

void main() {
  testWidgets("waiting requests come first, each group has the selected "
      "convention first, and each convention shows its last review day", (
    tester,
  ) async {
    await _openRequests(
      tester,
      [
        _requests([
          _request(id: 1, conventionId: 11, name: "Left Con Suit"),
          _request(id: 2),
          _request(id: 3, conventionId: 12, name: "Unknown Con Suit"),
          _request(id: 4, state: "declined", name: "Beta"),
        ]),
      ],
      setUp: (network) => network.enqueueCatch(
        "GET /api/conventions/11/",
        ConventionReply(
          body: conventionJson(
            id: 11,
            name: "Left Con",
            reviewOpen: true,
            deadlineDate: "2026-11-20",
          ),
        ),
      ),
    );

    final tops = [
      for (final key in [
        "requests-waiting",
        "requests-waiting-10",
        "request-row-2",
        "requests-waiting-11",
        "request-row-1",
        "requests-waiting-12",
        "request-row-3",
        "requests-reviewed",
        "requests-reviewed-10",
        "request-row-4",
      ])
        tester.getTopLeft(_key(key)).dy,
    ];
    expect(tops, orderedEquals([...tops]..sort()));
    expect(find.text("Waiting for review · 3"), findsOneWidget);
    expect(find.text("Reviewed · 1"), findsOneWidget);
    expect(find.text("Test Con"), findsNWidgets(2));
    expect(
      find.text(CatchStrings.reviewUntil("Thu, Nov 12")),
      findsNWidgets(2),
    );
    expect(find.text("Left Con"), findsOneWidget);
    expect(find.text(CatchStrings.reviewUntil("Thu, Nov 19")), findsOneWidget);
    // The app could not read convention 12, so the header is generic and
    // the deadline is the instant in device time.
    expect(find.text(CatchStrings.otherConvention), findsOneWidget);
    expect(
      find.textContaining(RegExp("^Owners can review until (?!the end)")),
      findsOneWidget,
    );

    expect(find.text("Pending"), findsNWidgets(3));
    expect(find.text("Not accepted"), findsOneWidget);
    expect(_key("request-withdraw-4"), findsNothing);
    expect(_key("request-withdraw-2"), findsOneWidget);
  });

  testWidgets("with one convention, its deadline shows one time, and each "
      "state has its own text and icon (#639)", (tester) async {
    final semantics = tester.ensureSemantics();
    await _openRequests(tester, [
      _requests([
        _request(id: 1),
        _request(id: 2, state: "approved"),
        _request(id: 3, state: "declined"),
        _request(id: 4, state: "withdrawn"),
        _request(id: 5, state: "unavailable", available: false),
      ]),
    ]);

    expect(_key("requests-convention-10"), findsOneWidget);
    expect(find.text(CatchStrings.reviewUntil("Thu, Nov 12")), findsOneWidget);
    expect(find.text("Waiting for review · 1"), findsOneWidget);
    expect(find.text("Reviewed · 4"), findsOneWidget);
    for (final (id, text, icon, tone) in [
      (1, "Pending", Icons.schedule_outlined, StatusTone.warning),
      (2, "Caught", Icons.check_circle_outlined, StatusTone.success),
      (3, "Not accepted", Icons.cancel_outlined, StatusTone.error),
      (4, "Withdrawn", Icons.undo_outlined, StatusTone.neutral),
      (
        5,
        "No longer available",
        Icons.remove_circle_outline,
        StatusTone.neutral,
      ),
    ]) {
      final badge = find.descendant(
        of: _key("request-row-$id"),
        matching: find.byType(StatusBadge),
      );
      expect(tester.widget<StatusBadge>(badge).tone, tone);
      expect(
        find.descendant(of: badge, matching: find.text(text)),
        findsOneWidget,
      );
      expect(
        find.descendant(of: badge, matching: find.byIcon(icon)),
        findsOneWidget,
      );
    }
    expect(
      find.bySemanticsLabel("Withdraw your catch of Alpha"),
      findsOneWidget,
    );
    semantics.dispose();
  });

  testWidgets("a group with no request does not show (#639)", (tester) async {
    await _openRequests(tester, [
      _requests([_request(id: 2, state: "approved")]),
    ]);

    expect(_key("requests-waiting"), findsNothing);
    expect(find.text("Reviewed · 1"), findsOneWidget);
    expect(find.text(CatchStrings.requestsEmpty), findsNothing);
  });

  testWidgets("withdraw asks first, Cancel sends nothing, and a confirmed "
      "withdrawal shows the new state", (tester) async {
    final app = await _openRequests(
      tester,
      [
        _requests([_request(id: 2)]),
        _requests([_request(id: 2, state: "withdrawn")]),
      ],
      setUp: (network) => network.enqueueCatch(
        _withdrawPath(2),
        ConventionReply(body: _request(id: 2, state: "withdrawn")),
      ),
    );

    await app.tap("request-withdraw-2");
    expect(find.text(CatchStrings.withdrawTitle), findsOneWidget);
    await app.tap("withdraw-cancel");
    expect(app.network.catchCount(_withdrawPath(2)), 0);

    await app.tap("request-withdraw-2");
    await app.tap("withdraw-confirm");

    expect(app.network.catchCount(_withdrawPath(2)), 1);
    expect(app.network.catchCount(_list), 2);
    expect(find.text("Withdrawn"), findsOneWidget);
    expect(find.text(CatchStrings.withdrawn), findsOneWidget);
    expect(_key("request-withdraw-2"), findsNothing);
  });

  group("a withdrawal that does not land reads the list again, never "
      "repeats, and the next read clears its banner", () {
    final cases = <({String label, ConventionReply reply, String banner})>[
      (
        label: "another action won",
        reply: _error(409, "request_state_changed"),
        banner: CatchStrings.requestChanged,
      ),
      (
        label: "the review window closed",
        reply: _error(409, "review_window_closed"),
        banner: CatchStrings.requestGone,
      ),
      (
        label: "cleanup deleted the request",
        reply: _error(404, "request_not_found"),
        banner: CatchStrings.requestGone,
      ),
      (
        label: "the connection broke",
        reply: ConventionReply.brokenConnection,
        banner: CatchStrings.withdrawUnknown,
      ),
    ];
    for (final c in cases) {
      testWidgets(c.label, (tester) async {
        final app = await _openRequests(tester, [
          _requests([_request(id: 2)]),
          _requests([_request(id: 2, state: "approved")]),
          _requests([_request(id: 2, state: "approved")]),
        ], setUp: (network) => network.enqueueCatch(_withdrawPath(2), c.reply));

        await app.tap("request-withdraw-2");
        await app.tap("withdraw-confirm");

        expect(find.text(c.banner), findsOneWidget);
        expect(app.network.catchCount(_list), 2);
        expect(app.network.catchCount(_withdrawPath(2)), 1);
        expect(find.text("Caught"), findsOneWidget);

        // The banner describes one action result, so a later read clears it
        // (#543).
        await tester.tap(find.text(UiStrings.tryAgain));
        await app.settle();

        expect(app.network.catchCount(_list), 3);
        expect(find.text(c.banner), findsNothing);
        expect(_key("requests-banner"), findsNothing);
      });
    }
  });

  testWidgets("on a short screen, a withdrawal that does not land scrolls "
      "the list up to its banner (#542)", (tester) async {
    final rows = _requests([for (var id = 1; id <= 8; id++) _request(id: id)]);
    final app = await _openRequests(
      tester,
      [rows, rows],
      setUp: (network) => network.enqueueCatch(
        _withdrawPath(8),
        ConventionReply.brokenConnection,
      ),
    );
    tester.view.physicalSize = const Size(1080, 1500);
    await app.settle();
    final list = find
        .descendant(
          of: _key("requests-list"),
          matching: find.byType(Scrollable),
        )
        .first;
    final scroll = tester.state<ScrollableState>(list).position;
    await tester.scrollUntilVisible(
      _key("request-withdraw-8"),
      300,
      scrollable: list,
    );
    expect(scroll.pixels, greaterThan(0));

    await app.tap("request-withdraw-8");
    await tester.tap(_key("withdraw-confirm"));
    // Short steps let the scroll animation finish before the list changes
    // again. A single long step lets the second read cut it off.
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    await app.settle();

    expect(scroll.pixels, 0);
    expect(
      find.text(CatchStrings.withdrawUnknown).hitTestable(),
      findsOneWidget,
    );
  });

  testWidgets("when the read after an unknown withdrawal fails, the next "
      "read shows the banner and the read after it clears it", (tester) async {
    final app = await _openRequests(
      tester,
      [
        _requests([_request(id: 2)]),
        ConventionReply.brokenConnection,
        _requests([_request(id: 2, state: "withdrawn")]),
        _requests([_request(id: 2, state: "withdrawn")]),
      ],
      setUp: (network) => network.enqueueCatch(
        _withdrawPath(2),
        ConventionReply.brokenConnection,
      ),
    );

    await app.tap("request-withdraw-2");
    await app.tap("withdraw-confirm");
    expect(app.network.catchCount(_list), 2);
    expect(find.text(CatchStrings.withdrawUnknown), findsNothing);

    await tester.tap(find.text(UiStrings.tryAgain));
    await app.settle();
    expect(app.network.catchCount(_list), 3);
    expect(find.text(CatchStrings.withdrawUnknown), findsOneWidget);
    expect(find.text("Withdrawn"), findsOneWidget);

    await tester.tap(find.text(UiStrings.tryAgain));
    await app.settle();
    expect(app.network.catchCount(_list), 4);
    expect(find.text(CatchStrings.withdrawUnknown), findsNothing);
    expect(_key("requests-banner"), findsNothing);
  });

  testWidgets("the list and the bar stay usable at 200% text scale, and an "
      "account change clears the list", (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final app = await _openRequests(tester, [
      _requests([_request(id: 2), _request(id: 4, state: "declined")]),
    ]);

    expect(tester.takeException(), isNull);
    expect(_key("request-row-2"), findsOneWidget);
    for (final guideline in [
      androidTapTargetGuideline,
      iOSTapTargetGuideline,
      labeledTapTargetGuideline,
    ]) {
      await expectLater(tester, meetsGuideline(guideline));
    }

    // A new player scope drops the list while the section stays open.
    app.container.read(playerScopeProvider.notifier).advance();
    await app.settle();
    expect(_key("request-row-2"), findsNothing);
  });

  testWidgets("an empty list says how to send a request", (tester) async {
    await _openRequests(tester, [_requests(const [])]);

    expect(find.text(CatchStrings.requestsEmpty), findsOneWidget);
    expect(_key("requests-empty-scan"), findsOneWidget);
  });

  testWidgets("a server with the catch flow off says requests are not "
      "available", (tester) async {
    await _openRequests(tester, [_error(404, null)]);

    expect(find.text(CatchStrings.requestsOff), findsOneWidget);
  });

  testWidgets("the list reads again at the earliest deadline on screen and "
      "on each return to the section", (tester) async {
    final soon = DateTime.now().toUtc().add(const Duration(seconds: 20));
    final app = await _openRequests(tester, [
      _requests([_request(id: 2, deadline: soon.toIso8601String())]),
      _requests(const []),
      _requests(const []),
    ]);
    expect(app.network.catchCount(_list), 1);

    await tester.pump(const Duration(seconds: 22));
    await app.settle();
    expect(app.network.catchCount(_list), 2);
    expect(find.text(CatchStrings.requestsEmpty), findsOneWidget);

    await app.tap("nav-home");
    await app.tap("nav-requests");
    expect(app.network.catchCount(_list), 3);
  });

  testWidgets("reopening Requests Sent shows the kept list while refreshing, "
      "suppresses off-screen foreground and deadline reads, and updates rows "
      "in place (#572)", (tester) async {
    final soon = DateTime.now().toUtc().add(const Duration(seconds: 20));
    final app = await _openRequests(tester, [
      _requests([_request(id: 2, deadline: soon.toIso8601String())]),
    ]);
    expect(find.text("Alpha"), findsOneWidget);
    expect(app.network.catchCount(_list), 1);

    await app.tap("nav-home");
    app.container.read(foregroundSignalProvider.notifier).fire();
    await tester.pump(const Duration(seconds: 22));
    await app.settle();
    expect(app.network.catchCount(_list), 1);

    app.network.enqueueCatch(_list, ConventionReply.stalled);
    await app.tap("nav-requests");

    expect(find.text("Alpha"), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(app.network.catchCount(_list), 2);

    app.network.releaseCatch(0, _requests([_request(id: 3, name: "Beta")]));
    await app.settle();

    expect(find.text("Beta"), findsOneWidget);
    expect(find.text("Alpha"), findsNothing);
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });

  testWidgets("failed background refreshes on Requests Sent keep the last list "
      "under generic and serviceOff banners (#572)", (tester) async {
    final app = await _openRequests(tester, [
      _requests([_request(id: 2)]),
    ]);
    expect(find.text("Alpha"), findsOneWidget);

    await app.tap("nav-home");
    app.network.enqueueCatch(_list, ConventionReply.stalled);
    await app.tap("nav-requests");
    app.network.releaseCatch(0, const ConventionReply(status: 500));
    await app.settle();

    expect(find.text("Alpha"), findsOneWidget);
    expect(_key("requests-banner"), findsOneWidget);

    await app.tap("nav-home");
    app.network.enqueueCatch(_list, _error(404, null));
    await app.tap("nav-requests");

    expect(find.text("Alpha"), findsOneWidget);
    expect(find.text(CatchStrings.requestsOff), findsOneWidget);
  });

  testWidgets("picker cancel keeps Requests Sent with one read while "
      "convention change, sign-out, and account deletion clear it (#572)", (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 7200);
    addTearDown(tester.view.resetPhysicalSize);
    final con10 = conventionJson(reviewOpen: true);
    final con11 = conventionJson(id: 11, name: "Other Con", reviewOpen: true);
    final enroll10 = enrollmentJson(convention: con10);
    final enroll11 = enrollmentJson(id: 8, convention: con11, selected: false);
    final enroll11Selected = enrollmentJson(id: 8, convention: con11);
    final network = ScriptedNetwork.withConventions(
      [200],
      const [],
      selections: [ConventionReply.selection(enroll10)],
      conventions: [
        ConventionReply.list([con10, con11]),
        ConventionReply.list([con10, con11]),
      ],
      enrollments: [
        for (var i = 0; i < 6; i++) ConventionReply.list([enroll10, enroll11]),
      ],
      writes: [ConventionReply.selection(enroll11Selected)],
    )..enqueueCatch(_list, _requests([_request(id: 2)]));
    final app = await pumpApp(
      tester,
      session: FakeAuthSession(initial: const AuthSignedIn()),
      network: network,
    );
    await app.tap("nav-requests");
    expect(find.text("Alpha"), findsOneWidget);

    // Picker cancel keeps the list and sends only one read on remount.
    await app.tap("nav-home");
    await app.tap("convention-change");
    await app.tap("conventions-close");

    app.network.enqueueCatch(_list, ConventionReply.stalled);
    await app.tap("nav-requests");

    expect(find.text("Alpha"), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(app.network.catchCount(_list), 2);
    app.network.releaseCatch(0, _requests([_request(id: 2)]));
    await app.settle();

    // Convention change clears the kept list.
    await app.tap("nav-home");
    await app.tap("convention-change");
    await app.tap("convention-action-11");
    expect(app.path, AppPaths.home);
    expect(app.container.read(requestsControllerProvider.exists), isFalse);

    app.network.enqueueCatch(_list, ConventionReply.stalled);
    await app.tap("nav-requests");
    expect(find.text("Alpha"), findsNothing);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    app.network.releaseCatch(1, _requests([_request(id: 5, name: "Gamma")]));
    await app.settle();
    expect(find.text("Gamma"), findsOneWidget);
    expect(app.container.read(sentPendingCountProvider), 1);

    // Sign-out clears the kept list and the count on its tab.
    await app.tap("nav-home");
    await app.tap("account-menu");
    await app.tap("entry-sign-out");
    expect(app.container.read(requestsControllerProvider.exists), isFalse);
    expect(app.container.read(sentPendingCountProvider), 0);

    // Sign back in, load Requests Sent, then verify account deletion clears it.
    app.network
      ..enqueue(200)
      ..enqueueSelection(ConventionReply.selection(enroll10))
      ..enqueueEnrollments(ConventionReply.list([enroll10]))
      ..enqueueCatch(_list, _requests([_request(id: 6, name: "Delta")]));
    app.session.emit(const AuthSignedIn());
    await app.settle();
    await app.tap("nav-requests");
    expect(find.text("Delta"), findsOneWidget);
    expect(app.container.read(requestsControllerProvider.exists), isTrue);

    app.network.enqueueAccount(const ConventionReply(status: 204, body: ""));
    await app.tap("nav-home");
    await app.tap("account-menu");
    await app.tap("entry-delete-account");
    await app.tap("account-deletion-delete");
    await app.tap("account-deletion-confirm");
    expect(app.path, AppPaths.access);
    expect(app.container.read(requestsControllerProvider.exists), isFalse);
  });

  testWidgets("#543 action banner survives a reopen after a failed follow-up "
      "read and clears on the read after that (#572)", (tester) async {
    final app = await _openRequests(
      tester,
      [
        _requests([_request(id: 2)]),
        ConventionReply.brokenConnection,
        _requests([_request(id: 2, state: "withdrawn")]),
        _requests([_request(id: 2, state: "withdrawn")]),
      ],
      setUp: (network) => network.enqueueCatch(
        _withdrawPath(2),
        ConventionReply.brokenConnection,
      ),
    );

    await app.tap("request-withdraw-2");
    await app.tap("withdraw-confirm");
    expect(find.text(CatchStrings.withdrawUnknown), findsNothing);

    await app.tap("nav-home");
    await app.tap("nav-requests");
    expect(find.text(CatchStrings.withdrawUnknown), findsOneWidget);
    expect(find.text("Withdrawn"), findsOneWidget);

    await app.tap("nav-home");
    await app.tap("nav-requests");
    expect(find.text(CatchStrings.withdrawUnknown), findsNothing);
    expect(_key("requests-banner"), findsNothing);
  });

  testWidgets("a pending read finishing while Sent is hidden caches rows "
      "without arming an inactive deadline timer (#572)", (tester) async {
    final soon = DateTime.now().toUtc().add(const Duration(seconds: 20));
    final app = await _openRequests(tester, [
      _requests([_request(id: 2)]),
    ]);
    expect(app.network.catchCount(_list), 1);

    await app.tap("nav-home");
    app.network.enqueueCatch(_list, ConventionReply.stalled);
    await app.tap("nav-requests");
    expect(app.network.catchCount(_list), 2);

    // Leave Sent before the pending read returns, then release a future
    // deadline response while Sent is hidden.
    await app.tap("nav-home");
    app.network.releaseCatch(
      0,
      _requests([
        _request(id: 3, name: "Beta", deadline: soon.toIso8601String()),
      ]),
    );
    await app.settle();
    await tester.pump(const Duration(seconds: 22));
    await app.settle();
    expect(app.network.catchCount(_list), 2);

    // Reopening Sent shows the cached response immediately.
    app.network.enqueueCatch(_list, ConventionReply.stalled);
    await app.tap("nav-requests");
    expect(find.text("Beta"), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    app.network.releaseCatch(1, _requests([_request(id: 3, name: "Beta")]));
    await app.settle();
  });

  testWidgets("an ineligible 403 cleared before the next frame still triggers "
      "the home reload (#572)", (tester) async {
    final app = await _openRequests(tester, [
      _requests([_request(id: 2)]),
      const ConventionReply(status: 403, body: '{"detail": "Ineligible."}'),
      _requests([_request(id: 2)]),
    ]);
    final profileReadsBefore = app.network.profileGets;

    // Trigger a 403 read and immediately clear the banner with a 200 read
    // before the widget tree rebuilds.
    final controller = app.container.read(requestsControllerProvider.notifier);
    await controller.read();
    await controller.read();
    await app.settle();

    expect(app.network.profileGets, greaterThan(profileReadsBefore));
  });
}
