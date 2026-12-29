import "package:flutter/rendering.dart";
import "package:flutter/services.dart";
import "package:flutter_test/flutter_test.dart";
import "package:material_ui/material_ui.dart";
import "package:tailtag_mobile/app/router.dart";
import "package:tailtag_mobile/core/ui/tokens.dart";
import "package:tailtag_mobile/core/ui/widgets/focus_ring.dart";
import "package:tailtag_mobile/features/fursuits/fursuit_strings.dart";

import "../../support/app_test_support.dart";
import "support/suit_screens.dart";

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

Finder _key(String key) => find.byKey(Key(key));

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
      for (final MapEntry(key: name, value: open) in suitScreens.entries) {
        testWidgets("the $name on a phone 360 px wide, in ${brightness.name}, "
            "at ${(textScale * 100).round()}% text, meets the guidelines and "
            "breaks no word", (tester) async {
          final semantics = tester.ensureSemantics();
          final app = await openSuitsOnPhone(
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
          // suit_contrast_test.dart checks the text contrast.
          for (final guideline in [
            androidTapTargetGuideline,
            iOSTapTargetGuideline,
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
    final app = await openSuitsOnPhone(tester);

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

  testWidgets("the add card has its icon in the center with the text below it, "
      "as the photo box of the add form", (tester) async {
    final app = await openSuitsOnPhone(tester);

    void expectCentered(String key, IconData icon, String label) {
      final box = tester.getRect(_key(key));
      final iconAt = tester.getRect(
        find.descendant(of: _key(key), matching: find.byIcon(icon)),
      );
      final labelAt = tester.getRect(
        find.descendant(of: _key(key), matching: find.text(label)),
      );
      expect(iconAt.center.dx, moreOrLessEquals(box.center.dx));
      expect(labelAt.center.dx, moreOrLessEquals(box.center.dx));
      expect(labelAt.top, greaterThan(iconAt.bottom));
    }

    expectCentered("suits-add-card", Icons.add, FursuitStrings.registerSuit);
    final size = tester.getSize(_key("suits-add-card"));
    await app.tap("suits-add-card");
    expectCentered(
      "register-photo",
      Icons.photo_camera_outlined,
      FursuitStrings.addPhoto,
    );
    expect(tester.getSize(_key("register-photo")), size);
  });

  testWidgets("the screen reader reads each card as one button, and the QR "
      "button names its suit", (tester) async {
    final semantics = tester.ensureSemantics();
    final app = await openSuitsOnPhone(tester);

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
    final app = await openSuitsOnPhone(tester, textScale: 2, height: 640);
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
