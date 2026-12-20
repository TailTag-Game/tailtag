import "dart:convert";

import "package:flutter_test/flutter_test.dart";
import "package:material_ui/material_ui.dart";
import "package:tailtag_mobile/app/router.dart";
import "package:tailtag_mobile/core/auth/auth_state.dart";
import "package:tailtag_mobile/core/reports/report_strings.dart";
import "package:tailtag_mobile/core/session/foreground_signal.dart";
import "package:tailtag_mobile/features/catches/catch_strings.dart";
import "package:tailtag_mobile/features/catches/catches_controller.dart";

import "../../support/app_test_support.dart";
import "../../support/auth_test_support.dart";

const _history = "GET /api/catches/";

String _catch(
  int id, {
  int conventionId = 10,
  String convention = "Test Con",
  bool available = true,
  String bio = "",
}) =>
    '{"id": $id, "fursuit": {"id": ${id + 100}, "available": $available, '
    '"name": ${available ? '"Suit $id"' : "null"}, '
    '"bio": ${available ? jsonEncode(bio) : "null"}, '
    '"photo_url": ${available ? '"https://media.test/$id.jpg"' : "null"}}, '
    '"convention": {"id": $conventionId, "name": "$convention"}, '
    '"caught_at": "2026-11-09T15:00:00Z"}';

ConventionReply _page(List<String> items, {bool next = false}) {
  final link = next ? '"https://dev.tailtag.app/api/catches/?page=2"' : "null";
  return ConventionReply(
    body:
        '{"catch_count": ${items.length}, "next": $link, '
        '"previous": null, "results": [${items.join(", ")}]}',
  );
}

/// The history reads that were sent, as their query strings.
List<String> _queries(AppHarness app) => [
  for (final item in app.network.catchRequests)
    if (item.request.split("?").first == _history)
      if (item.request.contains("?")) item.request.split("?").last else "",
];

/// The app on the Catches section, enrolled in conventions 10 and 11.
Future<AppHarness> _openCatches(
  WidgetTester tester,
  List<ConventionReply> pages, {
  bool reviewOpen = true,
  Size physicalSize = const Size(1200, 7200),
}) async {
  tester.view.physicalSize = physicalSize;
  addTearDown(tester.view.resetPhysicalSize);
  final selected = conventionJson(reviewOpen: reviewOpen);
  final network = ScriptedNetwork.withConventions(
    [200],
    const [],
    selections: [
      ConventionReply.selection(enrollmentJson(convention: selected)),
    ],
  );
  for (var i = 0; i < 6; i++) {
    network.enqueueEnrollments(
      ConventionReply.list([
        enrollmentJson(convention: selected),
        enrollmentJson(
          id: 8,
          convention: conventionJson(id: 11, name: "Older Con"),
          selected: false,
        ),
      ]),
    );
  }
  for (final page in pages) {
    network.enqueueCatch(_history, page);
  }
  final app = await pumpApp(
    tester,
    session: FakeAuthSession(initial: const AuthSignedIn()),
    network: network,
  );
  await app.tap("nav-catches");
  return app;
}

void main() {
  testWidgets("the collection starts at the selected convention and loads "
      "the next page at the end of the list", (tester) async {
    final app = await _openCatches(tester, [
      _page([_catch(1), _catch(2)], next: true),
      _page([_catch(3)]),
    ]);

    final all = tester.widget<FilterChip>(
      find.byKey(const Key("catches-chip-all")),
    );
    final selected = tester.widget<FilterChip>(
      find.byKey(const Key("catches-chip-10")),
    );
    expect(all.selected, isFalse);
    expect(selected.selected, isTrue);
    expect(find.byKey(const Key("catches-chip-11")), findsOneWidget);
    expect(_queries(app), [
      allOf(contains("convention_id=10"), contains("page=1")),
      allOf(contains("convention_id=10"), contains("page=2")),
    ]);
    for (final id in [1, 2, 3]) {
      expect(find.text("Suit $id"), findsOneWidget);
    }
  });

  testWidgets("a failed next page is not loaded again until Try again", (
    tester,
  ) async {
    final app = await _openCatches(tester, [
      _page([_catch(1), _catch(2)], next: true),
      const ConventionReply(status: 500),
      const ConventionReply(status: 500),
      const ConventionReply(status: 500),
    ]);
    for (var i = 0; i < 5; i++) {
      await app.settle();
    }

    expect(_queries(app), hasLength(2));
    expect(find.byKey(const Key("catches-banner")), findsOneWidget);
    expect(find.text("Suit 2"), findsOneWidget);
  });

  testWidgets("All shows every convention and names each catch's "
      "convention", (tester) async {
    final app = await _openCatches(tester, [
      _page([_catch(1)]),
      _page([_catch(1), _catch(4, conventionId: 11, convention: "Older Con")]),
    ]);

    await app.tap("catches-chip-all");

    expect(_queries(app).last, isNot(contains("convention_id")));
    expect(find.textContaining("Older Con\n"), findsOneWidget);
    expect(find.textContaining("Test Con\n"), findsOneWidget);
  });

  testWidgets("an empty collection says how to catch a suit and opens the "
      "scanner when catching is open", (tester) async {
    final app = await _openCatches(tester, [_page(const [])]);

    expect(find.text(CatchStrings.catchesEmpty), findsOneWidget);
    expect(find.text(CatchStrings.catchesEmptyBody), findsOneWidget);
    expect(find.byKey(const Key("catches-empty-scan")), findsOneWidget);

    await app.tap("catches-empty-scan");
    final top = app.container
        .read(routerProvider)
        .routerDelegate
        .currentConfiguration
        .last
        .matchedLocation;
    expect(top, AppPaths.scan);
  });

  testWidgets("an empty collection hides the scan button when catching is "
      "closed", (tester) async {
    await _openCatches(tester, [_page(const [])], reviewOpen: false);

    expect(find.text(CatchStrings.catchesEmpty), findsOneWidget);
    expect(find.byKey(const Key("catches-empty-scan")), findsNothing);
  });

  testWidgets("the collection uses a 2-column grid at normal width and "
      "collapses to 1 column at 200% text scale", (tester) async {
    await _openCatches(tester, [
      _page([_catch(1), _catch(2), _catch(3)]),
    ]);

    expect(find.byKey(const Key("catches-grid")), findsOneWidget);
    expect(find.byKey(const Key("catches-chips-scroll")), findsOneWidget);

    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final semantics = tester.ensureSemantics();
    await tester.pumpAndSettle();

    expect(find.byKey(const Key("catches-single-column")), findsOneWidget);
    expect(find.byKey(const Key("catches-chips-scroll")), findsNothing);
    expect(tester.takeException(), isNull);
    for (final guideline in [
      androidTapTargetGuideline,
      iOSTapTargetGuideline,
      labeledTapTargetGuideline,
      textContrastGuideline,
    ]) {
      await expectLater(tester, meetsGuideline(guideline));
    }
    semantics.dispose();
  });

  testWidgets("the collection collapses to 1 column below 340 pt width", (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);
    await _openCatches(tester, [
      _page([_catch(1), _catch(2)]),
    ], physicalSize: const Size(320, 800));

    expect(find.byKey(const Key("catches-single-column")), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets("the collection loads the next page lazily only when scrolling "
      "near the end", (tester) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);
    final firstPage = [for (var i = 1; i <= 20; i++) _catch(i)];
    final app = await _openCatches(tester, [
      _page(firstPage, next: true),
      _page([_catch(21)]),
    ], physicalSize: const Size(400, 800));

    expect(_queries(app), hasLength(1));
    expect(find.text("Suit 1"), findsOneWidget);
    expect(find.text("Suit 20"), findsNothing);

    await tester.scrollUntilVisible(
      find.text("Suit 20"),
      400,
      scrollable: find
          .descendant(
            of: find.byKey(const Key("catches-list")),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await app.settle();

    expect(_queries(app), [
      allOf(contains("convention_id=10"), contains("page=1")),
      allOf(contains("convention_id=10"), contains("page=2")),
    ]);
  });

  testWidgets("reopening Catches shows the kept list and active filter while "
      "refreshing in the background, ignores off-screen foreground signals, "
      "and updates rows in place (#572)", (tester) async {
    final app = await _openCatches(tester, [
      _page([_catch(1)]),
      _page([_catch(1), _catch(4, conventionId: 11, convention: "Older Con")]),
    ]);

    await app.tap("catches-chip-all");
    expect(find.text("Suit 1"), findsOneWidget);
    expect(find.text("Suit 4"), findsOneWidget);
    final readsBeforeLeave = _queries(app).length;

    await app.tap("nav-home");
    app.container.read(foregroundSignalProvider.notifier).fire();
    await app.settle();
    expect(_queries(app).length, readsBeforeLeave);

    app.network.enqueueCatch(_history, ConventionReply.stalled);
    await app.tap("nav-catches");

    expect(find.text("Suit 1"), findsOneWidget);
    expect(find.text("Suit 4"), findsOneWidget);
    expect(
      tester
          .widget<FilterChip>(find.byKey(const Key("catches-chip-all")))
          .selected,
      isTrue,
    );
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(_queries(app).length, readsBeforeLeave + 1);

    app.network.releaseCatch(0, _page([_catch(1), _catch(5)]));
    await app.settle();

    expect(find.text("Suit 5"), findsOneWidget);
    expect(find.text("Suit 4"), findsNothing);
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });

  testWidgets("a failed background refresh on Catches keeps the last list and "
      "shows a status banner (#572)", (tester) async {
    final app = await _openCatches(tester, [
      _page([_catch(1)]),
    ]);
    expect(find.text("Suit 1"), findsOneWidget);

    await app.tap("nav-home");
    app.network.enqueueCatch(_history, ConventionReply.stalled);
    await app.tap("nav-catches");

    expect(find.text("Suit 1"), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);

    app.network.releaseCatch(0, const ConventionReply(status: 500));
    await app.settle();

    expect(find.text("Suit 1"), findsOneWidget);
    expect(find.byKey(const Key("catches-banner")), findsOneWidget);
  });

  testWidgets("cancelling the convention picker keeps Catches with one read, "
      "and switching conventions clears earlier convention lists (#572)", (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 7200);
    addTearDown(tester.view.resetPhysicalSize);
    final con10 = conventionJson(reviewOpen: true);
    final con11 = conventionJson(id: 11, name: "Older Con", reviewOpen: true);
    final enroll10Selected = enrollmentJson(convention: con10);
    final enroll11Unselected = enrollmentJson(
      id: 8,
      convention: con11,
      selected: false,
    );
    final enroll10Unselected = enrollmentJson(
      convention: con10,
      selected: false,
    );
    final enroll11Selected = enrollmentJson(id: 8, convention: con11);
    final network = ScriptedNetwork.withConventions(
      [200],
      const [],
      selections: [ConventionReply.selection(enroll10Selected)],
      conventions: [
        ConventionReply.list([con10, con11]),
        ConventionReply.list([con10, con11]),
        ConventionReply.list([con10, con11]),
      ],
      enrollments: [
        // 1: initial Catches read
        ConventionReply.list([enroll10Selected, enroll11Unselected]),
        // 2: first picker open (cancel)
        ConventionReply.list([enroll10Selected, enroll11Unselected]),
        // 3: Catches reopen after picker cancel
        ConventionReply.list([enroll10Selected, enroll11Unselected]),
        // 4: second picker open (switch 10 -> 11)
        ConventionReply.list([enroll10Selected, enroll11Unselected]),
        // 5: third picker open (switch 11 -> 10)
        ConventionReply.list([enroll10Unselected, enroll11Selected]),
        // 6: Catches open back at 10
        ConventionReply.list([enroll10Selected, enroll11Unselected]),
      ],
      writes: [
        ConventionReply.selection(enroll11Selected),
        ConventionReply.selection(enroll10Selected),
      ],
    )..enqueueCatch(_history, _page([_catch(1)]));
    final app = await pumpApp(
      tester,
      session: FakeAuthSession(initial: const AuthSignedIn()),
      network: network,
    );
    await app.tap("nav-catches");
    expect(find.text("Suit 1"), findsOneWidget);

    // Open and cancel the convention picker without changing convention.
    await app.tap("nav-home");
    await app.tap("convention-change");
    expect(app.path, AppPaths.conventionPicker);
    await app.tap("conventions-close");
    expect(app.path, AppPaths.home);

    final readsBeforeReopen = _queries(app).length;
    app.network.enqueueCatch(_history, ConventionReply.stalled);
    await app.tap("nav-catches");

    expect(find.text("Suit 1"), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(_queries(app).length, readsBeforeReopen + 1);
    app.network.releaseCatch(0, _page([_catch(1)]));
    await app.settle();

    // Switch 10 -> 11 -> 10 without opening Catches at 11.
    await app.tap("nav-home");
    await app.tap("convention-change");
    await app.tap("convention-action-11");
    expect(app.path, AppPaths.home);
    expect(app.container.read(catchesControllerProvider(10).exists), isFalse);

    await app.tap("convention-change");
    await app.tap("convention-action-10");
    expect(app.path, AppPaths.home);

    app.network.enqueueCatch(_history, ConventionReply.stalled);
    await app.tap("nav-catches");

    expect(find.text("Suit 1"), findsNothing);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    app.network.releaseCatch(1, _page(const []));
    await app.settle();
  });

  testWidgets("sign-out and account deletion clear kept Catches lists (#572)", (
    tester,
  ) async {
    final app = await _openCatches(tester, [
      _page([_catch(1)]),
    ]);
    expect(find.text("Suit 1"), findsOneWidget);
    expect(app.container.read(catchesControllerProvider(10).exists), isTrue);

    await app.tap("nav-home");
    await app.tap("account-menu");
    await app.tap("entry-sign-out");
    expect(app.path, AppPaths.access);
    expect(app.container.read(catchesControllerProvider(10).exists), isFalse);

    // Sign back in and verify Catches starts fresh, then test account deletion.
    final selected = conventionJson(reviewOpen: true);
    app.network
      ..enqueue(200)
      ..enqueueSelection(
        ConventionReply.selection(enrollmentJson(convention: selected)),
      )
      ..enqueueEnrollments(
        ConventionReply.list([enrollmentJson(convention: selected)]),
      )
      ..enqueueCatch(_history, _page([_catch(2)]));
    app.session.emit(const AuthSignedIn());
    await app.settle();
    await app.tap("nav-catches");
    expect(find.text("Suit 2"), findsOneWidget);
    expect(app.container.read(catchesControllerProvider(10).exists), isTrue);

    app.network.enqueueAccount(const ConventionReply(status: 204, body: ""));
    await app.tap("nav-home");
    await app.tap("account-menu");
    await app.tap("entry-delete-account");
    await app.tap("account-deletion-delete");
    await app.tap("account-deletion-confirm");
    expect(app.path, AppPaths.access);
    expect(app.container.read(catchesControllerProvider(10).exists), isFalse);
  });

  testWidgets("tapping an available catch opens a detail sheet with bio and "
      "report action; unavailable catches stay non-tappable (#574)", (
    tester,
  ) async {
    final app = await _openCatches(tester, [
      _page([
        _catch(1, bio: "Friendly fox.\nHigh fives welcome!"),
        _catch(2),
        _catch(3, available: false),
      ]),
    ]);

    expect(find.byKey(const Key("catch-open-1")), findsOneWidget);
    expect(find.byKey(const Key("catch-open-2")), findsOneWidget);
    expect(find.byKey(const Key("catch-open-3")), findsNothing);

    await app.tap("catch-open-1");
    expect(find.byKey(const Key("catch-detail-sheet")), findsOneWidget);
    expect(
      tester.widget<Text>(find.byKey(const Key("catch-detail-name"))).data,
      "Suit 1",
    );
    expect(
      tester.widget<Text>(find.byKey(const Key("catch-detail-bio"))).data,
      "Friendly fox.\nHigh fives welcome!",
    );
    expect(find.byKey(const Key("catch-detail-report")), findsOneWidget);

    await app.tap("catch-detail-report");
    expect(find.byKey(const Key("catch-detail-sheet")), findsNothing);
    expect(find.text(ReportStrings.reportSuit), findsOneWidget);
    expect(
      find.byKey(const Key("report-reason-inappropriateBio")),
      findsOneWidget,
    );
    Navigator.of(tester.element(find.text(ReportStrings.reportSuit))).pop();
    await app.settle();

    // A caught suit with an empty bio omits the bio block in the sheet.
    await app.tap("catch-open-2");
    expect(find.byKey(const Key("catch-detail-sheet")), findsOneWidget);
    expect(find.byKey(const Key("catch-detail-bio")), findsNothing);
    Navigator.of(tester.element(find.byKey(const Key("catch-detail-sheet"))))
        .pop();
    await app.settle();

    // Tapping an unavailable card does not open a detail sheet.
    await tester.tap(find.byKey(const Key("catch-row-3")));
    await app.settle();
    expect(find.byKey(const Key("catch-detail-sheet")), findsNothing);
  });

  testWidgets("the catch detail sheet renders without clipping at 200% text "
      "scale (#574)", (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final app = await _openCatches(tester, [
      _page([_catch(1, bio: "A" * 300)]),
    ], physicalSize: const Size(1080, 2400));

    await app.tap("catch-open-1");
    expect(tester.takeException(), isNull);
    expect(find.byKey(const Key("catch-detail-sheet")), findsOneWidget);
    expect(find.byKey(const Key("catch-detail-bio")), findsOneWidget);
  });

  testWidgets("an open catch detail sheet closes when a foreground refresh "
      "marks its suit unavailable (#574)", (tester) async {
    final app = await _openCatches(tester, [
      _page([_catch(1, bio: "Friendly fox.")]),
    ]);

    await app.tap("catch-open-1");
    expect(find.byKey(const Key("catch-detail-sheet")), findsOneWidget);
    expect(find.text("Friendly fox."), findsOneWidget);

    app.network
      ..enqueueEnrollments(
        ConventionReply.list([enrollmentJson(convention: conventionJson())]),
      )
      ..enqueueCatch(_history, _page([_catch(1, available: false)]));
    app.container.read(foregroundSignalProvider.notifier).fire();
    await app.settle();

    expect(find.byKey(const Key("catch-detail-sheet")), findsNothing);
    expect(find.text("Friendly fox."), findsNothing);
    expect(find.text(CatchStrings.unavailableSuit), findsOneWidget);
  });
}
