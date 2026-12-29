import "package:flutter/rendering.dart";
import "package:flutter/services.dart";
import "package:flutter_test/flutter_test.dart";
import "package:material_ui/material_ui.dart";
import "package:tailtag_mobile/app/router.dart";
import "package:tailtag_mobile/core/auth/auth_state.dart";
import "package:tailtag_mobile/core/fursuits/fursuit.dart";
import "package:tailtag_mobile/core/ui/tokens.dart";
import "package:tailtag_mobile/core/ui/widgets/focus_ring.dart";
import "package:tailtag_mobile/features/fursuits/fursuit_strings.dart";

import "../../support/app_test_support.dart";
import "../../support/auth_test_support.dart";
import "tag_badge_test.dart" show fakePayload;

/// The bundled font files of each family. The real fonts show where a word
/// breaks on a small phone. The test font is about twice as wide.
const Map<String, List<String>> _fonts = {
  TokenFontFamily.heading: [
    "assets/fonts/figtree/Figtree-VariableFont_wght.ttf",
  ],
  TokenFontFamily.body: [
    "assets/fonts/k2d/K2D-Regular.ttf",
    "assets/fonts/k2d/K2D-Medium.ttf",
    "assets/fonts/k2d/K2D-Bold.ttf",
  ],
};

const _photo = PickedPhoto(bytes: [0xFF, 0xD8, 0xFF, 0xD9], name: "suit.jpg");

/// When the suit was last out. The year is not the current one, so the date
/// has its longest form.
final DateTime _lastOut = DateTime(2024, 12, 25, 22, 30);

Finder _key(String key) => find.byKey(Key(key));

/// The app on the suit list, on a phone 360 px wide. The suit has a bio, and
/// its last catch session timed out.
Future<AppHarness> _openSuits(
  WidgetTester tester, {
  Brightness brightness = Brightness.light,
  double textScale = 1,
  double height = 2600,
}) async {
  tester.view
    ..devicePixelRatio = 1
    ..physicalSize = Size(360, height);
  tester.platformDispatcher
    ..platformBrightnessTestValue = brightness
    ..textScaleFactorTestValue = textScale;
  addTearDown(() {
    tester.view.reset();
    tester.platformDispatcher
      ..clearPlatformBrightnessTestValue()
      ..clearTextScaleFactorTestValue();
  });
  final expired = DateTime.now().toUtc().subtract(const Duration(days: 2));
  final started = expired.subtract(const Duration(hours: 12));
  const suit =
      '{"id": 5, "tailtag_id": "00000000-0000-4000-8000-000000000005", '
      '"name": "Midnight Velvet", "bio": "Coffee-powered lynx.", '
      '"photo_url": "https://media.test/5.jpg", '
      '"is_enabled": true, "catch_approval_mode": "manual"}';
  final activation =
      '{"fursuit_id": 5, "convention_id": 10, "is_active": true, '
      '"is_eligible": true, "activated_at": "2026-11-14T10:00:00Z", '
      '"deactivated_at": null, "catch_session": '
      '{"fursuit_id": 5, "convention_id": 10, "is_active": false, '
      '"started_at": "${started.toIso8601String()}", '
      '"expires_at": "${expired.toIso8601String()}", '
      '"ended_at": "${expired.toIso8601String()}", '
      '"end_reason": "expired"}}';
  final stats =
      '{"fursuit_id": 5, "catch_count": 24, "session_count": 3, '
      '"last_session_started_at": "${_lastOut.toUtc().toIso8601String()}"}';
  final network = ScriptedNetwork([200]);
  for (var i = 0; i < 6; i++) {
    network
      ..enqueueSuit("GET /api/fursuits/", ConventionReply.list([suit]))
      ..enqueueSuit(
        "GET /api/conventions/10/fursuit-activations/",
        ConventionReply.list([activation]),
      )
      ..enqueueSuit("GET /api/fursuits/stats/", ConventionReply.list([stats]));
  }
  network.enqueueSuit(
    "GET /api/fursuits/5/tag/",
    const ConventionReply(
      body:
          '{"fursuit_id": 5, "state": "current", "tag_version": 1, '
          '"payload": "$fakePayload"}',
    ),
  );
  final app = await pumpApp(
    tester,
    session: FakeAuthSession(initial: const AuthSignedIn()),
    network: network,
    photoSource: FakePhotoSource()..results.add(_photo),
  );
  await app.tap("nav-suits");
  expect(_key("suit-row-5"), findsOneWidget);
  return app;
}

/// Each screen of the feature, by how to open it from the suit list.
final Map<String, Future<void> Function(AppHarness app)> _screens = {
  "suit list": (app) async {},
  "add form": (app) => app.tap("suits-register"),
  "add form with a photo": (app) async {
    await app.tap("suits-register");
    await app.tap("register-photo");
    await app.tap("photo-choose");
  },
  "suit detail": (app) => app.tap("suit-row-5"),
  "edit form": (app) async {
    await app.tap("suit-row-5");
    await app.tap("suit-edit");
  },
  "TailTag screen": (app) => app.tap("suit-qr-5"),
};

/// Each word that a shown text breaks in the middle.
List<String> _brokenWords(WidgetTester tester) {
  final broken = <String>[];
  for (final element in find.byType(RichText).hitTestable().evaluate()) {
    final paragraph = element.renderObject! as RenderParagraph;
    final text = paragraph.text.toPlainText();
    for (final word in RegExp(r"\S+").allMatches(text)) {
      final boxes = paragraph.getBoxesForSelection(
        TextSelection(baseOffset: word.start, extentOffset: word.end),
      );
      if (boxes.map((box) => box.top.round()).toSet().length > 1 &&
          !word.group(0)!.contains("-")) {
        broken.add("${word.group(0)} in: $text");
      }
    }
  }
  return broken;
}

/// Whether the ring around [control] shows.
bool _ringShows(WidgetTester tester, Finder control) {
  final box = tester.widget<DecoratedBox>(
    find
        .descendant(
          of: find
              .ancestor(of: control, matching: find.byType(FocusRing))
              .first,
          matching: find.byWidgetPredicate(
            (widget) =>
                widget is DecoratedBox &&
                widget.position == DecorationPosition.foreground,
          ),
        )
        .first,
  );
  return box.decoration is ShapeDecoration;
}

void main() {
  setUpAll(() async {
    for (final MapEntry(key: family, value: assets) in _fonts.entries) {
      final loader = FontLoader(family);
      for (final asset in assets) {
        loader.addFont(rootBundle.load(asset));
      }
      await loader.load();
    }
  });

  for (final brightness in Brightness.values) {
    for (final textScale in const [1.0, 2.0]) {
      for (final MapEntry(key: name, value: open) in _screens.entries) {
        testWidgets("the $name on a phone 360 px wide, in ${brightness.name}, "
            "at ${(textScale * 100).round()}% text, meets the guidelines and "
            "breaks no word", (tester) async {
          final semantics = tester.ensureSemantics();
          final app = await _openSuits(
            tester,
            brightness: brightness,
            textScale: textScale,
          );
          await open(app);

          expect(tester.takeException(), isNull);
          expect(
            Theme.of(tester.element(find.byType(Scaffold).last)).brightness,
            brightness,
          );
          for (final guideline in [
            androidTapTargetGuideline,
            iOSTapTargetGuideline,
            textContrastGuideline,
            labeledTapTargetGuideline,
          ]) {
            await expectLater(tester, meetsGuideline(guideline));
          }
          expect(_brokenWords(tester), isEmpty);
          semantics.dispose();
        });
      }
    }
  }

  testWidgets("each new card and box shows the focus ring from the keyboard", (
    tester,
  ) async {
    final app = await _openSuits(tester);

    Future<void> expectRing(String key) async {
      final control = _key(key);
      for (var i = 0; i < 30 && !_ringShows(tester, control); i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
      }
      expect(_ringShows(tester, control), isTrue, reason: key);
    }

    await expectRing("suit-row-5");
    // The QR button in the card shows its own ring, and not that of the card.
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    expect(_ringShows(tester, _key("suit-row-5")), isFalse);
    await expectRing("suits-add-card");

    // Enter on the focused card opens the add form.
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await app.settle();
    await expectRing("register-photo");
  });

  testWidgets("the screen reader reads each card as one button, and the QR "
      "button names its suit", (tester) async {
    final semantics = tester.ensureSemantics();
    final app = await _openSuits(tester);

    expect(
      tester.getSemantics(_key("suit-row-5")),
      isSemantics(
        label:
            "Midnight Velvet\n${FursuitStrings.badgeParticipating}\n"
            "Catches, 24\nLast session, Dec 25, 2024, 10:30 PM",
        isButton: true,
        hasTapAction: true,
      ),
    );
    expect(
      tester.getSemantics(_key("suit-qr-5")),
      isSemantics(
        tooltip: "Show tag for Midnight Velvet",
        isButton: true,
        hasTapAction: true,
      ),
    );
    expect(
      tester.getSemantics(_key("suits-add-card")),
      isSemantics(
        label: FursuitStrings.registerSuit,
        isButton: true,
        hasTapAction: true,
      ),
    );

    await app.tap("suits-add-card");
    expect(
      tester.getSemantics(_key("register-photo")),
      isSemantics(
        label: FursuitStrings.addPhoto,
        isButton: true,
        hasTapAction: true,
      ),
    );
    semantics.dispose();
  });

  testWidgets("on a short screen at 200% text scale, a refused name scrolls "
      "into view, and a failed save scrolls up to its banner", (tester) async {
    final app = await _openSuits(tester, textScale: 2, height: 640);
    await app.tap("suit-row-5");
    await app.tap("suit-edit");
    app.network
      ..enqueueSuit(
        "PATCH /api/fursuits/5/",
        const ConventionReply(status: 400, body: '{"name": ["Bad name."]}'),
      )
      ..enqueueSuit(
        "PATCH /api/fursuits/5/",
        const ConventionReply(status: 403),
      );
    await tester.ensureVisible(_key("edit-name"));
    await tester.enterText(_key("edit-name"), "Bravo");
    await app.tap("edit-save");
    expect(find.text("Bad name.").hitTestable(), findsOneWidget);

    await app.tap("edit-save");
    expect(find.text(FursuitStrings.notEligible).hitTestable(), findsOneWidget);
    expect(app.path, isNot(AppPaths.access));
  });
}
