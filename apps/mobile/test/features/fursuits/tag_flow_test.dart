import "dart:async";
import "dart:convert";

import "package:barcode_widget/barcode_widget.dart";
import "package:flutter_test/flutter_test.dart";
import "package:material_ui/material_ui.dart";
import "package:tailtag_mobile/app/router.dart";
import "package:tailtag_mobile/core/auth/auth_state.dart";
import "package:tailtag_mobile/core/session/foreground_signal.dart";
import "package:tailtag_mobile/core/ui/ui_strings.dart";
import "package:tailtag_mobile/core/ui/widgets/tailtag_button.dart";
import "package:tailtag_mobile/features/fursuits/fursuit_strings.dart";

import "../../support/app_test_support.dart";
import "../../support/auth_test_support.dart";
import "tag_badge_test.dart" show fakePayload;

const _list = "GET /api/fursuits/";
const _activations = "GET /api/conventions/10/fursuit-activations/";
const _readTag = "GET /api/fursuits/5/tag/";
const _replaceTag = "POST /api/fursuits/5/tag/replace/";

String _fursuit({bool enabled = true}) =>
    '{"id": 5, "tailtag_id": "00000000-0000-4000-8000-000000000005", '
    '"name": "Alpha", "bio": "", "photo_url": "https://media.test/5.jpg", '
    '"is_enabled": $enabled, "catch_approval_mode": "manual"}';

String _activation({bool catchable = false}) {
  final start = DateTime.now().toUtc();
  final session = catchable
      ? '{"fursuit_id": 5, "convention_id": 10, "is_active": true, '
            '"started_at": "${start.toIso8601String()}", '
            '"expires_at": '
            '"${start.add(const Duration(hours: 12)).toIso8601String()}", '
            '"ended_at": null, "end_reason": null}'
      : "null";
  return '{"fursuit_id": 5, "convention_id": 10, "is_active": true, '
      '"is_eligible": true, "activated_at": "2026-11-14T10:00:00Z", '
      '"deactivated_at": null, "catch_session": $session}';
}

ConventionReply _tag(int version, {bool revoked = false}) => ConventionReply(
  body:
      '{"fursuit_id": 5, "state": "${revoked ? "revoked" : "current"}", '
      '"tag_version": $version, '
      '"payload": ${revoked ? "null" : '"$fakePayload"'}}',
);

ConventionReply _error(int status, String code) =>
    ConventionReply(status: status, body: '{"code": "$code", "detail": "x"}');

Finder _key(String key) => find.byKey(Key(key));

String _top(AppHarness app) => app.container
    .read(routerProvider)
    .routerDelegate
    .currentConfiguration
    .last
    .matchedLocation;

int _count(AppHarness app, String request) =>
    app.network.suitRequests.where((item) => item.request == request).length;

/// The payload that the QR on screen encodes, or null.
String? _qrPayload(WidgetTester tester) {
  final codes = find.descendant(
    of: _key("tag-qr"),
    matching: find.byType(BarcodeWidget),
  );
  if (codes.evaluate().isEmpty) {
    return null;
  }
  return utf8.decode(tester.widget<BarcodeWidget>(codes).data);
}

/// The app on the suit screen of suit 5, with [later] queued for the tag
/// requests.
Future<AppHarness> _openSuit(
  WidgetTester tester, {
  bool enabled = true,
  bool catchable = false,
  List<(String, ConventionReply)> later = const [],
  FakeTagShare? share,
}) async {
  tester.view.physicalSize = const Size(1200, 7200);
  addTearDown(tester.view.resetPhysicalSize);
  final network = ScriptedNetwork([200]);
  for (var i = 0; i < 6; i++) {
    network
      ..enqueueSuit(_list, ConventionReply.list([_fursuit(enabled: enabled)]))
      ..enqueueSuit(
        _activations,
        ConventionReply.list([_activation(catchable: catchable)]),
      );
  }
  for (final (request, reply) in later) {
    network.enqueueSuit(request, reply);
  }
  final app = await pumpApp(
    tester,
    session: FakeAuthSession(initial: const AuthSignedIn()),
    network: network,
    tagShare: share,
  );
  await app.tap("nav-suits");
  await app.tap("suit-row-5");
  expect(_top(app), AppPaths.suit(5));
  return app;
}

/// The app on the tag screen of suit 5, after [first] answered the read.
Future<AppHarness> _openTag(
  WidgetTester tester,
  ConventionReply first, {
  bool catchable = false,
  List<(String, ConventionReply)> later = const [],
  FakeTagShare? share,
}) async {
  final app = await _openSuit(
    tester,
    catchable: catchable,
    later: [(_readTag, first), ...later],
    share: share,
  );
  await app.tap("suit-show-tag");
  expect(_top(app), AppPaths.suitTag(5));
  return app;
}

Future<void> _confirmReplace(AppHarness app) async {
  await app.tap("tag-more-menu");
  await app.tap("tag-replace");
  expect(find.text(FursuitStrings.replaceTitle), findsOneWidget);
  await app.tap("replace-confirm");
}

void main() {
  group("display", () {
    testWidgets("the suit screen opens the tag only on request, and the tag "
        "screen shows the code, the name, the version, and the session "
        "state", (tester) async {
      final app = await _openSuit(tester, later: [(_readTag, _tag(1))]);
      expect(_key("suit-show-tag"), findsOneWidget);
      expect(_count(app, _readTag), 0);

      await app.tap("suit-show-tag");

      expect(_count(app, _readTag), 1);
      expect(_qrPayload(tester), fakePayload);
      expect(tester.widget<Text>(_key("tag-name")).data, "Alpha");
      expect(find.text(FursuitStrings.tagVersion(1)), findsWidgets);
      // One notice says that the suit is not out, and no badge repeats it.
      expect(find.textContaining("Out for catching is off"), findsOneWidget);
      expect(_key("tag-status"), findsNothing);
      expect(find.text(FursuitStrings.manageSuit), findsOneWidget);
      expect(find.text(FursuitStrings.printActualSize), findsOneWidget);
    });

    testWidgets("My Suits offers a direct QR shortcut without opening Suit "
        "Detail first, and Manage suit returns to Suit Detail", (tester) async {
      tester.view.physicalSize = const Size(1200, 7200);
      addTearDown(tester.view.resetPhysicalSize);
      final network = ScriptedNetwork([200]);
      for (var i = 0; i < 6; i++) {
        network
          ..enqueueSuit(_list, ConventionReply.list([_fursuit()]))
          ..enqueueSuit(_activations, ConventionReply.list([_activation()]));
      }
      network.enqueueSuit(_readTag, _tag(1));
      final app = await pumpApp(
        tester,
        session: FakeAuthSession(initial: const AuthSignedIn()),
        network: network,
      );
      await app.tap("nav-suits");
      expect(_count(app, _readTag), 0);

      await app.tap("suit-qr-5");
      expect(_top(app), AppPaths.suitTag(5));
      expect(_count(app, _readTag), 1);

      await tester.tap(find.text(FursuitStrings.manageSuit));
      await app.settle();
      expect(_top(app), AppPaths.suit(5));
    });

    testWidgets("a catchable suit shows that it is out for catching", (
      tester,
    ) async {
      final app = await _openTag(tester, _tag(1), catchable: true);

      expect(find.text(FursuitStrings.badgeCatchable), findsOneWidget);
      expect(
        find.text(FursuitStrings.outForCatchingAt("Test Con")),
        findsOneWidget,
      );
      expect(_key("tag-not-catchable-banner"), findsNothing);
      // Disposing the container cancels the live session's expiry timer
      // before the test checks for pending timers.
      await tester.pumpWidget(const SizedBox());
      app.container.dispose();
    });

    for (final (label, status, participates, reason) in [
      ("a closed convention", "paused", true, FursuitStrings.conventionClosed),
      (
        "a suit that does not participate",
        "active",
        false,
        FursuitStrings.participateFirst,
      ),
    ]) {
      testWidgets("$label gives its reason in the notice, and not the advice "
          "to turn catching on", (tester) async {
        tester.view.physicalSize = const Size(1200, 7200);
        addTearDown(tester.view.resetPhysicalSize);
        final row = _activation()
            .replaceFirst('"is_active": true', '"is_active": $participates')
            .replaceFirst(
              '"is_eligible": true',
              '"is_eligible": ${status == "active"}',
            );
        final network =
            ScriptedNetwork.withConventions(
                [200],
                [ProfileReply.complete],
                selections: [
                  ConventionReply.selection(
                    enrollmentJson(convention: conventionJson(status: status)),
                  ),
                ],
              )
              ..enqueueSuit(_list, ConventionReply.list([_fursuit()]))
              ..enqueueSuit(_activations, ConventionReply.list([row]))
              ..enqueueSuit(_readTag, _tag(1));
        final app = await pumpApp(
          tester,
          session: FakeAuthSession(initial: const AuthSignedIn()),
          network: network,
        );
        await app.tap("nav-suits");
        await app.tap("suit-qr-5");

        expect(find.text("Out for catching is off. $reason"), findsOneWidget);
        expect(find.textContaining("Turn it on"), findsNothing);
        expect(find.text(FursuitStrings.manageSuit), findsOneWidget);
        expect(_key("tag-status"), findsNothing);
      });
    }

    for (final brightness in Brightness.values) {
      testWidgets("the code is black on pure white in the ${brightness.name} "
          "theme", (tester) async {
        tester.platformDispatcher.platformBrightnessTestValue = brightness;
        addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
        await _openTag(tester, _tag(1));

        final code = tester.widget<BarcodeWidget>(
          find.descendant(
            of: _key("tag-qr"),
            matching: find.byType(BarcodeWidget),
          ),
        );
        expect(Theme.of(tester.element(_key("tag-qr"))).brightness, brightness);
        expect(code.color, const Color(0xFF000000));
        expect(code.backgroundColor, const Color(0xFFFFFFFF));
        final card = tester.widget<Material>(
          find
              .descendant(
                of: _key("tag-qr-card"),
                matching: find.byType(Material),
              )
              .first,
        );
        expect(card.color, const Color(0xFFFFFFFF));
        // Material 3 tints a raised surface only through this color.
        expect(card.surfaceTintColor, Colors.transparent);
      });
    }

    testWidgets("a disabled suit cannot open its tag and says why", (
      tester,
    ) async {
      final app = await _openSuit(tester, enabled: false);

      final button = tester.widget<TailTagButton>(_key("suit-show-tag"));
      expect(button.onPressed, isNull);
      expect(_key("suit-show-tag-disabled"), findsOneWidget);
      expect(
        tester.widget<Text>(_key("suit-show-tag-disabled")).data,
        FursuitStrings.suitDisabled,
      );
      await app.tap("suit-show-tag");
      expect(_top(app), AppPaths.suit(5));
    });

    testWidgets("a server without tag operations shows that tags are not "
        "available, and Try again reads again", (tester) async {
      final app = await _openTag(
        tester,
        _error(404, "not_found"),
        later: [(_readTag, _tag(1))],
      );
      expect(find.text(FursuitStrings.tagsUnavailable), findsOneWidget);
      expect(_qrPayload(tester), isNull);

      await tester.tap(find.text("Try again"));
      await app.settle();

      expect(_count(app, _readTag), 2);
      expect(_qrPayload(tester), fakePayload);
      expect(find.text(FursuitStrings.tagsUnavailable), findsNothing);
    });
  });

  testWidgets("a failed suit list read on the tag screen offers Try again", (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 5400);
    addTearDown(tester.view.resetPhysicalSize);
    final network = ScriptedNetwork([200])
      ..enqueueHome("/api/fursuits/", const ConventionReply(status: 500))
      ..enqueueSuit(_list, const ConventionReply(status: 500))
      ..enqueueSuit(_list, ConventionReply.list([_fursuit()]))
      ..enqueueSuit(_readTag, _tag(1));
    final app = await pumpApp(
      tester,
      session: FakeAuthSession(initial: const AuthSignedIn()),
      network: network,
    );
    // The tag screen opens with no suit list read before it.
    unawaited(app.container.read(routerProvider).push(AppPaths.suitTag(5)));
    await app.settle();
    expect(find.byKey(const Key("suits-banner")), findsOneWidget);
    expect(_qrPayload(tester), isNull);

    await tester.tap(
      find.descendant(
        of: find.byKey(const Key("suits-banner")),
        matching: find.text("Try again"),
      ),
    );
    await app.settle();

    expect(find.byKey(const Key("suits-banner")), findsNothing);
    expect(_qrPayload(tester), fakePayload);
  });

  testWidgets("a refused read shows the generic error", (tester) async {
    await _openTag(tester, _error(403, "permission_denied"));

    expect(find.text(UiStrings.unknownError), findsOneWidget);
    expect(_qrPayload(tester), isNull);
  });

  group("tag image", () {
    testWidgets("share sends a 2400 × 1800 PNG named without the payload or "
        "the suit name, and opening the screen clears old images", (
      tester,
    ) async {
      final share = FakeTagShare();
      final app = await _openTag(tester, _tag(1), share: share);
      final clearsBefore = share.clears;
      expect(clearsBefore, greaterThan(0));

      await tester.tap(find.text(FursuitStrings.shareTagImage));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(seconds: 1)),
      );
      await app.settle();

      expect(share.shares, [
        (
          fileName: "tailtag-tag.png",
          width: 2400,
          height: 1800,
          mimeType: "image/png",
        ),
      ]);
      expect(find.byKey(const Key("tag-banner")), findsNothing);
    });

    testWidgets("a failed share shows a banner", (tester) async {
      final share = FakeTagShare()..failNext = Exception("sheet failed");
      final app = await _openTag(tester, _tag(1), share: share);

      await tester.tap(find.text(FursuitStrings.shareTagImage));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(seconds: 1)),
      );
      await app.settle();

      expect(find.text(FursuitStrings.shareFailed), findsOneWidget);
    });
  });

  group("replacement", () {
    testWidgets("a confirmed replacement sends the shown version, shows the "
        "new tag, and leaves the session alone", (tester) async {
      final app = await _openTag(
        tester,
        _tag(1),
        catchable: true,
        later: [(_replaceTag, _tag(2))],
      );
      final writesBefore = app.network.suitRequests
          .where((item) => item.request.startsWith("PUT"))
          .length;

      await _confirmReplace(app);

      final sent = app.network.suitRequests.singleWhere(
        (item) => item.request == _replaceTag,
      );
      expect(jsonDecode(sent.body), {"expected_version": 1});
      expect(find.text(FursuitStrings.tagReplaced), findsOneWidget);
      expect(find.text(FursuitStrings.tagVersion(2)), findsWidgets);
      expect(
        find.text(FursuitStrings.outForCatchingAt("Test Con")),
        findsOneWidget,
      );
      expect(
        app.network.suitRequests
            .where((item) => item.request.startsWith("PUT"))
            .length,
        writesBefore,
      );
      await tester.pumpWidget(const SizedBox());
      app.container.dispose();
    });

    testWidgets("a read that started before a replacement cannot bring back "
        "the old tag", (tester) async {
      final app = await _openTag(
        tester,
        _tag(1),
        later: [(_readTag, ConventionReply.stalled), (_replaceTag, _tag(2))],
      );
      // A foreground return starts a read, whose answer waits.
      app.container.read(foregroundSignalProvider.notifier).fire();
      await app.settle();

      await _confirmReplace(app);
      expect(find.text(FursuitStrings.tagVersion(2)), findsWidgets);
      // The read answers with the tag from before the replacement.
      app.network.releaseSuit(0, _tag(1));
      await app.settle();

      expect(find.text(FursuitStrings.tagVersion(2)), findsWidgets);
      expect(find.text(FursuitStrings.tagVersion(1)), findsNothing);
    });

    testWidgets("cancel in the dialog sends nothing", (tester) async {
      final app = await _openTag(tester, _tag(1));

      await app.tap("tag-more-menu");
      await app.tap("tag-replace");
      await app.tap("replace-cancel");

      expect(_count(app, _replaceTag), 0);
      expect(find.text(FursuitStrings.tagVersion(1)), findsWidgets);
    });

    final recoveries =
        <
          ({
            String label,
            ConventionReply answer,
            ConventionReply reread,
            String? banner,
            bool revoked,
          })
        >[
          (
            label: "a lost response, then a raised version",
            answer: ConventionReply.brokenConnection,
            reread: _tag(2),
            banner: FursuitStrings.tagChanged,
            revoked: false,
          ),
          (
            label: "a server error, then a raised version",
            answer: const ConventionReply(status: 502),
            reread: _tag(2),
            banner: FursuitStrings.tagChanged,
            revoked: false,
          ),
          (
            label: "a lost response, then the same version",
            answer: ConventionReply.brokenConnection,
            reread: _tag(1),
            banner: FursuitStrings.tagNotReplaced,
            revoked: false,
          ),
          (
            label: "a lost response, then a revoked tag",
            answer: ConventionReply.brokenConnection,
            reread: _tag(2, revoked: true),
            banner: null,
            revoked: true,
          ),
          (
            label: "a version conflict",
            answer: _error(409, "tag_version_conflict"),
            reread: _tag(3),
            banner: FursuitStrings.tagConflict,
            revoked: false,
          ),
        ];
    for (final c in recoveries) {
      testWidgets("${c.label} reads the tag, never sends the replacement "
          "again, and says what happened", (tester) async {
        final app = await _openTag(
          tester,
          _tag(1),
          later: [(_replaceTag, c.answer), (_readTag, c.reread)],
        );

        await _confirmReplace(app);

        expect(_count(app, _replaceTag), 1);
        expect(_count(app, _readTag), 2);
        expect(find.text(FursuitStrings.replaceTitle), findsNothing);
        expect(find.text(FursuitStrings.tagReplaced), findsNothing);
        if (c.banner case final banner?) {
          expect(find.text(banner), findsOneWidget);
          final more = tester.widget<IconButton>(_key("tag-more-menu"));
          expect(more.onPressed, isNotNull);
        } else {
          expect(find.byKey(const Key("tag-banner")), findsNothing);
        }
        expect(
          find.text(FursuitStrings.tagRevoked("Alpha")),
          c.revoked ? findsOneWidget : findsNothing,
        );
      });
    }

    for (final failed in [
      ConventionReply.brokenConnection,
      _error(409, "fursuit_disabled"),
    ]) {
      testWidgets("a failed check (${failed.status}) after a lost response "
          "hides the old code and offers Try again, which only reads and then "
          "resolves the check", (tester) async {
        final app = await _openTag(
          tester,
          _tag(1),
          later: [
            (_replaceTag, ConventionReply.brokenConnection),
            (_readTag, failed),
            (_readTag, _tag(2)),
          ],
        );

        await _confirmReplace(app);
        expect(find.text(FursuitStrings.tagCheckFailed), findsOneWidget);
        // The server may have replaced the tag, so the old code is gone.
        expect(_qrPayload(tester), isNull);
        expect(find.text(FursuitStrings.shareTagImage), findsNothing);

        await tester.tap(find.text("Try again"));
        await app.settle();

        expect(_count(app, _replaceTag), 1);
        expect(find.text(FursuitStrings.tagChanged), findsOneWidget);
        expect(find.text(FursuitStrings.tagVersion(2)), findsWidgets);
      });
    }

    testWidgets("another refusal shows a banner, keeps the tag, and claims no "
        "success", (tester) async {
      final app = await _openTag(
        tester,
        _tag(1),
        later: [(_replaceTag, _error(409, "fursuit_disabled"))],
      );

      await _confirmReplace(app);

      expect(find.text(FursuitStrings.suitDisabled), findsOneWidget);
      expect(find.text(FursuitStrings.tagReplaced), findsNothing);
      expect(_qrPayload(tester), fakePayload);
      expect(find.text(FursuitStrings.tagVersion(1)), findsWidgets);
    });
  });

  group("revoked tag", () {
    testWidgets("a revoked tag shows no code and gets a new tag at once", (
      tester,
    ) async {
      final app = await _openTag(
        tester,
        _tag(2, revoked: true),
        later: [(_replaceTag, _tag(3))],
      );
      expect(find.text(FursuitStrings.tagRevoked("Alpha")), findsOneWidget);
      expect(_qrPayload(tester), isNull);
      expect(find.text(FursuitStrings.shareTagImage), findsNothing);

      await app.tap("tag-get-new");

      final sent = app.network.suitRequests.singleWhere(
        (item) => item.request == _replaceTag,
      );
      expect(jsonDecode(sent.body), {"expected_version": 2});
      expect(find.text(FursuitStrings.replaceTitle), findsNothing);
      expect(find.text(FursuitStrings.newTagReady), findsOneWidget);
      expect(_qrPayload(tester), fakePayload);
    });
  });

  group("privacy and accessibility", () {
    testWidgets("an account change drops the payload and clears tag images", (
      tester,
    ) async {
      final share = FakeTagShare();
      final app = await _openTag(tester, _tag(1), share: share);
      final clearsBefore = share.clears;

      app.session.emit(const AuthSignedOut());
      await app.settle();

      expect(app.path, AppPaths.access);
      expect(find.byType(BarcodeWidget), findsNothing);
      expect(share.clears, greaterThan(clearsBefore));
    });

    testWidgets("the tag screen stays usable at 200% text scale, and the QR "
        "label holds no payload", (tester) async {
      final semantics = tester.ensureSemantics();
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await _openTag(tester, _tag(1));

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
          .map((node) => node.getSemanticsData().label)
          .toList();
      expect(
        labels,
        containsAllInOrder([
          contains(FursuitStrings.qrLabel("Alpha")),
          "Alpha",
          FursuitStrings.tagVersion(1),
          contains(FursuitStrings.outForCatchingOff("Alpha")),
          contains(FursuitStrings.shareTagImage),
        ]),
      );
      expect(labels.where((label) => label.contains("tailtag.app")), isEmpty);
      expect(labels.where((label) => label.contains("Scan with")), isEmpty);
      semantics.dispose();
    });
  });
}
