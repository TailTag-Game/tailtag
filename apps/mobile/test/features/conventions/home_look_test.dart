import "package:flutter/rendering.dart";
import "package:flutter/services.dart";
import "package:flutter_test/flutter_test.dart";
import "package:material_ui/material_ui.dart";
import "package:tailtag_mobile/features/conventions/convention_strings.dart";
import "package:tailtag_mobile/features/conventions/home_rows.dart";

import "../../support/look_test_support.dart";
import "support/home_fixtures.dart";
import "support/no_convention_fixtures.dart";

Finder _key(String key) => find.byKey(Key(key));

void main() {
  setUpAll(loadBundledFonts);

  for (final brightness in Brightness.values) {
    for (final textScale in const [1.0, 2.0]) {
      for (final MapEntry(key: name, value: (fill, open))
          in homeScreens.entries) {
        testWidgets("the $name on a phone 360 px wide, in ${brightness.name}, "
            "at ${(textScale * 100).round()}% text, meets the guidelines and "
            "breaks no word", (tester) async {
          final semantics = tester.ensureSemantics();
          final app = await openHomeOnPhone(
            tester,
            brightness: brightness,
            textScale: textScale,
            fill: fill,
          );
          await open(app);

          expect(tester.takeException(), isNull);
          // home_contrast_test.dart checks the text contrast.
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

  for (final brightness in Brightness.values) {
    for (final textScale in const [1.0, 2.0]) {
      for (final MapEntry(key: name, value: (joined, open))
          in noConventionScreens.entries) {
        testWidgets("with no convention, the $name on a phone 360 px wide, in "
            "${brightness.name}, at ${(textScale * 100).round()}% text, meets "
            "the guidelines and breaks no word (#653)", (tester) async {
          final semantics = tester.ensureSemantics();
          final app = await openNoConvention(
            tester,
            network: noConventionNetwork(joined: joined),
            brightness: brightness,
            textScale: textScale,
            size: const Size(360, 3600),
          );
          await open(app);

          expect(tester.takeException(), isNull);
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

  testWidgets("the counts sit side by side only while each label fits", (
    tester,
  ) async {
    for (final (scale, stacked) in [(1.0, false), (1.2, true), (2.0, true)]) {
      await openHomeOnPhone(tester, textScale: scale);
      final first = tester.getTopLeft(_key("home-count-catches"));
      final second = tester.getTopLeft(_key("home-count-participating"));

      expect(second.dy > first.dy, stacked, reason: "at $scale");
      expect(brokenWords(tester), isEmpty, reason: "at $scale");
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets("two full tiles and a part of a third show, or one and a part of "
      "a second at large text", (tester) async {
    for (final (scale, full) in [(1.0, 2), (1.3, 2), (2.0, 1)]) {
      await openHomeOnPhone(tester, textScale: scale);
      final tiles = [
        for (final id in [1, 2, 3]) tester.getRect(_key("home-catch-$id")),
      ];
      final right = 360 - homeInset.right;

      expect(tiles[full - 1].right, lessThan(right), reason: "at $scale");
      expect(tiles[full].left, lessThan(right), reason: "at $scale");
      expect(tiles[full].right, greaterThan(360), reason: "at $scale");
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets("the picker title is not cut off at 200% text", (tester) async {
    final app = await openHomeOnPhone(tester, textScale: 2);
    await app.tap("convention-change");

    final title = tester.renderObject<RenderParagraph>(
      find.text(ConventionStrings.pickerTitle),
    );
    expect(title.didExceedMaxLines, isFalse);
    expect(title.size.width, greaterThanOrEqualTo(title.textSize.width));
  });

  testWidgets("the count badge has the same size at 200% text, and the screen "
      "reader reads the count", (tester) async {
    final semantics = tester.ensureSemantics();
    Finder label() => find.descendant(
      of: _key("nav-requests-badge"),
      matching: find.text("4"),
    );
    await openHomeOnPhone(tester);
    final size = tester.getSize(label());
    await tester.pumpWidget(const SizedBox());

    await openHomeOnPhone(tester, textScale: 2);
    expect(tester.getSize(label()), size);
    expect(find.bySemanticsLabel(RegExp(r"4\s+Requests")), findsOneWidget);
    semantics.dispose();
  });

  testWidgets("each tile shows the focus ring from the keyboard", (
    tester,
  ) async {
    await openHomeOnPhone(tester);
    for (final key in ["home-catch-1", "home-suit-5"]) {
      final tile = find.descendant(
        of: _key(key),
        matching: find.byType(InkWell),
      );
      for (var i = 0; i < 30 && !ringShows(tester, tile); i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
      }
      expect(ringShows(tester, tile), isTrue, reason: key);
    }
  });
}
