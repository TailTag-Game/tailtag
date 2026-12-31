import "package:flutter/services.dart";
import "package:flutter_test/flutter_test.dart";
import "package:material_ui/material_ui.dart";
import "package:tailtag_mobile/app/router.dart";
import "package:tailtag_mobile/features/fursuits/fursuit_strings.dart";

import "../../support/app_test_support.dart";
import "../../support/look_test_support.dart";
import "support/suit_screens.dart";

Finder _key(String key) => find.byKey(Key(key));

void main() {
  setUpAll(loadBundledFonts);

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
          expect(brokenWords(tester), isEmpty);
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
      for (var i = 0; i < 30 && !ringShows(tester, control); i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
      }
      expect(ringShows(tester, control), isTrue, reason: key);
    }

    await expectRing("suit-row-5");
    // The QR button in the card shows its own ring, and not that of the card.
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    expect(ringShows(tester, _key("suit-row-5")), isFalse);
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
