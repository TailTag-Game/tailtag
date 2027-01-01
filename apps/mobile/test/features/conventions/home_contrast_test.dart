import "package:flutter_test/flutter_test.dart";
import "package:material_ui/material_ui.dart";

import "support/home_fixtures.dart";
import "support/no_convention_fixtures.dart";

/// The contrast of home and the picker, with the test font. The thin letters
/// of the real fonts give wrong ratios on some platforms, as
/// `suit_contrast_test.dart` explains, so this file must not load them.
/// `home_look_test.dart` checks the same screens with the real fonts.
void main() {
  for (final brightness in Brightness.values) {
    for (final textScale in const [1.0, 2.0]) {
      for (final MapEntry(key: name, value: (fill, open))
          in homeScreens.entries) {
        testWidgets("the text of the $name has enough contrast in "
            "${brightness.name}, at ${(textScale * 100).round()}% text", (
          tester,
        ) async {
          final semantics = tester.ensureSemantics();
          final app = await openHomeOnPhone(
            tester,
            brightness: brightness,
            textScale: textScale,
            fill: fill,
            // The test font is about twice as wide, so the screens are taller.
            height: 6000,
          );
          await open(app);

          expect(tester.takeException(), isNull);
          // The guideline skips text that is off the screen, so each screen
          // must show from top to bottom. The rows still scroll sideways, and
          // their tiles all look the same.
          for (final state in tester.stateList<ScrollableState>(
            find.byType(Scrollable).hitTestable(),
          )) {
            if (state.position.axis == Axis.vertical) {
              expect(state.position.maxScrollExtent, 0);
            }
          }
          await expectLater(tester, meetsGuideline(textContrastGuideline));
          semantics.dispose();
        });
      }
      for (final MapEntry(key: name, value: (joined, open))
          in noConventionScreens.entries) {
        testWidgets("with no convention, the text of the $name has enough "
            "contrast in ${brightness.name}, at "
            "${(textScale * 100).round()}% text (#653)", (tester) async {
          final semantics = tester.ensureSemantics();
          final app = await openNoConvention(
            tester,
            network: noConventionNetwork(joined: joined),
            brightness: brightness,
            textScale: textScale,
            size: const Size(360, 6000),
          );
          await open(app);

          expect(tester.takeException(), isNull);
          await expectLater(tester, meetsGuideline(textContrastGuideline));
          semantics.dispose();
        });
      }
    }
  }
}
