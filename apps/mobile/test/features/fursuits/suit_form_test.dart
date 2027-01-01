import "package:flutter_test/flutter_test.dart";
import "package:material_ui/material_ui.dart";
import "package:tailtag_mobile/features/fursuits/suit_form.dart";

import "../../core/ui/support/ui_test_app.dart";

void main() {
  for (final (setting, disableAnimations, reduceMotion, jumps) in [
    ("no reduced motion setting", false, false, false),
    ("the setting of Android", true, false, true),
    ("the setting of the iPhone", false, true, true),
  ]) {
    testWidgets("with $setting, the form ${jumps ? "jumps" : "scrolls"} to the "
        "part with a new message (#577)", (tester) async {
      final part = GlobalKey();
      await tester.pumpWidget(
        themed(
          Builder(
            builder: (context) => MediaQuery(
              data: MediaQuery.of(context).copyWith(
                disableAnimations: disableAnimations,
                reduceMotion: reduceMotion,
              ),
              child: SingleChildScrollView(
                child: Column(
                  children: [
                    const SizedBox(height: 3000),
                    SizedBox(key: part, height: 50),
                    const SizedBox(height: 3000),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      double top() => tester.getTopLeft(find.byKey(part)).dy;

      showSuitFormPart(part);
      await tester.pump();
      await tester.pump();

      expect(top(), jumps ? 0 : greaterThan(0));
      await tester.pumpAndSettle();
      expect(top(), 0);
    });
  }
}
