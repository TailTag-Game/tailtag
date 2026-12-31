import "package:flutter/services.dart";
import "package:flutter_test/flutter_test.dart";
import "package:material_ui/material_ui.dart";
import "package:tailtag_mobile/features/catches/suit_photo.dart";

import "../../support/look_test_support.dart";
import "support/catch_screens.dart";

Finder _key(String key) => find.byKey(Key(key));

void main() {
  setUpAll(loadBundledFonts);

  for (final brightness in Brightness.values) {
    for (final textScale in const [1.0, 2.0]) {
      for (final MapEntry(key: name, value: (answer, open))
          in catchScreens.entries) {
        testWidgets("the $name on a phone 360 px wide, in ${brightness.name}, "
            "at ${(textScale * 100).round()}% text, meets the guidelines and "
            "breaks no word", (tester) async {
          final semantics = tester.ensureSemantics();
          final (app, scanners) = await openCatchesOnPhone(
            tester,
            brightness: brightness,
            textScale: textScale,
            answer: answer,
          );
          await open(app, scanners);

          expect(tester.takeException(), isNull);
          // catch_contrast_test.dart checks the text contrast.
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

  testWidgets("the name and the date sit over the photo up to 130% text, and "
      "below it above that", (tester) async {
    for (final (scale, over) in [(1.0, true), (1.3, true), (1.4, false)]) {
      final (app, scanners) = await openCatchesOnPhone(
        tester,
        textScale: scale,
      );
      await openDetail(app, scanners);

      final photo = tester.getRect(find.byType(SuitPhoto));
      for (final key in ["catch-detail-name", "catch-detail-date"]) {
        final text = tester.getRect(_key(key));
        expect(
          over
              ? text.top > photo.center.dy && text.bottom < photo.bottom
              : text.top >= photo.bottom,
          isTrue,
          reason: "$key at $scale",
        );
      }
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets("in landscape, the large photo fits on the screen", (
    tester,
  ) async {
    for (final open in [openDetail, openPreview]) {
      final (app, scanners) = await openCatchesOnPhone(
        tester,
        size: const Size(800, 360),
      );
      await open(app, scanners);

      expect(tester.takeException(), isNull);
      final photo = tester.getSize(
        find
            .descendant(
              of: find.byType(SuitPhoto),
              matching: find.byType(ClipRRect),
            )
            .first,
      );
      expect(photo.height, inInclusiveRange(100, 304));
      expect(photo.width, photo.height);
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets("in landscape, the whole message of a result shows above its "
      "buttons", (tester) async {
    final (app, scanners) = await openCatchesOnPhone(
      tester,
      // A Pixel 11 without its status bar and its gesture bar.
      size: const Size(924, 363),
    );
    await openPreview(app, scanners);
    await app.tap("scan-confirm");

    final buttons = tester.getRect(_key("scan-again")).top;
    expect(tester.getRect(_key("scan-result-title")).top, greaterThan(0));
    expect(
      tester.getRect(_key("scan-result-body")).bottom,
      lessThanOrEqualTo(buttons),
    );
    expect(tester.getRect(_key("scan-see-requests")).top, buttons);
  });

  testWidgets("on a small photo in landscape, the name sits below the photo", (
    tester,
  ) async {
    final (app, scanners) = await openCatchesOnPhone(
      tester,
      size: const Size(640, 320),
    );
    await openDetail(app, scanners);

    expect(find.byType(PhotoCaption), findsNothing);
    expect(
      tester.getRect(_key("catch-detail-name")).top,
      greaterThanOrEqualTo(tester.getRect(find.byType(SuitPhoto)).bottom),
    );
  });

  testWidgets("the preview keeps its layout while a keyboard covers a part of "
      "a landscape phone", (tester) async {
    final (app, scanners) = await openCatchesOnPhone(
      tester,
      size: const Size(800, 360),
    );
    await openPreview(app, scanners);
    tester.view.viewInsets = const FakeViewPadding(bottom: 200);
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
  });

  testWidgets("each tile shows the focus ring from the keyboard", (
    tester,
  ) async {
    final (app, _) = await openCatchesOnPhone(tester);
    await app.tap("nav-catches");
    final tile = find
        .descendant(of: _key("catch-row-1"), matching: find.byType(InkWell))
        .first;
    for (var i = 0; i < 30 && !ringShows(tester, tile); i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
    }
    expect(ringShows(tester, tile), isTrue);
  });
}
