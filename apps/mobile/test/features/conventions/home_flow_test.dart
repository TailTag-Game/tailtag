import "package:flutter_riverpod/flutter_riverpod.dart";
import "package:flutter_test/flutter_test.dart";
import "package:material_ui/material_ui.dart";
import "package:tailtag_mobile/app/router.dart";
import "package:tailtag_mobile/core/auth/auth_state.dart";
import "package:tailtag_mobile/core/conventions/convention.dart";
import "package:tailtag_mobile/core/session/foreground_signal.dart";
import "package:tailtag_mobile/core/ui/generic_error.dart";
import "package:tailtag_mobile/core/ui/ui_strings.dart";
import "package:tailtag_mobile/core/ui/widgets/stat.dart";
import "package:tailtag_mobile/features/catches/catch_strings.dart";
import "package:tailtag_mobile/features/conventions/convention_strings.dart";
import "package:tailtag_mobile/features/conventions/home_convention_card.dart";
import "package:tailtag_mobile/features/fursuits/fursuit_strings.dart";
import "package:tailtag_mobile/features/reviews/review_strings.dart";

import "../../core/ui/support/ui_test_app.dart";
import "../../support/app_test_support.dart";
import "../../support/auth_test_support.dart";
import "support/home_fixtures.dart";

const _failure = ConventionReply(status: 500);

Finder _key(String key) => find.byKey(Key(key));

/// The value of the count [name], or null when it shows a dash.
String? _count(WidgetTester tester, String name) =>
    tester.widget<Stat>(_key("home-count-$name")).value;

String? _missing(WidgetTester tester, String name) =>
    tester.widget<Stat>(_key("home-count-$name")).missingLabel;

/// The app on the home. With [fill], it has the data of [fillHome] after the
/// replies that [network] already has.
Future<AppHarness> _openHome(
  WidgetTester tester,
  ScriptedNetwork network, {
  bool fill = false,
  FakeQrScanners? scanners,
}) async {
  if (fill) {
    fillHome(network);
  }
  tester.view.physicalSize = const Size(1200, 7200);
  addTearDown(tester.view.resetPhysicalSize);
  final app = await pumpApp(
    tester,
    session: FakeAuthSession(initial: const AuthSignedIn()),
    network: network,
    scanners: scanners,
  );
  expect(app.path, AppPaths.home);
  return app;
}

/// The number of home reads of [path].
int _homeReads(AppHarness app, String path) => app.network.homeRequests
    .where((item) => item.split("?").first == "GET $path")
    .length;

void main() {
  group("the convention card", () {
    testWidgets("shows the day and the three counts of the active convention", (
      tester,
    ) async {
      final app = await _openHome(tester, homeNetwork(), fill: true);

      expect(find.text("Day 2 of 4"), findsOneWidget);
      expect(
        tester
            .widget<LinearProgressIndicator>(
              find.descendant(
                of: _key("convention-day"),
                matching: find.byType(LinearProgressIndicator),
              ),
            )
            .value,
        0.5,
      );
      expect(_count(tester, "catches"), "12");
      expect(_count(tester, "participating"), "1");
      expect(_count(tester, "review"), "3");
      // The card and the badge keep the total of every open window.
      expect(find.text(ReviewStrings.toReview(4)), findsOneWidget);
      expect(
        find.descendant(
          of: _key("nav-requests-badge"),
          matching: find.text("4"),
        ),
        findsOneWidget,
      );
      expect(
        app.network.homeRequests,
        containsAll([
          allOf(startsWith("GET $homeCatches?"), contains("convention_id=10")),
          "GET $homeSummary?convention_id=10",
        ]),
      );
    });

    testWidgets("shows no day for a paused convention", (tester) async {
      await _openHome(
        tester,
        homeNetwork(convention: runningConvention(status: "paused")),
      );

      expect(find.text("Paused"), findsOneWidget);
      expect(_key("convention-day"), findsNothing);
    });

    testWidgets("the day changes at local midnight, and after the phone slept "
        "through it", (tester) async {
      var now = DateTime.utc(2026, 11, 6, 4, 59);
      final container = ProviderContainer();
      addTearDown(container.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: themed(
            ConventionDayBar(
              now: () => now,
              convention: Convention(
                id: 10,
                name: "Test Con",
                status: ConventionStatus.active,
                startDate: DateTime(2026, 11, 5),
                endDate: DateTime(2026, 11, 7),
                timeZone: "America/New_York",
                reviewDeadlineAt: DateTime.utc(2026, 11, 10, 5),
                reviewDeadlineLocalDate: DateTime(2026, 11, 10),
              ),
            ),
          ),
        ),
      );
      expect(find.text("Day 1 of 3"), findsOneWidget);

      now = now.add(const Duration(minutes: 1));
      await tester.pump(const Duration(minutes: 1));
      expect(find.text("Day 2 of 3"), findsOneWidget);

      now = now.add(const Duration(days: 1));
      container.read(foregroundSignalProvider.notifier).fire();
      await tester.pump();
      expect(find.text("Day 3 of 3"), findsOneWidget);

      now = now.add(const Duration(days: 1));
      await tester.pump(const Duration(days: 1));
      expect(_key("convention-day"), findsNothing);
    });

    testWidgets("a count that loads and a count that failed show a dash with "
        "different screen reader texts", (tester) async {
      final app = await _openHome(
        tester,
        homeNetwork()
          ..enqueueHome(homeCatches, ConventionReply.stalled)
          ..enqueueHome(homeSummary, _failure)
          ..enqueueHome(homeSuits, _failure),
      );

      expect(_count(tester, "catches"), isNull);
      expect(_missing(tester, "catches"), UiStrings.loading);
      for (final name in ["participating", "review"]) {
        expect(_count(tester, name), isNull);
        expect(_missing(tester, name), FursuitStrings.countUnavailable);
      }

      app.network.releaseHome(0, catchesReply(const []));
      await app.settle();
      expect(_count(tester, "catches"), "0");
    });

    testWidgets("with no catch review on the server, no count of requests and "
        "no review card show", (tester) async {
      const off = ConventionReply(status: 404, body: '{"detail": "x"}');
      await _openHome(
        tester,
        homeNetwork()
          ..enqueueHome(homeSummary, off)
          ..enqueueCatch("GET $homeSummary", off),
      );

      expect(_key("home-count-review"), findsNothing);
      expect(_key("home-count-participating"), findsOneWidget);
      expect(_key("home-review"), findsNothing);
    });
  });

  group("the rows", () {
    testWidgets("a press on a recent catch opens its detail, which stays open "
        "with its latest text when a newer catch takes its place", (
      tester,
    ) async {
      final app = await _openHome(tester, homeNetwork(), fill: true);
      expect(
        find.descendant(
          of: _key("home-catch-2"),
          matching: find.text(CatchStrings.unavailableSuit),
        ),
        findsOneWidget,
      );
      await app.tap("home-catch-2");
      expect(_key("catch-detail"), findsNothing);

      await app.tap("home-catch-1");
      expect(find.text("Coffee-powered lynx."), findsOneWidget);
      expect(_key("catch-detail-report"), findsOneWidget);

      // A refresh changes the bio, and the next one has no such catch.
      for (final catches in [
        [caughtJson(1, name: "Midnight Velvet", bio: "Tea-powered lynx.")],
        [caughtJson(9)],
      ]) {
        app.network.enqueueHome(homeCatches, catchesReply(catches));
        app.container.read(foregroundSignalProvider.notifier).fire();
        await app.settle();
        expect(find.text("Tea-powered lynx."), findsOneWidget);
      }
      await tester.pageBack();
      await app.settle();
      expect(_key("home-catch-9"), findsOneWidget);
    });

    testWidgets("the detail hides its suit when it is no longer available", (
      tester,
    ) async {
      final app = await _openHome(tester, homeNetwork(), fill: true);
      await app.tap("home-catch-1");

      app.network.enqueueHome(
        homeCatches,
        catchesReply([caughtJson(1, available: false)]),
      );
      app.container.read(foregroundSignalProvider.notifier).fire();
      await app.settle();

      expect(_key("catch-detail"), findsOneWidget);
      expect(find.text(CatchStrings.unavailableSuit), findsOneWidget);
      expect(find.text("Midnight Velvet"), findsNothing);
      expect(find.text("Coffee-powered lynx."), findsNothing);
    });

    testWidgets("My suits shows each suit with its status, and a press opens "
        "the suit", (tester) async {
      final network = homeNetwork();
      for (var i = 0; i < 2; i++) {
        network
          ..enqueueSuit(
            "GET $homeSuits",
            ConventionReply.list([suitJson(5), suitJson(6)]),
          )
          ..enqueueSuit(
            "GET $homeActivations",
            ConventionReply.list([activationJson(5)]),
          );
      }
      final app = await _openHome(tester, network, fill: true);

      for (final (id, status) in [
        (5, FursuitStrings.badgeParticipating),
        (6, FursuitStrings.badgeNotParticipating),
      ]) {
        expect(
          find.descendant(
            of: _key("home-suit-$id"),
            matching: find.text(status),
          ),
          findsOneWidget,
        );
      }
      await app.tap("home-suit-6");
      expect(app.path, AppPaths.suit(6));
    });

    testWidgets("My suits stops at 10 suits, and the count has all of them", (
      tester,
    ) async {
      await _openHome(
        tester,
        homeNetwork()
          ..enqueueHome(
            homeSuits,
            ConventionReply.list([for (var i = 1; i <= 12; i++) suitJson(i)]),
          )
          ..enqueueHome(
            homeActivations,
            ConventionReply.list([
              for (var i = 1; i <= 12; i++) activationJson(i),
            ]),
          ),
      );

      expect(_key("home-suit-10"), findsOneWidget);
      expect(_key("home-suit-11"), findsNothing);
      expect(_count(tester, "participating"), "12");
    });

    for (final (key, label, path) in [
      ("catches", ConventionStrings.seeAllCatches, AppPaths.catches),
      ("suits", ConventionStrings.seeAllSuits, AppPaths.suits),
    ]) {
      testWidgets("See all above the $key opens $path", (tester) async {
        final semantics = tester.ensureSemantics();
        final app = await _openHome(tester, homeNetwork());

        await tester.tap(find.bySemanticsLabel(label));
        await app.settle();

        expect(app.path, path);
        semantics.dispose();
      });
    }

    testWidgets("empty rows offer a scan and a new suit, and a closed "
        "convention offers no scan", (tester) async {
      final app = await _openHome(tester, homeNetwork());
      await app.tap("home-catches-scan");
      expect(_key("fake-camera"), findsOneWidget);
      await tester.binding.handlePopRoute();
      await app.settle();
      await app.tap("home-suits-add");
      expect(_key("register-name"), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
      await _openHome(
        tester,
        homeNetwork(convention: runningConvention(status: "completed")),
      );
      expect(_key("home-catches-empty"), findsOneWidget);
      expect(_key("home-catches-scan"), findsNothing);
    });
  });

  group("a failed read", () {
    for (final (name, path, text, otherTile) in [
      ("catches", homeCatches, ConventionStrings.catchesFailed, "home-suit-5"),
      ("suits", homeSuits, ConventionStrings.suitsFailed, "home-catch-1"),
    ]) {
      testWidgets("of the $name shows its message there, and Try again reads "
          "only that row", (tester) async {
        final app = await _openHome(
          tester,
          homeNetwork()..enqueueHome(path, _failure),
          fill: true,
        );
        expect(find.text(text), findsOneWidget);
        expect(_key(otherTile), findsOneWidget);
        expect(_key("convention-home-banner"), findsNothing);
        final catchReads = _homeReads(app, homeCatches);
        final suitReads = app.network.count("GET $homeSuits");
        app.network.enqueueSuit(
          "GET $homeSuits",
          ConventionReply.list([suitJson(5)]),
        );

        await app.tap("home-$name-try-again");

        expect(find.text(text), findsNothing);
        expect(_key("home-$name-row"), findsOneWidget);
        final catches = name == "catches";
        expect(_homeReads(app, homeCatches), catchReads + (catches ? 1 : 0));
        expect(
          app.network.count("GET $homeSuits"),
          suitReads + (catches ? 0 : 1),
        );
      });
    }

    testWidgets("keeps the last data, and only the convention shows a banner", (
      tester,
    ) async {
      final app = await _openHome(tester, homeNetwork(), fill: true);
      app.network
        ..enqueueHome(homeCatches, _failure)
        ..enqueueHome(homeSummary, _failure)
        ..enqueueSuit("GET $homeSuits", _failure);
      app.container.read(foregroundSignalProvider.notifier).fire();
      await app.settle();

      expect(_key("home-catch-1"), findsOneWidget);
      expect(_key("home-suit-5"), findsOneWidget);
      expect(_count(tester, "catches"), "12");
      expect(_count(tester, "review"), "3");
      expect(_count(tester, "participating"), "1");
      expect(find.text(UiStrings.tryAgain), findsNothing);

      app.network
        ..enqueueProfile(ProfileReply.brokenConnection)
        ..enqueueHome(homeCatches, _failure);
      await app.tap("nav-home");
      expect(find.text(GenericError.noConnection.message), findsOneWidget);
      expect(_key("home-catch-1"), findsOneWidget);
    });
  });

  group("home reads its data again", () {
    final ways = <String, Future<void> Function(AppHarness app)>{
      "on a pull": (app) async {
        await app.tester.fling(_key("home-scroll"), const Offset(0, 600), 2000);
      },
      "on a press on Home": (app) => app.tap("nav-home"),
      "on a return to the app": (app) async =>
          app.container.read(foregroundSignalProvider.notifier).fire(),
      "after system Back from the scanner": (app) async {
        await app.tap("convention-scan");
        await app.tester.binding.handlePopRoute();
      },
      "after the picker closes": (app) async {
        await app.tap("convention-change");
        await app.tap("conventions-close");
      },
      "on a return from another section": (app) async {
        await app.tap("nav-catches");
        await app.tap("nav-home");
      },
    };
    for (final MapEntry(key: name, value: act) in ways.entries) {
      testWidgets(name, (tester) async {
        final app = await _openHome(tester, homeNetwork(), fill: true);
        final suitReads = app.network.count("GET $homeSuits");
        app.network
          ..enqueueHome(
            homeCatches,
            catchesReply([caughtJson(1), caughtJson(4)], count: 13),
          )
          ..enqueueHome(homeSummary, summaryReply(7));

        await act(app);
        await app.settle();

        expect(app.path, AppPaths.home);
        expect(_count(tester, "catches"), "13");
        expect(_count(tester, "review"), "7");
        expect(_key("home-catch-4"), findsOneWidget);
        expect(app.network.count("GET $homeSuits"), greaterThan(suitReads));
      });
    }

    testWidgets("after the scanner closes itself", (tester) async {
      final scanners = FakeQrScanners();
      final app = await _openHome(
        tester,
        homeNetwork()
          // The tag resolves at another convention, so the only way on is the
          // button that closes the scanner.
          ..enqueueCatch(
            "POST /api/catches/preview/",
            const ConventionReply(
              body:
                  '{"fursuit": {"id": 5, '
                  '"tailtag_id": "00000000-0000-4000-8000-000000000005", '
                  '"name": "Alpha", "bio": "", '
                  '"photo_url": "https://media.test/5.jpg"}, '
                  '"convention_id": 11}',
            ),
          ),
        fill: true,
        scanners: scanners,
      );
      await app.tap("convention-scan");
      scanners.read("https://tailtag.app/t#${"A" * 43}");
      await app.settle();
      app.network.enqueueHome(
        homeCatches,
        catchesReply([caughtJson(1)], count: 13),
      );

      await app.tap("scan-close");

      expect(app.path, AppPaths.home);
      expect(_count(tester, "catches"), "13");
    });

    testWidgets("and the filter of the Catches section changes nothing", (
      tester,
    ) async {
      final app = await _openHome(tester, homeNetwork(), fill: true);
      app.network.enqueueHome(
        homeCatches,
        catchesReply([caughtJson(1)], count: 12),
      );
      await app.tap("nav-catches");
      await app.tap("catches-chip-all");
      await app.tap("nav-home");

      expect(_count(tester, "catches"), "12");
      expect(_key("home-catch-1"), findsOneWidget);
      for (final read in app.network.homeRequests.where(
        (item) => item.startsWith("GET $homeCatches?"),
      )) {
        expect(read, contains("convention_id=10"));
      }
    });
  });
}
