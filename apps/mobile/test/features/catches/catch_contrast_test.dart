import "package:flutter_test/flutter_test.dart";
import "package:material_ui/material_ui.dart";
import "package:tailtag_mobile/core/ui/tailtag_theme.dart";
import "package:tailtag_mobile/features/catches/suit_photo.dart";

import "support/catch_screens.dart";

/// The contrast of the catch list, the detail, and the scan screens, with the
/// test font. The thin letters of the real fonts give wrong ratios on some
/// platforms, as `suit_contrast_test.dart` explains, so this file must not
/// load them. `catch_look_test.dart` checks the same screens with the real
/// fonts.
void main() {
  for (final brightness in Brightness.values) {
    for (final textScale in const [1.0, 2.0]) {
      for (final MapEntry(key: name, value: (answer, open))
          in catchScreens.entries) {
        testWidgets("the text of the $name has enough contrast in "
            "${brightness.name}, at ${(textScale * 100).round()}% text", (
          tester,
        ) async {
          final semantics = tester.ensureSemantics();
          final (app, scanners) = await openCatchesOnPhone(
            tester,
            brightness: brightness,
            textScale: textScale,
            answer: answer,
            // The test font is about twice as wide, so the screens are taller.
            size: const Size(360, 6000),
          );
          await open(app, scanners);

          expect(tester.takeException(), isNull);
          await expectLater(tester, meetsGuideline(textContrastGuideline));
          semantics.dispose();
        });
      }
    }
  }

  for (final (name, photo) in [
    ("white", const Color(0xFFFFFFFF)),
    ("black", const Color(0xFF000000)),
  ]) {
    testWidgets("the text over a $name photo has enough contrast", (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTailTagTheme(),
          home: Scaffold(
            body: ColoredBox(
              color: photo,
              child: const Column(
                mainAxisAlignment: MainAxisAlignment.end,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  PhotoCaption(
                    children: [
                      Text(
                        "Midnight Velvet",
                        style: TextStyle(
                          color: PhotoCaption.textColor,
                          fontSize: 22,
                        ),
                      ),
                      Text(
                        "Mon, Nov 9, 10:00 AM",
                        style: TextStyle(
                          color: PhotoCaption.textColor,
                          fontSize: 14,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      );

      await expectLater(tester, meetsGuideline(textContrastGuideline));
      semantics.dispose();
    });
  }
}
