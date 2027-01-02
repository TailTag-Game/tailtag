import "dart:convert";

import "package:flutter_test/flutter_test.dart";
import "package:material_ui/material_ui.dart";
import "package:tailtag_mobile/app/router.dart";
import "package:tailtag_mobile/core/auth/auth_state.dart";
import "package:tailtag_mobile/core/fursuits/fursuit.dart";
import "package:tailtag_mobile/core/fursuits/fursuit_providers.dart";
import "package:tailtag_mobile/core/session/foreground_signal.dart";
import "package:tailtag_mobile/core/ui/generic_error.dart";
import "package:tailtag_mobile/core/ui/widgets/tailtag_button.dart";
import "package:tailtag_mobile/features/catches/catch_strings.dart";
import "package:tailtag_mobile/features/catches/catches_controller.dart";
import "package:tailtag_mobile/features/conventions/convention_strings.dart";
import "package:tailtag_mobile/features/fursuits/fursuit_strings.dart";
import "package:tailtag_mobile/features/reviews/review_strings.dart";

import "../../support/app_test_support.dart";
import "../../support/auth_test_support.dart";
import "support/home_fixtures.dart";
import "support/no_convention_fixtures.dart";

const _profile = "GET /api/profile/";
const _selection = "GET /api/conventions/active/";

Finder _key(String key) => find.byKey(Key(key));

final Finder _card = _key("no-convention-card");

/// The location of the top screen, also of a pushed one.
String _top(AppHarness app) => app.container
    .read(routerProvider)
    .routerDelegate
    .currentConfiguration
    .last
    .matchedLocation;

/// The profile and selection reads so far.
List<String> _stageReads(AppHarness app) => app.network.log
    .where((item) => item == _profile || item == _selection)
    .toList();

/// The history reads, as their query strings.
List<String> _historyReads(AppHarness app) => [
  for (final item in app.network.catchRequests)
    if (item.request.startsWith("GET /api/catches/?") ||
        item.request == "GET /api/catches/")
      item.request,
];

/// A return to the app, which reads the selection again.
Future<void> _reload(AppHarness app) async {
  app.container.read(foregroundSignalProvider.notifier).fire();
  await app.settle();
}

/// A network whose first selection is [first], and then [next].
ScriptedNetwork _changing(String? first, String? next) {
  final network = ScriptedNetwork([200])
    ..enqueueSelection(ConventionReply.selection(first));
  for (var i = 0; i < 4; i++) {
    network.enqueueSelection(ConventionReply.selection(next));
  }
  final suits = ConventionReply.list([suitJson(5)]);
  network.enqueueHome(homeSuits, suits);
  for (var i = 0; i < 6; i++) {
    network.enqueueSuit("GET $homeSuits", suits);
  }
  return network;
}

String _openCon() =>
    enrollmentJson(convention: conventionJson(reviewOpen: true));

void main() {
  group("the home", () {
    testWidgets("shows only the card, and no control that needs a convention", (
      tester,
    ) async {
      final app = await openNoConvention(tester);

      expect(app.path, AppPaths.home);
      expect(find.text("You're not at a convention"), findsOneWidget);
      expect(
        find.text("Choose one to catch suits and take part with your own."),
        findsOneWidget,
      );
      expect(
        tester.widget<TailTagButton>(_key("convention-choose")).label,
        "Choose a convention",
      );
      for (final key in [
        "nav-home",
        "nav-catches",
        "nav-requests",
        "nav-suits",
      ]) {
        expect(_key(key), findsOneWidget);
      }
      for (final key in [
        "convention-scan",
        "convention-show-tag",
        "convention-home",
        "home-review",
        "home-catches-header",
        "home-suits-header",
      ]) {
        expect(_key(key), findsNothing, reason: key);
      }
      // The badge still tells the owner that requests wait.
      expect(
        find.descendant(
          of: _key("nav-requests-badge"),
          matching: find.text("4"),
        ),
        findsOneWidget,
      );
      expect(app.network.homeRequests, isEmpty);
      expect(app.network.conventionWrites, isEmpty);
    });

    for (final (label, close) in <(String, Future<void> Function(AppHarness))>[
      ("Close", (app) => app.tap("conventions-close")),
      (
        "system Back",
        (app) async {
          await app.tester.binding.handlePopRoute();
          await app.settle();
        },
      ),
    ]) {
      testWidgets("$label leaves the picker for this home with no read of the "
          "selection", (tester) async {
        final app = await openNoConvention(tester);
        await app.tap("convention-choose");
        expect(app.path, AppPaths.conventionPicker);
        final before = _stageReads(app).length;

        await close(app);

        expect(app.path, AppPaths.home);
        expect(_card, findsOneWidget);
        expect(_stageReads(app).length, before);
        expect(app.network.conventionWrites, isEmpty);
      });
    }

    testWidgets("Close stays off during a write, and the accepted convention "
        "shows its home", (tester) async {
      final network = noConventionNetwork(joined: false)
        ..enqueueConventions(ConventionReply.list([conventionJson()]))
        ..enqueueWrite(ConventionReply.stalled);
      final app = await openNoConvention(tester, network: network);
      await app.tap("convention-choose");
      await tester.tap(_key("convention-action-10"));
      await tester.pump();

      expect(
        tester.widget<IconButton>(_key("conventions-close")).onPressed,
        isNull,
      );
      await tester.binding.handlePopRoute();
      await app.settle();
      expect(app.path, AppPaths.conventionPicker);

      network.releaseConvention(
        0,
        ConventionReply(status: 201, body: enrollmentJson()),
      );
      await app.settle();
      expect(app.path, AppPaths.home);
      expect(_key("convention-home"), findsOneWidget);
      expect(_card, findsNothing);
    });

    testWidgets("after an entry with no definite answer, Close reads the "
        "account and the selection again", (tester) async {
      final network = ScriptedNetwork([200, 200])
        ..enqueueSelection(ConventionReply.selection(null))
        // The entry did land.
        ..enqueueSelection(ConventionReply.selection(enrollmentJson()))
        ..enqueueConventions(ConventionReply.list([conventionJson()]))
        ..enqueueWrite(ConventionReply.brokenConnection);
      final app = await openNoConvention(tester, network: network);
      await app.tap("convention-choose");
      await app.tap("convention-action-10");
      expect(find.text(ConventionStrings.unknownOutcome), findsOneWidget);

      await app.tap("conventions-close");

      expect(network.requests, 2);
      expect(_key("convention-home"), findsOneWidget);
    });

    final reads = <(String, Future<void> Function(AppHarness))>[
      (
        "a pull",
        (app) async {
          await app.tester.fling(_card, const Offset(0, 600), 2000);
          await app.settle();
        },
      ),
      ("a press on Home", (app) => app.tap("nav-home")),
      (
        "a return to the app",
        (app) async {
          app.container.read(foregroundSignalProvider.notifier).fire();
          await app.settle();
        },
      ),
    ];
    for (final (label, act) in reads) {
      testWidgets("$label reads again. A failure keeps the card, and Try again "
          "finds a convention from another phone", (tester) async {
        final network = ScriptedNetwork([200])
          ..enqueueSelection(ConventionReply.selection(null))
          ..enqueueSelection(ConventionReply.brokenConnection)
          ..enqueueSelection(ConventionReply.selection(enrollmentJson()));
        final app = await openNoConvention(tester, network: network);

        await act(app);

        expect(app.path, AppPaths.home);
        expect(_card, findsOneWidget);
        expect(find.text(GenericError.noConnection.message), findsOneWidget);

        await tester.tap(find.text("Try again"));
        await app.settle();

        expect(_card, findsNothing);
        expect(_key("convention-home"), findsOneWidget);
        expect(_key("convention-home-banner"), findsNothing);
        expect(network.conventionWrites, isEmpty);
      });
    }
  });

  group("Catches", () {
    testWidgets("opens on every convention, and the chips filter", (
      tester,
    ) async {
      final app = await openNoConvention(tester);
      await app.tap("nav-catches");

      bool selected(String id) =>
          tester.widget<FilterChip>(_key("catches-chip-$id")).selected;
      expect(selected("all"), isTrue);
      expect(_historyReads(app).single, isNot(contains("convention_id")));
      expect(find.text("Midnight Velvet"), findsOneWidget);
      // Each tile names its convention.
      expect(find.text("Test Con"), findsWidgets);
      expect(_key("catches-scan"), findsNothing);

      await app.tap("catches-chip-11");
      expect(selected("11"), isTrue);
      expect(_historyReads(app).last, contains("convention_id=11"));
    });

    testWidgets("with nothing joined, shows no filter and points to Home", (
      tester,
    ) async {
      final app = await openNoConvention(
        tester,
        network: noConventionNetwork(joined: false),
      );
      await app.tap("nav-catches");

      expect(_key("catches-chip-all"), findsNothing);
      expect(
        find.text("Choose a convention on Home to start catching."),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: _key("catches-empty"),
          matching: find.byType(TailTagButton),
        ),
        findsNothing,
      );
    });

    testWidgets(
      "the list stays while the picker opens, and ends with the session",
      (tester) async {
        final app = await openNoConvention(tester);
        bool kept() =>
            app.container.read(catchesControllerProvider(null).exists);
        await app.tap("nav-catches");
        await app.tap("nav-home");
        await app.tap("convention-choose");
        expect(kept(), isTrue);
        await app.tap("conventions-close");

        // The session ends while the list shows.
        await app.tap("nav-catches");
        app.session.emit(const AuthSignedOut());
        await app.settle();

        expect(app.path, AppPaths.access);
        expect(kept(), isFalse);
      },
    );
  });

  group("Requests", () {
    testWidgets("shows sent requests of each convention and withdraws one", (
      tester,
    ) async {
      final list = requestsReply([sentJson(1), sentJson(2, conventionId: 11)]);
      final network = noConventionNetwork()
        ..enqueueCatch("GET /api/catches/requests/", list)
        ..enqueueCatch("GET /api/catches/requests/", list)
        ..enqueueCatch(
          "POST /api/catches/requests/2/withdraw/",
          ConventionReply(
            body: sentJson(2, conventionId: 11, state: "withdrawn"),
          ),
        );
      final app = await openNoConvention(tester, network: network);
      await app.tap("nav-requests");
      await tester.tap(find.textContaining(CatchStrings.requestsSent));
      await app.settle();

      expect(_key("request-row-1"), findsOneWidget);
      expect(_key("request-row-2"), findsOneWidget);
      expect(find.text("Older Con"), findsOneWidget);

      await app.tap("request-withdraw-2");
      await app.tap("withdraw-confirm");

      expect(network.catchCount("POST /api/catches/requests/2/withdraw/"), 1);
      expect(find.text(CatchStrings.withdrawn), findsOneWidget);
    });

    testWidgets("shows received requests and declines and approves", (
      tester,
    ) async {
      String action(int id, String name) =>
          "POST /api/catches/incoming-requests/$id/$name/";
      final list = requestsReply([
        receivedJson(1),
        receivedJson(2, conventionId: 11),
      ]);
      final network = noConventionNetwork()
        ..enqueueCatch("GET /api/catches/incoming-requests/", list)
        ..enqueueCatch(
          action(2, "decline"),
          ConventionReply(
            body: receivedJson(2, conventionId: 11, state: "declined"),
          ),
        )
        ..enqueueCatch(
          "GET /api/catches/incoming-requests/",
          requestsReply([receivedJson(1)]),
        )
        ..enqueueCatch(
          action(1, "approve"),
          ConventionReply(
            body:
                '{"request": ${receivedJson(1, state: "approved")}, '
                '"catch": {"id": 900, '
                '"caught_at": "2026-11-09T15:00:00Z", "convention_id": 10, '
                '"approved_at": "2026-11-09T15:05:00Z", "fursuit": {"id": 5, '
                '"tailtag_id": "00000000-0000-4000-8000-000000000005", '
                '"name": "Suit 5", '
                '"photo_url": "https://media.test/5.jpg"}}}',
          ),
        );
      final app = await openNoConvention(tester, network: network);
      // Requests wait, so the section opens on Received.
      await app.tap("nav-requests");

      expect(_key("review-row-1"), findsOneWidget);
      expect(_key("review-row-2"), findsOneWidget);
      await app.tap("review-decline-2");
      await app.tap("review-approve-1");

      expect(network.catchCount(action(2, "decline")), 1);
      expect(network.catchCount(action(1, "approve")), 1);
      expect(find.text(ReviewStrings.approved), findsOneWidget);
      // The undo of the decline ends by itself.
      await tester.pump(const Duration(seconds: 11));
    });

    testWidgets("an empty Sent list points to Home", (tester) async {
      final app = await openNoConvention(
        tester,
        network: noConventionNetwork(joined: false),
      );
      await app.tap("nav-requests");

      expect(
        find.text("Choose a convention on Home to start catching."),
        findsOneWidget,
      );
      expect(_key("requests-empty-scan"), findsNothing);
    });
  });

  group("Suits", () {
    testWidgets("the list, the suit, and the tag show no participation, and "
        "the app asks for none", (tester) async {
      final app = await openNoConvention(tester);
      await app.tap("nav-suits");

      expect(find.text("2 suits"), findsOneWidget);
      expect(find.text(FursuitStrings.badgeNotParticipating), findsNothing);

      await app.tap("suit-row-5");
      expect(_top(app), AppPaths.suit(5));
      for (final key in ["suit-badge", "suit-participation", "suit-session"]) {
        expect(_key(key), findsNothing, reason: key);
      }
      expect(_key("suit-approval"), findsOneWidget);
      await app.tap("suit-review");
      expect(_top(app), AppPaths.review);
      app.container.read(routerProvider).pop();
      await app.settle();

      await app.tap("suit-show-tag");
      expect(_top(app), AppPaths.suitTag(5));
      expect(
        find.text(
          "You're not at a convention, so players can't catch Suit 5 yet.",
        ),
        findsOneWidget,
      );
      expect(_key("tag-not-catchable-banner"), findsNothing);
      expect(find.text(FursuitStrings.manageSuit), findsNothing);
      expect(
        [
          ...app.network.log,
          ...app.network.homeRequests,
        ].where((item) => item.contains("fursuit-activations")),
        isEmpty,
      );
    });

    testWidgets("the owner adds a suit, changes its approval, and edits it", (
      tester,
    ) async {
      final network = noConventionNetwork(joined: false)
        ..enqueueSuit(
          "POST /api/fursuits/",
          ConventionReply(status: 201, body: suitJson(5, name: "Alpha")),
        )
        ..enqueueSuit(
          "PATCH /api/fursuits/5/",
          ConventionReply(body: suitJson(5, name: "Alpha")),
        )
        ..enqueueSuit(
          "PATCH /api/fursuits/5/",
          ConventionReply(body: suitJson(5, name: "Beta")),
        );
      for (var i = 0; i < 4; i++) {
        network.enqueueSuit(
          "GET $homeSuits",
          ConventionReply.list([suitJson(5, name: "Alpha")]),
        );
      }
      tester.view.devicePixelRatio = 1;
      final app = await pumpApp(
        tester,
        session: FakeAuthSession(initial: const AuthSignedIn()),
        network: network,
        photoSource: FakePhotoSource()
          ..results.add(
            const PickedPhoto(
              bytes: [0xFF, 0xD8, 0xFF, 0xD9],
              name: "suit.jpg",
            ),
          ),
      );
      await app.tap("nav-suits");
      await app.tap("suits-register");
      await tester.enterText(_key("register-name"), "Alpha");
      await app.tap("register-photo");
      await app.tap("photo-choose");
      await app.tap("register-save");
      expect(_top(app), AppPaths.suit(5));

      await app.tap("suit-approval");
      await app.tap("suit-edit");
      await tester.enterText(_key("edit-name"), "Beta");
      await tester.pump();
      await app.tap("edit-save");

      expect(_top(app), AppPaths.suit(5));
      expect(
        [
          for (final item in network.suitRequests)
            if (item.request == "PATCH /api/fursuits/5/") jsonDecode(item.body),
        ],
        [
          {"catch_approval_mode": "automatic"},
          {"name": "Beta"},
        ],
      );
    });
  });

  group("the selection changes on another phone", () {
    testWidgets("a link to the scanner opens this home", (tester) async {
      final app = await openNoConvention(tester);
      await app.tap("nav-suits");

      app.container.read(routerProvider).go(AppPaths.scan);
      await app.settle();

      expect(app.path, AppPaths.home);
      expect(_card, findsOneWidget);
    });

    testWidgets("an open scanner closes to this home", (tester) async {
      final app = await openNoConvention(
        tester,
        network: _changing(_openCon(), null),
      );
      await app.tap("convention-scan");
      expect(_top(app), AppPaths.scan);

      await _reload(app);

      expect(_top(app), AppPaths.home);
      expect(_card, findsOneWidget);
    });

    for (final (label, first, next) in [
      ("goes away", _openCon(), null),
      ("appears", null, _openCon()),
    ]) {
      testWidgets("when it $label, the edit form keeps the typed text", (
        tester,
      ) async {
        final app = await openNoConvention(
          tester,
          network: _changing(first, next),
        );
        await app.tap("nav-suits");
        await app.tap("suit-row-5");
        expect(
          _key("suit-participation"),
          first == null ? findsNothing : findsOneWidget,
        );
        await app.tap("suit-edit");
        await tester.enterText(_key("edit-name"), "Half typed");
        await tester.pump();

        await _reload(app);

        expect(_top(app), AppPaths.editSuit(5));
        expect(find.text("Half typed"), findsOneWidget);

        // The suit below shows the new state.
        app.container.read(routerProvider).pop();
        await app.settle();
        expect(_top(app), AppPaths.suit(5));
        expect(
          _key("suit-participation"),
          next == null ? findsNothing : findsOneWidget,
        );
      });

      testWidgets("when it $label, the add form keeps the typed text", (
        tester,
      ) async {
        final app = await openNoConvention(
          tester,
          network: _changing(first, next),
        );
        await app.tap("nav-suits");
        await app.tap("suits-register");
        await tester.enterText(_key("register-name"), "Half typed");

        await _reload(app);

        expect(_top(app), AppPaths.registerSuit);
        expect(find.text("Half typed"), findsOneWidget);
      });
    }

    for (final (label, first, next) in [
      ("goes away", _openCon(), null),
      ("appears", null, _openCon()),
    ]) {
      testWidgets("when it $label during an approval change, the switch shows "
          "the saved mode", (tester) async {
        const list = "GET $homeSuits";
        final network = ScriptedNetwork([200])
          ..enqueueSelection(ConventionReply.selection(first))
          ..enqueueSelection(ConventionReply.selection(next))
          // A press on Home reads the selection again.
          ..enqueueSelection(ConventionReply.selection(next))
          ..enqueueHome(homeSuits, ConventionReply.list([suitJson(5)]))
          ..enqueueSuit("PATCH /api/fursuits/5/", ConventionReply.stalled);
        final app = await openNoConvention(tester, network: network);
        // Each read before the save ends still gives the old mode.
        for (var i = 0; i < 8; i++) {
          network.enqueueSuit(list, ConventionReply.list([suitJson(5)]));
        }
        bool automatic() =>
            tester.widget<SwitchListTile>(_key("suit-approval")).value;
        await app.tap("nav-suits");
        await app.tap("suit-row-5");
        await app.tap("suit-approval");
        await _reload(app);
        expect(automatic(), isFalse);

        final saved = suitJson(5).replaceFirst('"manual"', '"automatic"');
        final before = network.suitRequests
            .where((item) => item.request == list)
            .length;
        for (var i = before; i < 8; i++) {
          // Takes the old answers that no read used.
          await app.container.read(fursuitRepositoryProvider).listFursuits();
        }
        // The hidden home can read the suits too.
        for (var i = 0; i < 3; i++) {
          network.enqueueSuit(list, ConventionReply.list([saved]));
        }
        network.releaseSuit(0, ConventionReply(body: saved));
        await app.settle();

        expect(automatic(), isTrue);
        await app.tap("nav-home");
        expect(_card, next == null ? findsOneWidget : findsNothing);
      });
    }

    testWidgets("when it goes away during the question, participation sends "
        "nothing", (tester) async {
      final network = _changing(_openCon(), null);
      for (var i = 0; i < 4; i++) {
        network.enqueueSuit(
          "GET $homeActivations",
          ConventionReply.list([activationJson(5)]),
        );
      }
      final app = await openNoConvention(tester, network: network);
      await app.tap("nav-suits");
      await app.tap("suit-row-5");
      await app.tap("suit-participation");
      expect(_key("deactivate-confirm"), findsOneWidget);

      await _reload(app);
      await app.tap("deactivate-confirm");

      expect(
        network.suitRequests.where((item) => item.request.startsWith("PUT")),
        isEmpty,
      );
      expect(_key("suit-participation"), findsNothing);
    });
  });
}
