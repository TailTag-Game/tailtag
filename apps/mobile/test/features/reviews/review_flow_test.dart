import "package:flutter_test/flutter_test.dart";
import "package:material_ui/material_ui.dart";
import "package:tailtag_mobile/app/router.dart";
import "package:tailtag_mobile/core/auth/auth_state.dart";
import "package:tailtag_mobile/core/reports/report_strings.dart";
import "package:tailtag_mobile/core/session/foreground_signal.dart";
import "package:tailtag_mobile/core/ui/tokens.dart";
import "package:tailtag_mobile/core/ui/ui_strings.dart";
import "package:tailtag_mobile/core/ui/widgets/tailtag_tabs.dart";
import "package:tailtag_mobile/features/catches/catch_strings.dart";
import "package:tailtag_mobile/features/reviews/pending_summary_controller.dart";
import "package:tailtag_mobile/features/reviews/review_controller.dart";
import "package:tailtag_mobile/features/reviews/review_strings.dart";

import "../../support/app_test_support.dart";
import "../../support/auth_test_support.dart";

const _list = "GET /api/catches/incoming-requests/";
const _summary = "GET /api/catches/incoming-requests/summary/";

String _action(int id, String name) =>
    "POST /api/catches/incoming-requests/$id/$name/";

String _unblock(int id) => "DELETE /api/catches/incoming-requests/$id/block/";

String _player(bool available, String name, String handle) => available
    ? '{"available": true, "display_name": "$name", "handle": "$handle"}'
    : '{"available": false, "display_name": null, "handle": null}';

String _owner({
  required int id,
  String state = "pending",
  int conventionId = 10,
  String handle = "sam",
  String name = "Sam",
  int suit = 5,
  String suitName = "Alpha",
  int prior = 0,
  bool blocked = false,
  bool paused = false,
  bool playerAvailable = true,
  String requestedAt = "2026-11-09T15:00:00Z",
}) =>
    '{"id": $id, "fursuit": {"id": $suit, '
    '"tailtag_id": "00000000-0000-4000-8000-000000000005", '
    '"available": true, '
    '"name": "$suitName", "photo_url": "https://media.test/$suit.jpg"}, '
    '"convention_id": $conventionId, '
    '"player": ${_player(playerAvailable, name, handle)}, '
    '"state": "$state", "requested_at": "$requestedAt", '
    '"undo_available_until": null, "prior_decline_count": $prior, '
    '"player_blocked": $blocked, "approval_paused": $paused, '
    '"review_deadline_at": "2026-11-13T05:00:00Z"}';

ConventionReply _rows(List<String> items) =>
    ConventionReply(body: '{"results": [${items.join(", ")}]}');

ConventionReply _one(String request) => ConventionReply(body: request);

ConventionReply _approval(String request) => ConventionReply(
  body:
      '{"request": $request, "catch": {"id": 900, '
      '"caught_at": "2026-11-09T15:00:00Z", "convention_id": 10, '
      '"approved_at": "2026-11-09T15:05:00Z", "fursuit": {"id": 5, '
      '"tailtag_id": "00000000-0000-4000-8000-000000000005", '
      '"name": "Alpha", "photo_url": "https://media.test/5.jpg"}}}',
);

ConventionReply _error(int status, String code) => ConventionReply(
  status: status,
  body: '{"code": "$code", "detail": "x", "state": "approved"}',
);

ConventionReply _count(int count) => ConventionReply(
  body:
      '{"pending_count": $count, "fursuits": '
      '${count == 0 ? "[]" : '[{"fursuit_id": 5, "pending_count": $count}]'}}',
);

Finder _key(String key) => find.byKey(Key(key));

/// The tab with [label], with or without a count.
Finder _tab(String label) => find.descendant(
  of: _key("requests-tabs"),
  matching: find.textContaining(label),
);

Future<void> _openTab(AppHarness app, String label) async {
  await app.tester.tap(_tab(label));
  await app.settle();
}

/// Opens the three-dot menu [menu] and presses its item [item].
Future<void> _pick(AppHarness app, String menu, String item) async {
  await app.tap(menu);
  await app.tap(item);
}

/// The app on the review screen, opened from the home row. The selected
/// convention is 10. [lists] answer the list reads in order. The home row
/// needs a count above 0, so every summary read answers [pending].
Future<AppHarness> _openReview(
  WidgetTester tester,
  List<ConventionReply> lists, {
  int pending = 2,
  void Function(ScriptedNetwork network)? setUp,
  Future<void> Function(AppHarness app)? onHome,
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
  for (var i = 0; i < 8; i++) {
    network
      ..enqueueEnrollments(
        ConventionReply.list([enrollmentJson(convention: convention)]),
      )
      ..enqueueCatch(_summary, _count(pending));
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
  expect(find.text(ReviewStrings.toReview(pending)), findsOneWidget);
  await onHome?.call(app);
  await app.tap("home-review");
  expect(app.path, AppPaths.requests);
  expect(_key("requests-tabs"), findsOneWidget);
  return app;
}

void main() {
  testWidgets("waiting requests come first, then reviewed ones, each by "
      "convention, and only the newest row of a player and suit offers "
      "Restore or Remove block", (tester) async {
    await _openReview(
      tester,
      [
        _rows([
          _owner(id: 1, conventionId: 11, handle: "lee", name: "Lee"),
          _owner(id: 2, prior: 2),
          _owner(id: 3, state: "declined"),
          _owner(
            id: 4,
            state: "declined",
            handle: "kai",
            name: "Kai",
            prior: 1,
            blocked: true,
          ),
          _owner(id: 5, handle: "ash", name: "Ash", paused: true),
        ]),
      ],
      setUp: (network) => network.enqueueCatch(
        "GET /api/conventions/11/",
        ConventionReply(
          body: conventionJson(id: 11, name: "Left Con", reviewOpen: true),
        ),
      ),
    );

    final tops = [
      for (final key in [
        "review-waiting",
        "review-waiting-10",
        "review-row-2",
        "review-row-5",
        "review-waiting-11",
        "review-row-1",
        "review-reviewed",
        "review-reviewed-10",
        "review-row-3",
        "review-row-4",
      ])
        tester.getTopLeft(_key(key)).dy,
    ];
    expect(tops, orderedEquals([...tops]..sort()));
    // Each count covers every convention.
    expect(find.text("${ReviewStrings.waitingGroup} · 3"), findsOneWidget);
    expect(find.text("${CatchStrings.reviewedGroup} · 2"), findsOneWidget);
    expect(_key("review-reviewed-11"), findsNothing);
    expect(_key("review-convention-10"), findsNothing);
    // Each convention in each group shows its deadline.
    expect(
      find.text(ReviewStrings.reviewUntil("Thu, Nov 12")),
      findsNWidgets(3),
    );
    expect(find.text("@sam · Alpha"), findsNWidgets(2));
    expect(find.text(ReviewStrings.priorDeclines(2)), findsOneWidget);
    expect(find.text("Declined 1 time before here"), findsOneWidget);
    expect(_key("review-blocked-4"), findsOneWidget);

    // Row 3 is an older request of the same player and suit as row 2.
    expect(_key("review-restore-3"), findsNothing);
    expect(_key("review-restore-4"), findsOneWidget);
    expect(_key("review-unblock-4"), findsOneWidget);
    expect(_key("review-approve-3"), findsNothing);

    expect(_key("review-paused-5"), findsOneWidget);
    expect(
      tester
          .widget<FilledButton>(
            find.descendant(
              of: _key("review-approve-5"),
              matching: find.byType(FilledButton),
            ),
          )
          .onPressed,
      isNull,
    );
  });

  testWidgets("approve shows no success until the server confirms it, then "
      "a snackbar, and the list reads again", (tester) async {
    final app = await _openReview(
      tester,
      [
        _rows([_owner(id: 2)]),
        _rows([_owner(id: 2, state: "approved")]),
      ],
      setUp: (network) =>
          network.enqueueCatch(_action(2, "approve"), ConventionReply.stalled),
    );

    await app.tap("review-approve-2");
    expect(find.text("Pending"), findsOneWidget);
    expect(find.text(ReviewStrings.approved), findsNothing);

    app.network.releaseCatch(0, _approval(_owner(id: 2, state: "approved")));
    await app.settle();

    expect(find.text(ReviewStrings.approved), findsOneWidget);
    expect(find.text("Approved"), findsOneWidget);
    expect(app.network.catchCount(_action(2, "approve")), 1);
    expect(app.network.catchCount(_list), 2);
  });

  testWidgets("an action that ends after the owner left the screen still "
      "reads the list again and refreshes the counts", (tester) async {
    final app = await _openReview(
      tester,
      [
        _rows([_owner(id: 2)]),
        _rows([_owner(id: 2, state: "approved")]),
      ],
      setUp: (network) =>
          network.enqueueCatch(_action(2, "approve"), ConventionReply.stalled),
    );
    await app.tap("review-approve-2");
    final summaries = app.network.catchCount(_summary);

    await app.tap("nav-home");
    app.network.releaseCatch(0, _approval(_owner(id: 2, state: "approved")));
    await app.settle();

    expect(app.network.catchCount(_list), 2);
    expect(app.network.catchCount(_summary), greaterThan(summaries));
  });

  group("a refused or unknown action reads the list again, never repeats, "
      "and the next read clears its banner", () {
    final cases =
        <
          ({
            String label,
            String key,
            String request,
            ConventionReply reply,
            String banner,
          })
        >[
          (
            label: "another action won",
            key: "review-approve-2",
            request: _action(2, "approve"),
            reply: _error(409, "request_state_changed"),
            banner: ReviewStrings.changed,
          ),
          (
            label: "approval is paused",
            key: "review-approve-2",
            request: _action(2, "approve"),
            reply: _error(409, "approval_paused"),
            banner: ReviewStrings.paused,
          ),
          (
            label: "a catch already exists",
            key: "review-approve-2",
            request: _action(2, "approve"),
            reply: _error(409, "request_superseded"),
            banner: ReviewStrings.alreadyCaught,
          ),
          (
            label: "a newer request stops a restore",
            key: "review-restore-4",
            request: _action(4, "restore"),
            reply: _error(409, "request_superseded"),
            banner: ReviewStrings.cannotRestore,
          ),
          (
            label: "the review window closed",
            key: "review-approve-2",
            request: _action(2, "approve"),
            reply: _error(409, "review_window_closed"),
            banner: ReviewStrings.gone,
          ),
          (
            label: "cleanup deleted the request",
            key: "review-approve-2",
            request: _action(2, "approve"),
            reply: _error(404, "request_not_found"),
            banner: ReviewStrings.gone,
          ),
          (
            label: "the connection broke",
            key: "review-approve-2",
            request: _action(2, "approve"),
            reply: ConventionReply.brokenConnection,
            banner: ReviewStrings.unknown,
          ),
          (
            label: "a server error",
            key: "review-restore-4",
            request: _action(4, "restore"),
            reply: const ConventionReply(status: 503),
            banner: ReviewStrings.unknown,
          ),
        ];
    for (final c in cases) {
      testWidgets(c.label, (tester) async {
        final rows = _rows([
          _owner(id: 2),
          _owner(id: 4, state: "declined", handle: "kai"),
        ]);
        final app = await _openReview(tester, [
          rows,
          rows,
          rows,
        ], setUp: (network) => network.enqueueCatch(c.request, c.reply));

        await app.tap(c.key);

        expect(find.text(c.banner), findsOneWidget);
        expect(app.network.catchCount(c.request), 1);
        expect(app.network.catchCount(_list), 2);

        // The banner describes one action result, so a later read clears it
        // (#543).
        await tester.tap(find.text(UiStrings.tryAgain));
        await app.settle();

        expect(app.network.catchCount(_list), 3);
        expect(find.text(c.banner), findsNothing);
      });
    }
  });

  testWidgets("on a short screen, an approval that does not land scrolls "
      "the list up to its banner (#542)", (tester) async {
    final rows = _rows([
      for (var id = 1; id <= 8; id++) _owner(id: id, handle: "p$id"),
    ]);
    final app = await _openReview(
      tester,
      [rows, rows, rows],
      setUp: (network) => network.enqueueCatch(
        _action(8, "approve"),
        ConventionReply.brokenConnection,
      ),
    );
    tester.view.physicalSize = const Size(1080, 1500);
    await app.settle();
    final list = find
        .descendant(of: _key("review-list"), matching: find.byType(Scrollable))
        .first;
    final scroll = tester.state<ScrollableState>(list).position;
    await tester.scrollUntilVisible(
      _key("review-approve-8"),
      300,
      scrollable: list,
    );
    expect(scroll.pixels, greaterThan(0));

    await app.tap("review-approve-8");

    expect(scroll.pixels, 0);
    expect(find.text(ReviewStrings.unknown).hitTestable(), findsOneWidget);
  });

  testWidgets("a 403 reads the home state again", (tester) async {
    final app = await _openReview(
      tester,
      [
        _rows([_owner(id: 2)]),
      ],
      setUp: (network) => network.enqueueCatch(
        _action(2, "approve"),
        _error(403, "permission_denied"),
      ),
    );
    final before = app.network.count("GET /api/conventions/active/");

    await app.tap("review-approve-2");

    expect(
      app.network.count("GET /api/conventions/active/"),
      greaterThan(before),
    );
  });

  testWidgets("a plain decline offers Undo, which returns the request to "
      "waiting", (tester) async {
    final app = await _openReview(
      tester,
      [
        _rows([_owner(id: 2)]),
        _rows([_owner(id: 2, state: "declined")]),
        _rows([_owner(id: 2)]),
      ],
      setUp: (network) => network
        ..enqueueCatch(
          _action(2, "decline"),
          _one(_owner(id: 2, state: "declined")),
        )
        ..enqueueCatch(_action(2, "undo-decline"), _one(_owner(id: 2))),
    );

    // One press sends the decline (#639 G2).
    await app.tap("review-decline-2");

    expect(
      app.network.catchRequests
          .singleWhere((item) => item.request == _action(2, "decline"))
          .body,
      '{"block":false}',
    );
    expect(find.text(ReviewStrings.declined), findsOneWidget);
    await tester.tap(_key("review-undo"));
    await app.settle();

    expect(app.network.catchCount(_action(2, "undo-decline")), 1);
    expect(find.text("Pending"), findsOneWidget);
    // The undo time and the controller's keep-alive end.
    await tester.pump(const Duration(seconds: 11));
  });

  testWidgets("a decline with a block confirms the block and offers no "
      "Undo", (tester) async {
    final app = await _openReview(
      tester,
      [
        _rows([_owner(id: 2)]),
        _rows([_owner(id: 2, state: "declined", blocked: true)]),
      ],
      setUp: (network) => network.enqueueCatch(
        _action(2, "decline"),
        _one(_owner(id: 2, state: "declined", blocked: true)),
      ),
    );

    await app.tap("report-menu-review-2");
    expect(
      find.text(ReviewStrings.blockHelp("Alpha", "Test Con")),
      findsOneWidget,
    );
    await app.tap("review-decline-block-2");

    expect(
      app.network.catchRequests
          .singleWhere((item) => item.request == _action(2, "decline"))
          .body,
      '{"block":true}',
    );
    expect(find.text(ReviewStrings.blockedDone), findsOneWidget);
    expect(_key("review-undo"), findsNothing);
    expect(_key("review-blocked-2"), findsOneWidget);
    expect(_key("review-restore-2"), findsOneWidget);
  });

  testWidgets("Block player on a declined request adds the block, and its "
      "message replaces Undo (#639)", (tester) async {
    final app = await _openReview(
      tester,
      [
        _rows([_owner(id: 2)]),
        _rows([_owner(id: 2, state: "declined")]),
        _rows([_owner(id: 2, state: "declined", blocked: true)]),
      ],
      setUp: (network) => network
        ..enqueueCatch(
          _action(2, "decline"),
          _one(_owner(id: 2, state: "declined")),
        )
        ..enqueueCatch(
          _action(2, "decline"),
          _one(_owner(id: 2, state: "declined", blocked: true)),
        ),
    );
    await app.tap("review-decline-2");
    expect(_key("review-undo"), findsOneWidget);

    await _pick(app, "report-menu-review-2", "review-block-2");

    expect(
      [
        for (final item in app.network.catchRequests)
          if (item.request == _action(2, "decline")) item.body,
      ],
      ['{"block":false}', '{"block":true}'],
    );
    expect(find.text(ReviewStrings.blockedDone), findsOneWidget);
    expect(_key("review-undo"), findsNothing);
    expect(_key("review-restore-2"), findsOneWidget);
    expect(_key("review-unblock-2"), findsOneWidget);

    // The player is blocked now, so only the report action is left.
    await app.tap("report-menu-review-2");
    expect(_key("review-block-2"), findsNothing);
    expect(find.text(ReportStrings.reportPlayer), findsOneWidget);
    await tester.pump(const Duration(seconds: 11));
  });

  testWidgets("a double press on the three dots does not decline and block "
      "(#639)", (tester) async {
    final app = await _openReview(tester, [
      _rows([_owner(id: 2)]),
    ]);
    final dots = tester.getCenter(_key("report-menu-review-2"));

    await tester.tapAt(dots);
    await app.settle();
    expect(_key("review-decline-block-2"), findsOneWidget);
    await tester.tapAt(dots);
    await app.settle();

    expect(_key("review-decline-block-2"), findsNothing);
    expect(app.network.catchCount(_action(2, "decline")), 0);
  });

  for (final (name, id, available) in [
    ("both items", 2, true),
    // The server hides this player, so the menu has only the block item.
    ("only the block item", 4, false),
  ]) {
    testWidgets("at the bottom of a phone screen, a double press on the three "
        "dots of a menu with $name only closes the menu (#639)", (
      tester,
    ) async {
      final app = await _openReview(tester, [
        _rows([
          for (var other = 11; other <= 14; other++)
            _owner(id: other, handle: "p$other"),
          _owner(id: id, playerAvailable: available),
          for (var other = 15; other <= 18; other++)
            _owner(id: other, handle: "p$other"),
        ]),
      ]);
      tester.view
        ..physicalSize = const Size(360, 720)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.resetDevicePixelRatio);
      await app.settle();
      final menu = _key(
        available ? "report-menu-review-$id" : "review-menu-$id",
      );
      final item = _key("review-decline-block-$id");
      final list = find
          .descendant(
            of: _key("review-list"),
            matching: find.byType(Scrollable),
          )
          .first;
      await tester.scrollUntilVisible(menu, 50, scrollable: list);
      await app.settle();
      // Puts the dots right above the navigation bar, where the menu has no
      // room below them and covers them.
      final bar = tester.getTopLeft(_key("home-bar")).dy;
      final position = tester.state<ScrollableState>(list).position;
      position.jumpTo(position.pixels + tester.getRect(menu).bottom - bar + 4);
      await app.settle();
      final dots = tester.getCenter(menu);
      expect(dots.dy, greaterThan(bar - 60));

      for (final gap in [150, 300, 450]) {
        await tester.tapAt(dots);
        await tester.pump();
        await tester.pump(Duration(milliseconds: gap));
        expect(item, findsOneWidget, reason: "$gap ms");
        await tester.tapAt(dots);
        await app.settle();
        expect(item, findsNothing, reason: "$gap ms");
        expect(find.text(ReportStrings.prompt), findsNothing);
        expect(
          app.network.catchCount(_action(id, "decline")),
          0,
          reason: "$gap ms",
        );
      }

      // The menu works after the double press.
      await tester.tapAt(dots);
      await app.settle();
      await tester.tap(item);
      await app.settle();
      expect(app.network.catchCount(_action(id, "decline")), 1);
    });
  }

  testWidgets("the menu offers no block on an older or an approved request, "
      "and only the block for a player that is not available (#639)", (
    tester,
  ) async {
    final app = await _openReview(tester, [
      _rows([
        _owner(id: 5, playerAvailable: false),
        _owner(id: 4, state: "approved", handle: "kai"),
        _owner(id: 3),
        _owner(id: 2, state: "declined"),
      ]),
    ]);

    for (final id in [2, 4]) {
      await app.tap("report-menu-review-$id");
      expect(find.text(ReportStrings.reportPlayer), findsOneWidget);
      expect(find.text(ReviewStrings.blockPlayer), findsNothing);
      expect(find.text(ReviewStrings.declineAndBlock), findsNothing);
      await tester.tapAt(const Offset(1, 1));
      await app.settle();
    }

    await app.tap("review-menu-5");
    expect(_key("review-decline-block-5"), findsOneWidget);
    expect(find.text(ReportStrings.reportPlayer), findsNothing);
  });

  testWidgets("while one action runs, every other action is off (#639)", (
    tester,
  ) async {
    final app = await _openReview(
      tester,
      [
        _rows([
          _owner(id: 2),
          _owner(id: 3, handle: "kai"),
          _owner(id: 4, state: "declined", handle: "ash", blocked: true),
        ]),
      ],
      setUp: (network) =>
          network.enqueueCatch(_action(2, "approve"), ConventionReply.stalled),
    );
    await app.tap("review-approve-2");

    for (final key in [
      "review-decline-2",
      "review-approve-3",
      "review-decline-3",
      "review-restore-4",
      "review-unblock-4",
    ]) {
      expect(
        tester
            .widget<FilledButton>(
              find.descendant(
                of: _key(key),
                matching: find.byType(FilledButton),
              ),
            )
            .onPressed,
        isNull,
        reason: key,
      );
    }
    await _pick(app, "report-menu-review-3", "review-decline-block-3");
    expect(app.network.catchCount(_action(3, "decline")), 0);
    app.network.releaseCatch(0, _approval(_owner(id: 2, state: "approved")));
    await app.settle();
  });

  testWidgets("Decline and Approve have equal widths and a wide gap, and "
      "stack in the same order at large text (#639)", (tester) async {
    final app = await _openReview(tester, [
      _rows([_owner(id: 2)]),
    ]);
    tester.view.physicalSize = const Size(1080, 2400);
    await app.settle();
    var decline = tester.getRect(_key("review-decline-2"));
    var approve = tester.getRect(_key("review-approve-2"));
    expect(approve.left - decline.right, TokenSpacing.lg);
    expect(approve.width, decline.width);

    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await app.settle();
    decline = tester.getRect(_key("review-decline-2"));
    approve = tester.getRect(_key("review-approve-2"));
    expect(approve.top - decline.bottom, TokenSpacing.lg);
    expect(approve.width, decline.width);
  });

  testWidgets("each tab counts its waiting requests, and Sent has its count "
      "before it opens (#639)", (tester) async {
    String sent(int id, String state) =>
        '{"id": $id, "fursuit": {"id": 9, '
        '"tailtag_id": "00000000-0000-4000-8000-000000000009", '
        '"available": true, "name": "Beta", "photo_url": null}, '
        '"convention_id": 10, "state": "$state", '
        '"requested_at": "2026-11-09T15:00:00Z", '
        '"review_deadline_at": "2026-11-13T05:00:00Z"}';
    const sentList = "GET /api/catches/requests/";
    final app = await _openReview(
      tester,
      [
        _rows([_owner(id: 2)]),
      ],
      setUp: (network) => network.enqueueCatch(
        sentList,
        _rows([sent(6, "pending"), sent(7, "pending"), sent(8, "approved")]),
      ),
    );

    expect(_key("review-row-2"), findsOneWidget);
    expect(find.text("Received · 2"), findsOneWidget);
    expect(find.text("Sent · 2"), findsOneWidget);
    expect(app.network.catchCount(sentList), 1);

    // A return to the app reads only the list that shows (#572).
    app.container.read(foregroundSignalProvider.notifier).fire();
    await app.settle();
    expect(app.network.catchCount(sentList), 1);

    // The queue is empty now, so the next read answers no request.
    await _openTab(app, CatchStrings.requestsSent);
    expect(find.text("Sent"), findsOneWidget);
    expect(app.network.catchCount(sentList), 2);
  });

  testWidgets("Undo closes 10 seconds after the app sent the decline, even "
      "when the answer came late", (tester) async {
    final app = await _openReview(
      tester,
      [
        _rows([_owner(id: 2)]),
        _rows([_owner(id: 2, state: "declined")]),
      ],
      setUp: (network) =>
          network.enqueueCatch(_action(2, "decline"), ConventionReply.stalled),
    );

    await app.tap("review-decline-2");
    // [AppHarness.tap] settles for about 1.6 seconds after the tap. The
    // answer arrives about 3 seconds after the app sent the decline.
    await tester.pump(const Duration(milliseconds: 1400));
    app.network.releaseCatch(0, _one(_owner(id: 2, state: "declined")));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(_key("review-undo"), findsOneWidget);

    // 9 seconds after the send, Undo still shows.
    await tester.pump(const Duration(milliseconds: 5500));
    expect(_key("review-undo"), findsOneWidget);

    // Past 10 seconds, the snackbar is gone.
    await tester.pump(const Duration(milliseconds: 1500));
    await tester.pump(const Duration(seconds: 1));
    expect(_key("review-undo"), findsNothing);
    // The controller's keep-alive runs 10 seconds from the late answer.
    await tester.pump(const Duration(seconds: 3));
  });

  testWidgets("Undo after the server's limit shows the restore hint", (
    tester,
  ) async {
    final declined = _rows([_owner(id: 2, state: "declined")]);
    final app = await _openReview(
      tester,
      [
        _rows([_owner(id: 2)]),
        declined,
        declined,
      ],
      setUp: (network) => network
        ..enqueueCatch(
          _action(2, "decline"),
          _one(_owner(id: 2, state: "declined")),
        )
        ..enqueueCatch(_action(2, "undo-decline"), _error(409, "undo_expired")),
    );

    await app.tap("review-decline-2");
    await tester.tap(_key("review-undo"));
    await app.settle();

    expect(find.text(ReviewStrings.tooLateToUndo), findsOneWidget);
    expect(_key("review-restore-2"), findsOneWidget);
    await tester.pump(const Duration(seconds: 11));
  });

  testWidgets("restore and remove block confirm with a snackbar", (
    tester,
  ) async {
    final blocked = _owner(id: 4, state: "declined", blocked: true, prior: 1);
    final app = await _openReview(
      tester,
      [
        _rows([blocked]),
        _rows([_owner(id: 4, blocked: true)]),
        _rows([_owner(id: 4)]),
      ],
      setUp: (network) => network
        ..enqueueCatch(
          _action(4, "restore"),
          _one(_owner(id: 4, blocked: true)),
        )
        ..enqueueCatch(
          _unblock(4),
          const ConventionReply(status: 204, body: ""),
        ),
    );

    expect(find.text(ReviewStrings.priorDeclines(1)), findsOneWidget);

    await app.tap("review-restore-4");
    expect(find.text(ReviewStrings.restored), findsOneWidget);
    expect(find.text("Pending"), findsOneWidget);
    // The list read after the restore gives the new count.
    expect(find.text(ReviewStrings.priorDeclines(1)), findsNothing);

    await app.tap("review-unblock-4");
    expect(find.text(ReviewStrings.unblocked), findsOneWidget);
    expect(app.network.catchCount(_unblock(4)), 1);
    expect(_key("review-unblock-4"), findsNothing);
  });

  testWidgets("with catch review off, the home row hides and the review "
      "screen says so", (tester) async {
    tester.view.physicalSize = const Size(1200, 7200);
    addTearDown(tester.view.resetPhysicalSize);
    final convention = conventionJson(reviewOpen: true);
    const off = ConventionReply(status: 404, body: '{"detail": "x"}');
    final network = ScriptedNetwork.withConventions(
      [200],
      const [],
      selections: [
        ConventionReply.selection(enrollmentJson(convention: convention)),
      ],
    );
    for (var i = 0; i < 4; i++) {
      network
        ..enqueueCatch(_summary, off)
        ..enqueueCatch(_list, off);
    }
    final app = await pumpApp(
      tester,
      session: FakeAuthSession(initial: const AuthSignedIn()),
      network: network,
    );
    expect(app.network.catchCount(_summary), greaterThan(0));
    expect(_key("home-review"), findsNothing);

    app.container.read(routerProvider).go(AppPaths.review);
    await app.settle();

    expect(find.text(ReviewStrings.serviceOff), findsOneWidget);
    expect(find.text("Catch requests"), findsOneWidget);

    app.container.read(routerProvider).go(AppPaths.requestsReceived);
    await app.settle();
    expect(_key("requests-tabs"), findsNothing);
    expect(_key("requests-list"), findsOneWidget);
  });

  testWidgets("the home row and nav badge hide when nothing waits", (
    tester,
  ) async {
    final app = await pumpApp(
      tester,
      session: FakeAuthSession(initial: const AuthSignedIn()),
      network: ScriptedNetwork([200]),
    );
    expect(app.network.catchCount(_summary), greaterThan(0));
    expect(_key("home-review"), findsNothing);
    expect(
      tester.widget<Badge>(_key("nav-requests-badge")).isLabelVisible,
      isFalse,
    );
  });

  testWidgets("the nav badge shows pending count and Requests defaults to "
      "Received when pending reviews exist", (tester) async {
    final convention = conventionJson(reviewOpen: true);
    final network = ScriptedNetwork.withConventions(
      [200],
      const [],
      selections: [
        ConventionReply.selection(enrollmentJson(convention: convention)),
      ],
    );
    for (var i = 0; i < 6; i++) {
      network
        ..enqueueEnrollments(
          ConventionReply.list([enrollmentJson(convention: convention)]),
        )
        ..enqueueCatch(_summary, _count(3));
    }
    network.enqueueCatch(_list, _rows([_owner(id: 2)]));
    final app = await pumpApp(
      tester,
      session: FakeAuthSession(initial: const AuthSignedIn()),
      network: network,
    );

    final badge = tester.widget<Badge>(_key("nav-requests-badge"));
    expect(badge.isLabelVisible, isTrue);
    expect(find.text("3"), findsOneWidget);

    await app.tap("nav-requests");
    expect(find.text("Received · 3"), findsOneWidget);
    expect(find.text("Sam"), findsOneWidget);

    await _openTab(app, CatchStrings.requestsSent);
    expect(_key("requests-list"), findsOneWidget);
  });

  testWidgets("an account change shows no request of the previous player, "
      "and a late list changes nothing", (tester) async {
    final app = await _openReview(tester, [
      _rows([_owner(id: 2)]),
      ConventionReply.stalled,
    ]);
    expect(find.text("Sam"), findsOneWidget);
    // A foreground return reads the list again, and that read stalls.
    tester.binding
      ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
      ..handleAppLifecycleStateChanged(AppLifecycleState.hidden)
      ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
      ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await app.settle();

    app.session.emit(const AuthSignedOut());
    await app.settle();
    app.network.releaseCatch(0, _rows([_owner(id: 2)]));
    await app.settle();
    expect(app.path, AppPaths.access);

    app.network
      ..enqueue(200)
      ..enqueueCatch(_list, _rows([_owner(id: 7, name: "Robin")]));
    app.session.emit(const AuthSignedIn());
    await app.settle();
    app.container.read(routerProvider).go(AppPaths.review);
    await app.settle();

    expect(find.text("Robin"), findsOneWidget);
    expect(find.text("Sam"), findsNothing);
  });

  testWidgets("an account change clears the counts of the previous player", (
    tester,
  ) async {
    final convention = conventionJson(reviewOpen: true);
    final network = ScriptedNetwork.withConventions(
      [200, 200],
      const [],
      selections: [
        ConventionReply.selection(enrollmentJson(convention: convention)),
      ],
    )..enqueueCatch(_summary, _count(2));
    final app = await pumpApp(
      tester,
      session: FakeAuthSession(initial: const AuthSignedIn()),
      network: network,
    );
    expect(find.text(ReviewStrings.toReview(2)), findsOneWidget);

    app.session.emit(const AuthSignedOut());
    await app.settle();
    app.session.emit(const AuthSignedIn());
    await app.settle();

    expect(app.path, AppPaths.home);
    expect(_key("home-review"), findsNothing);
  });

  testWidgets("Undo does nothing after the player signed out", (tester) async {
    final app = await _openReview(
      tester,
      [
        _rows([_owner(id: 2)]),
        _rows([_owner(id: 2, state: "declined")]),
      ],
      setUp: (network) => network.enqueueCatch(
        _action(2, "decline"),
        _one(_owner(id: 2, state: "declined")),
      ),
    );
    await app.tap("review-decline-2");
    expect(_key("review-undo"), findsOneWidget);

    app.session.emit(const AuthSignedOut());
    await tester.pump();
    await tester.tap(_key("review-undo"), warnIfMissed: false);
    await app.settle();

    expect(app.network.catchCount(_action(2, "undo-decline")), 0);
    await tester.pump(const Duration(seconds: 11));
  });

  testWidgets("the home row and the card menu stay usable at 200% text "
      "scale", (tester) async {
    final semantics = tester.ensureSemantics();
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    Future<void> meetsGuidelines() async {
      expect(tester.takeException(), isNull);
      for (final guideline in [
        androidTapTargetGuideline,
        iOSTapTargetGuideline,
        textContrastGuideline,
        labeledTapTargetGuideline,
      ]) {
        await expectLater(tester, meetsGuideline(guideline));
      }
    }

    final app = await _openReview(
      tester,
      [
        _rows([_owner(id: 2)]),
      ],
      onHome: (_) async {
        expectHoldsText(tester, _key("home-review"), [
          find.text(ReviewStrings.toReview(2)),
        ]);
        await meetsGuidelines();
      },
    );

    await app.tap("report-menu-review-2");
    expectHoldsText(tester, _key("review-decline-block-2"), [
      find.text(ReviewStrings.declineAndBlock),
      find.text(ReviewStrings.blockHelp("Alpha", "Test Con")),
    ]);
    await meetsGuidelines();
    expect(
      tester.semantics.simulatedAccessibilityTraversal().map(
        (node) => node.getSemanticsData().label,
      ),
      containsAllInOrder([
        allOf(
          contains(ReviewStrings.declineAndBlockFor("Sam", "Alpha")),
          contains(ReviewStrings.blockHelp("Alpha", "Test Con")),
        ),
        contains(ReportStrings.reportNamed("@sam")),
      ]),
    );
    semantics.dispose();
  });

  testWidgets("the review screen stays usable at 200% text scale, and each "
      "row reads as one node", (tester) async {
    final semantics = tester.ensureSemantics();
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await _openReview(tester, [
      _rows([_owner(id: 2, prior: 1, blocked: true)]),
    ]);

    expect(tester.takeException(), isNull);
    for (final guideline in [
      androidTapTargetGuideline,
      iOSTapTargetGuideline,
      textContrastGuideline,
      labeledTapTargetGuideline,
    ]) {
      await expectLater(tester, meetsGuideline(guideline));
    }
    final labels = tester.semantics
        .simulatedAccessibilityTraversal()
        .map((node) => node.getSemanticsData())
        .map((data) => data.label.isEmpty ? data.tooltip : data.label)
        .toList();
    expect(
      labels,
      containsAllInOrder([
        startsWith("Test Con"),
        allOf(
          startsWith("Sam, @sam, Alpha, Test Con, "),
          contains("Pending, Declined 1 time before here, Blocked"),
        ),
        contains(ReportStrings.moreFor("@sam")),
        contains("Decline Sam's catch of Alpha"),
        contains("Approve Sam's catch of Alpha"),
        contains("Remove block of Sam for Alpha"),
      ]),
    );
    semantics.dispose();
  });

  testWidgets("reopening the Home review action reapplies Received after "
      "switching to Sent", (tester) async {
    final app = await _openReview(
      tester,
      [
        _rows([_owner(id: 2)]),
        _rows([_owner(id: 2)]),
      ],
      setUp: (network) => network.enqueueCatch(
        "GET /api/catches/requests/",
        const ConventionReply(body: '{"results": []}'),
      ),
    );

    expect(_key("review-row-2"), findsOneWidget);

    await _openTab(app, CatchStrings.requestsSent);
    expect(_key("requests-empty"), findsOneWidget);

    await app.tap("nav-home");
    await app.tap("home-review");

    expect(_key("review-row-2"), findsOneWidget);
    expect(_key("requests-empty"), findsNothing);
  });

  testWidgets("the default tab stays after the owner reviews the last waiting "
      "request, also when the owner opens the section again (#639)", (
    tester,
  ) async {
    final convention = conventionJson(reviewOpen: true);
    final network = ScriptedNetwork.withConventions(
      [200],
      const [],
      selections: [
        ConventionReply.selection(enrollmentJson(convention: convention)),
      ],
    );
    for (var i = 0; i < 8; i++) {
      network.enqueueEnrollments(
        ConventionReply.list([enrollmentJson(convention: convention)]),
      );
    }
    // The home and the opened section read the count before the approval.
    // Every later summary read answers 0.
    network
      ..enqueueCatch(_summary, _count(1))
      ..enqueueCatch(_summary, _count(1))
      ..enqueueCatch(_summary, _count(1))
      ..enqueueCatch(_list, _rows([_owner(id: 2)]))
      ..enqueueCatch(_list, _rows([_owner(id: 2, state: "approved")]))
      ..enqueueCatch(
        _action(2, "approve"),
        _approval(_owner(id: 2, state: "approved")),
      );
    final app = await pumpApp(
      tester,
      session: FakeAuthSession(initial: const AuthSignedIn()),
      network: network,
    );
    // The section opens with no tab in its link.
    await app.tap("nav-requests");
    expect(_key("review-row-2"), findsOneWidget);
    while (app.network.catchCount(_summary) < 3) {
      await app.container.read(pendingSummaryProvider.notifier).read();
    }

    await app.tap("review-approve-2");

    expect(app.container.read(pendingSummaryProvider).summary?.pendingCount, 0);
    expect(_key("review-row-2"), findsOneWidget);
    expect(_key("requests-list"), findsNothing);

    // A press on the icon of the open section, and a return to it.
    app.network
      ..enqueueCatch(_list, _rows([_owner(id: 2, state: "approved")]))
      ..enqueueCatch(_list, _rows([_owner(id: 2, state: "approved")]));
    await app.tap("nav-requests");
    expect(_key("review-row-2"), findsOneWidget);
    await app.tap("nav-home");
    await app.tap("nav-requests");
    expect(_key("review-row-2"), findsOneWidget);
  });

  testWidgets("a press on Sent counts as a choice before the count is known "
      "(#639)", (tester) async {
    final convention = conventionJson(reviewOpen: true);
    final network = ScriptedNetwork.withConventions(
      [200],
      const [],
      selections: [
        ConventionReply.selection(enrollmentJson(convention: convention)),
      ],
    );
    // The first summary reads fail, so the count stays unknown.
    for (var i = 0; i < 6; i++) {
      network.enqueueCatch(_summary, ConventionReply.brokenConnection);
    }
    final app = await pumpApp(
      tester,
      session: FakeAuthSession(initial: const AuthSignedIn()),
      network: network,
    );
    await app.tap("nav-requests");
    expect(_key("requests-list"), findsOneWidget);
    await _openTab(app, CatchStrings.requestsSent);

    while (app.container.read(pendingSummaryProvider).summary == null) {
      network.enqueueCatch(_summary, _count(1));
      await app.container.read(pendingSummaryProvider.notifier).read();
    }
    await app.settle();

    expect(_tab("Received \u00b7"), findsOneWidget);
    expect(_key("requests-list"), findsOneWidget);
  });

  group("Requests opens while the kept count is an old 0", () {
    /// The app on Requests. The home read a count of 0, and the reads that
    /// the open section sent still wait for their answer.
    Future<AppHarness> open(WidgetTester tester) async {
      final convention = conventionJson(reviewOpen: true);
      final network = ScriptedNetwork.withConventions(
        [200],
        const [],
        selections: [
          ConventionReply.selection(enrollmentJson(convention: convention)),
        ],
      );
      // Every summary read before the section opens answers 0.
      final app = await pumpApp(
        tester,
        session: FakeAuthSession(initial: const AuthSignedIn()),
        network: network,
      );
      expect(
        app.container.read(pendingSummaryProvider).summary?.pendingCount,
        0,
      );
      final before = network.catchCount(_summary);
      for (var i = 0; i < 2; i++) {
        network.enqueueCatch(_summary, ConventionReply.stalled);
      }
      await app.tap("nav-requests");
      expect(network.catchCount(_summary), before + 2);
      expect(_key("requests-list"), findsOneWidget);
      return app;
    }

    /// Answers the reads of the open section with [count].
    Future<void> answer(AppHarness app, int count) async {
      for (var i = 0; i < 2; i++) {
        app.network.releaseCatch(i, _count(count));
      }
      await app.settle();
    }

    /// Reads the count again after the section opened.
    Future<void> readAgain(AppHarness app, int count) async {
      app.network.enqueueCatch(_summary, _count(count));
      await app.container.read(pendingSummaryProvider.notifier).read();
      await app.settle();
      expect(
        app.container.read(pendingSummaryProvider).summary?.pendingCount,
        count,
      );
    }

    testWidgets("a new request selects Received, and a later count of 0 "
        "keeps it", (tester) async {
      final app = await open(tester);
      // The Received list reads the count again after its own read.
      app.network
        ..enqueueCatch(_list, _rows([_owner(id: 2)]))
        ..enqueueCatch(_summary, _count(1));

      await answer(app, 1);
      expect(_tab("Received \u00b7 1"), findsOneWidget);
      expect(_key("review-row-2"), findsOneWidget);
      expect(_key("requests-list"), findsNothing);
      expect(
        tester.widget<TailTagTabs>(_key("requests-tabs")).controller?.index,
        0,
      );

      await readAgain(app, 0);
      expect(_key("review-row-2"), findsOneWidget);
      expect(_key("requests-list"), findsNothing);
    });

    testWidgets("a new count of 0 keeps Sent, also when a request arrives "
        "later", (tester) async {
      final app = await open(tester);

      await answer(app, 0);
      expect(_key("requests-list"), findsOneWidget);

      await readAgain(app, 1);
      expect(_tab("Received \u00b7 1"), findsOneWidget);
      expect(_key("requests-list"), findsOneWidget);
    });

    testWidgets("a press on Sent before the new count keeps Sent", (
      tester,
    ) async {
      final app = await open(tester);
      await _openTab(app, CatchStrings.requestsSent);

      await answer(app, 1);
      expect(_tab("Received \u00b7 1"), findsOneWidget);
      expect(_key("requests-list"), findsOneWidget);
    });

    testWidgets("a touch on the Sent list before the new count keeps Sent", (
      tester,
    ) async {
      final app = await open(tester);
      await tester.drag(_key("requests-list"), const Offset(0, -40));
      await app.settle();

      await answer(app, 1);
      expect(_tab("Received \u00b7 1"), findsOneWidget);
      expect(_key("requests-list"), findsOneWidget);
    });
  });

  group("a return to Requests from another section", () {
    /// The app on Sent, which it picked because no request waited.
    Future<AppHarness> openOnSent(WidgetTester tester) async {
      final convention = conventionJson(reviewOpen: true);
      final app = await pumpApp(
        tester,
        session: FakeAuthSession(initial: const AuthSignedIn()),
        network: ScriptedNetwork.withConventions(
          [200],
          const [],
          selections: [
            ConventionReply.selection(enrollmentJson(convention: convention)),
          ],
        ),
      );
      await app.tap("nav-requests");
      expect(_key("requests-list"), findsOneWidget);
      return app;
    }

    /// Leaves Requests. Then a request arrives, and the player returns.
    Future<void> returnWithRequest(AppHarness app) async {
      await app.tap("nav-home");
      app.network
        ..enqueueCatch(_list, _rows([_owner(id: 2)]))
        // The return reads the count, and the Received list reads it again.
        ..enqueueCatch(_summary, _count(1))
        ..enqueueCatch(_summary, _count(1));
      await app.tap("nav-requests");
      expect(_tab("Received \u00b7 1"), findsOneWidget);
    }

    testWidgets("selects Received when a request waits, also after a touch on "
        "the Sent list", (tester) async {
      final app = await openOnSent(tester);
      await tester.drag(_key("requests-list"), const Offset(0, -40));
      await app.settle();

      await returnWithRequest(app);
      expect(_key("review-row-2"), findsOneWidget);
      expect(_key("requests-list"), findsNothing);
      expect(
        tester.widget<TailTagTabs>(_key("requests-tabs")).controller?.index,
        0,
      );
      expect(app.network.catchCount(_list), 1);
    });

    testWidgets("selects Received at once when the app knows that a request "
        "waits", (tester) async {
      final app = await openOnSent(tester);
      await app.tap("nav-home");
      app.network.enqueueCatch(_summary, _count(1));
      await app.container.read(pendingSummaryProvider.notifier).read();
      await app.settle();

      app.network
        ..enqueueCatch(_list, _rows([_owner(id: 2)]))
        ..enqueueCatch(_summary, ConventionReply.stalled)
        ..enqueueCatch(_summary, ConventionReply.stalled);
      await app.tap("nav-requests");
      expect(_key("review-row-2"), findsOneWidget);

      // A new count of 0 does not move the player back.
      app.network
        ..releaseCatch(0, _count(0))
        ..releaseCatch(1, _count(0));
      await app.settle();
      expect(_tab("Received \u00b7"), findsNothing);
      expect(_key("review-row-2"), findsOneWidget);
    });

    testWidgets("keeps Sent after the player pressed Sent", (tester) async {
      final app = await openOnSent(tester);
      await _openTab(app, CatchStrings.requestsSent);

      await returnWithRequest(app);
      expect(_key("requests-list"), findsOneWidget);
      expect(_key("review-row-2"), findsNothing);
    });

    testWidgets("keeps Sent after the player pressed Sent on a link to Sent", (
      tester,
    ) async {
      final app = await openOnSent(tester);
      app.container.read(routerProvider).go(AppPaths.requestsSent);
      await app.settle();
      await _openTab(app, CatchStrings.requestsSent);

      await returnWithRequest(app);
      expect(_key("requests-list"), findsOneWidget);
    });

    testWidgets("selects Received after a link to Sent, and the same link "
        "selects Sent again", (tester) async {
      final app = await openOnSent(tester);
      // A press on Received ends an earlier press on Sent.
      await _openTab(app, CatchStrings.requestsSent);
      app.network.enqueueCatch(_list, _rows(const []));
      await _openTab(app, CatchStrings.requestsReceived);
      await app.tap("nav-home");
      app.container.read(routerProvider).go(AppPaths.requestsSent);
      await app.settle();
      expect(_key("requests-list"), findsOneWidget);

      await returnWithRequest(app);
      expect(_key("review-row-2"), findsOneWidget);

      await app.tap("nav-home");
      app.container.read(routerProvider).go(AppPaths.requestsSent);
      await app.settle();
      expect(_key("requests-list"), findsOneWidget);
    });

    testWidgets("keeps Sent when no request waits, also when one arrives "
        "later", (tester) async {
      final app = await openOnSent(tester);
      await app.tap("nav-home");
      await app.tap("nav-requests");
      expect(_key("requests-list"), findsOneWidget);

      app.network.enqueueCatch(_summary, _count(1));
      await app.container.read(pendingSummaryProvider.notifier).read();
      await app.settle();
      expect(_tab("Received \u00b7 1"), findsOneWidget);
      expect(_key("requests-list"), findsOneWidget);
    });

    testWidgets("is not a press on the icon of the open section", (
      tester,
    ) async {
      final app = await openOnSent(tester);
      app.network.enqueueCatch(_summary, _count(1));
      await app.tap("nav-requests");
      expect(_tab("Received \u00b7 1"), findsOneWidget);
      expect(_key("requests-list"), findsOneWidget);
    });
  });

  testWidgets("while Received shows, a return to the app and to the section "
      "keeps the withdrawal banner of Sent for the player (#543, #639)", (
    tester,
  ) async {
    const sentList = "GET /api/catches/requests/";
    const sent =
        '{"id": 6, "fursuit": {"id": 9, '
        '"tailtag_id": "00000000-0000-4000-8000-000000000009", '
        '"available": true, "name": "Beta", "photo_url": null}, '
        '"convention_id": 10, "state": "pending", '
        '"requested_at": "2026-11-09T15:00:00Z", '
        '"review_deadline_at": "2026-11-13T05:00:00Z"}';
    final app = await _openReview(
      tester,
      [
        for (var i = 0; i < 6; i++) _rows([_owner(id: 2)]),
      ],
      setUp: (network) => network
        ..enqueueCatch(sentList, _rows([sent]))
        ..enqueueCatch(sentList, _rows([sent]))
        ..enqueueCatch(sentList, ConventionReply.brokenConnection)
        ..enqueueCatch(sentList, _rows([sent]))
        ..enqueueCatch(
          "POST /api/catches/requests/6/withdraw/",
          ConventionReply.brokenConnection,
        ),
    );
    await _openTab(app, CatchStrings.requestsSent);
    await app.tap("request-withdraw-6");
    await app.tap("withdraw-confirm");
    expect(app.network.catchCount(sentList), 3);
    expect(find.text(CatchStrings.withdrawUnknown), findsNothing);

    await _openTab(app, CatchStrings.requestsReceived);
    app.container.read(foregroundSignalProvider.notifier).fire();
    await app.settle();
    await app.tap("nav-home");
    await app.tap("nav-requests");
    expect(app.network.catchCount(sentList), 3);

    await _openTab(app, CatchStrings.requestsSent);
    expect(app.network.catchCount(sentList), 4);
    expect(find.text(CatchStrings.withdrawUnknown), findsOneWidget);
  });

  testWidgets("Requests Received keeps its list across Sent/Received switches "
      "and reopens, suppresses off-screen foreground reads, and keeps rows on "
      "a failed refresh (#572)", (tester) async {
    final app = await _openReview(
      tester,
      [
        _rows([_owner(id: 2)]),
      ],
      setUp: (network) => network.enqueueCatch(
        "GET /api/catches/requests/",
        const ConventionReply(body: '{"results": []}'),
      ),
    );
    expect(find.text("Sam"), findsOneWidget);
    expect(app.network.catchCount(_list), 1);

    await _openTab(app, CatchStrings.requestsSent);
    app.container.read(foregroundSignalProvider.notifier).fire();
    await app.settle();
    expect(app.network.catchCount(_list), 1);

    app.network.enqueueCatch(_list, ConventionReply.stalled);
    await _openTab(app, CatchStrings.requestsReceived);

    expect(find.text("Sam"), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(app.network.catchCount(_list), 2);

    app.network.releaseCatch(0, _rows([_owner(id: 3, name: "Jordan")]));
    await app.settle();

    expect(find.text("Jordan"), findsOneWidget);
    expect(find.text("Sam"), findsNothing);

    await app.tap("nav-home");
    app.network.enqueueCatch(_list, ConventionReply.stalled);
    await app.tap("nav-requests");

    expect(find.text("Jordan"), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);

    app.network.releaseCatch(1, const ConventionReply(status: 500));
    await app.settle();

    expect(find.text("Jordan"), findsOneWidget);
    expect(_key("review-banner"), findsOneWidget);
  });

  testWidgets("per-suit ReviewScreen stays auto-disposing on close (#572)", (
    tester,
  ) async {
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
      network
        ..enqueueEnrollments(
          ConventionReply.list([enrollmentJson(convention: convention)]),
        )
        ..enqueueCatch(_summary, _count(2));
    }
    const suitList = ConventionReply(
      body:
          '[{"id": 5, '
          '"tailtag_id": "00000000-0000-4000-8000-000000000005", '
          '"name": "Alpha", "bio": "", "photo_url": "https://media.test/5.jpg", '
          '"is_enabled": true, "catch_approval_mode": "manual"}]',
    );
    network
      ..enqueueSuit("GET /api/fursuits/", suitList)
      ..enqueueSuit("GET /api/fursuits/", suitList)
      ..enqueueSuit(
        "GET /api/conventions/10/fursuit-activations/",
        const ConventionReply(body: "[]"),
      )
      ..enqueueSuit(
        "GET /api/conventions/10/fursuit-activations/",
        const ConventionReply(body: "[]"),
      )
      ..enqueueCatch(_list, _rows([_owner(id: 2)]));
    final app = await pumpApp(
      tester,
      session: FakeAuthSession(initial: const AuthSignedIn()),
      network: network,
    );

    await app.tap("nav-suits");
    await app.tap("suit-row-5");
    await app.tap("suit-review");
    expect(find.text("Sam"), findsOneWidget);
    expect(app.container.read(reviewControllerProvider(5).exists), isTrue);

    app.container.read(routerProvider).pop();
    await app.settle();
    expect(app.container.read(reviewControllerProvider(5).exists), isFalse);
  });

  testWidgets(
    "Requests Received preserves #543 banner across Sent/Received "
    "switches, survives picker cancel, and clears on convention change (#572)",
    (tester) async {
      tester.view.physicalSize = const Size(1200, 7200);
      addTearDown(tester.view.resetPhysicalSize);
      final con10 = conventionJson(reviewOpen: true);
      final con11 = conventionJson(id: 11, name: "Other Con", reviewOpen: true);
      final enroll10 = enrollmentJson(convention: con10);
      final enroll11 = enrollmentJson(
        id: 8,
        convention: con11,
        selected: false,
      );
      final network = ScriptedNetwork.withConventions(
        [200],
        const [],
        selections: [ConventionReply.selection(enroll10)],
        conventions: [
          ConventionReply.list([con10, con11]),
          ConventionReply.list([con10, con11]),
        ],
        enrollments: [
          for (var i = 0; i < 8; i++)
            ConventionReply.list([enroll10, enroll11]),
        ],
        writes: [
          ConventionReply.selection(enrollmentJson(id: 8, convention: con11)),
        ],
      );
      for (var i = 0; i < 8; i++) {
        network.enqueueCatch(_summary, _count(2));
      }
      network
        ..enqueueCatch(_list, _rows([_owner(id: 2)]))
        ..enqueueCatch(_list, ConventionReply.brokenConnection)
        ..enqueueCatch(_list, _rows([_owner(id: 2, state: "approved")]))
        ..enqueueCatch(_list, _rows([_owner(id: 2, state: "approved")]))
        ..enqueueCatch(_action(2, "approve"), ConventionReply.brokenConnection)
        ..enqueueCatch(
          "GET /api/catches/requests/",
          const ConventionReply(body: '{"results": []}'),
        );
      final app = await pumpApp(
        tester,
        session: FakeAuthSession(initial: const AuthSignedIn()),
        network: network,
      );
      await app.tap("home-review");

      await app.tap("review-approve-2");
      expect(find.text(ReviewStrings.unknown), findsNothing);

      await _openTab(app, CatchStrings.requestsSent);
      await _openTab(app, CatchStrings.requestsReceived);
      expect(find.text(ReviewStrings.unknown), findsOneWidget);

      await _openTab(app, CatchStrings.requestsSent);
      await _openTab(app, CatchStrings.requestsReceived);
      expect(find.text(ReviewStrings.unknown), findsNothing);

      // Picker cancel keeps reviewControllerProvider(null); convention change
      // clears it.
      await app.tap("nav-home");
      await app.tap("convention-change");
      await app.tap("conventions-close");
      expect(app.container.read(reviewControllerProvider(null).exists), isTrue);

      await app.tap("convention-change");
      await app.tap("convention-action-11");
      expect(app.path, AppPaths.home);
      expect(
        app.container.read(reviewControllerProvider(null).exists),
        isFalse,
      );
    },
  );

  testWidgets("an in-flight review action from before a convention change is "
      "dropped and does not clear a newer action (#572)", (tester) async {
    tester.view.physicalSize = const Size(1200, 7200);
    addTearDown(tester.view.resetPhysicalSize);
    final con10 = conventionJson(reviewOpen: true);
    final con11 = conventionJson(id: 11, name: "Other Con", reviewOpen: true);
    final enroll10 = enrollmentJson(convention: con10);
    final enroll11 = enrollmentJson(id: 8, convention: con11, selected: false);
    final network = ScriptedNetwork.withConventions(
      [200],
      const [],
      selections: [ConventionReply.selection(enroll10)],
      conventions: [
        ConventionReply.list([con10, con11]),
      ],
      enrollments: [
        for (var i = 0; i < 8; i++) ConventionReply.list([enroll10, enroll11]),
      ],
      writes: [
        ConventionReply.selection(enrollmentJson(id: 8, convention: con11)),
      ],
    );
    for (var i = 0; i < 8; i++) {
      network.enqueueCatch(_summary, _count(2));
    }
    network
      ..enqueueCatch(_list, _rows([_owner(id: 2)]))
      ..enqueueCatch(_action(2, "approve"), ConventionReply.stalled)
      ..enqueueCatch(_list, _rows([_owner(id: 3, name: "Jordan")]))
      ..enqueueCatch(_action(3, "approve"), ConventionReply.stalled)
      ..enqueueCatch(
        _list,
        _rows([_owner(id: 3, name: "Jordan", state: "approved")]),
      );
    final app = await pumpApp(
      tester,
      session: FakeAuthSession(initial: const AuthSignedIn()),
      network: network,
    );

    await app.tap("home-review");
    await app.tap("review-approve-2");
    expect(app.container.read(reviewControllerProvider(null)).acting?.id, 2);

    // Switch conventions while action A (id 2) is still pending.
    await app.tap("nav-home");
    await app.tap("convention-change");
    await app.tap("convention-action-11");
    expect(app.path, AppPaths.home);

    // Reopen Received at Con 11 and start action B (id 3).
    await app.tap("home-review");
    await app.tap("review-approve-3");
    expect(app.container.read(reviewControllerProvider(null)).acting?.id, 3);

    // Late failure of action A must not write a banner or clear action B.
    app.network.releaseCatch(0, _error(409, "request_superseded"));
    await app.settle();
    expect(find.text(ReviewStrings.alreadyCaught), findsNothing);
    expect(app.container.read(reviewControllerProvider(null)).acting?.id, 3);

    // Finish action B cleanly.
    app.network.releaseCatch(
      1,
      _approval(_owner(id: 3, name: "Jordan", state: "approved")),
    );
    await app.settle();
    expect(app.container.read(reviewControllerProvider(null)).acting, isNull);
  });
}
