import "package:flutter_test/flutter_test.dart";
import "package:material_ui/material_ui.dart";

import "support/suit_screens.dart";

/// The contrast guideline reads the drawn pixels and takes the most common
/// color as the text color. The thin letters of the real fonts have blended
/// edges that each platform draws in its own way, so small text gives a wrong
/// ratio. The test font has solid glyphs, which give the exact colors. A font
/// stays loaded for a whole file, so this file must not load the real fonts.
/// `suit_look_test.dart` checks the same screens with them.
void main() {
  for (final brightness in Brightness.values) {
    for (final textScale in const [1.0, 2.0]) {
      for (final MapEntry(key: name, value: open) in suitScreens.entries) {
        testWidgets("the text of the $name has enough contrast in "
            "${brightness.name}, at ${(textScale * 100).round()}% text", (
          tester,
        ) async {
          final semantics = tester.ensureSemantics();
          final app = await openSuitsOnPhone(
            tester,
            brightness: brightness,
            textScale: textScale,
            // The test font is about twice as wide, so the screens are taller.
            height: 6000,
          );
          await open(app);

          expect(tester.takeException(), isNull);
          expect(
            Theme.of(tester.element(find.byType(Scaffold).last)).brightness,
            brightness,
          );
          // The guideline skips text that is off the screen, so the whole
          // screen must show. A long text can still scroll inside its field.
          for (final scrollable
              in find.byType(Scrollable).hitTestable().evaluate()) {
            if (scrollable.findAncestorWidgetOfExactType<EditableText>() ==
                null) {
              final state =
                  (scrollable as StatefulElement).state as ScrollableState;
              expect(state.position.maxScrollExtent, 0);
            }
          }
          await expectLater(tester, meetsGuideline(textContrastGuideline));
          semantics.dispose();
        });
      }
    }
  }
}
