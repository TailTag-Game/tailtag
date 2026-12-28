import "dart:io";

import "package:flutter/services.dart";
import "package:flutter_test/flutter_test.dart";
import "package:material_ui/material_ui.dart";
import "package:tailtag_mobile/core/ui/widgets/focus_ring.dart";

import "support/ui_test_app.dart";

/// Whether the ring around the control shows.
bool _ringShows(WidgetTester tester) {
  final box = tester.widget<DecoratedBox>(
    find
        .descendant(
          of: find.byType(FocusRing),
          matching: find.byType(DecoratedBox),
        )
        .first,
  );
  return box.decoration is ShapeDecoration;
}

/// The end of the call whose arguments start at [start] in [source].
int _closing(String source, int start) {
  var depth = 1;
  var end = start;
  while (depth > 0) {
    final character = source[end++];
    depth += character == "(" ? 1 : (character == ")" ? -1 : 0);
  }
  return end;
}

void main() {
  testWidgets("a control nested in a focusable card does not show the ring of "
      "the card", (tester) async {
    await tester.pumpWidget(
      themed(
        FocusRing(
          placement: FocusRingPlacement.outside,
          child: Card(
            child: InkWell(
              onTap: () {},
              child: IconButton(
                tooltip: "Report",
                icon: const Icon(Icons.more_vert),
                onPressed: () {},
              ),
            ),
          ),
        ),
      ),
    );

    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    expect(_ringShows(tester), isTrue, reason: "The card has focus.");

    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    expect(_ringShows(tester), isFalse, reason: "The button has focus.");
  });

  testWidgets("the ring goes away when the player goes back to touch", (
    tester,
  ) async {
    await tester.pumpWidget(
      themed(
        FocusRing(
          child: ListTile(title: const Text("Blaze"), onTap: () {}),
        ),
      ),
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    expect(_ringShows(tester), isTrue);

    await tester.tap(find.text("Blaze"));
    await tester.pumpAndSettle();
    expect(_ringShows(tester), isFalse);
  });

  // The theme cannot add the ring, so a new row without the wrapper has no
  // visible focus, and no other test sees it.
  test("each pressable row, card, and navigation destination in the app sits "
      "in a FocusRing", () {
    final control = RegExp(
      "(?<![A-Za-z])(ListTile|SwitchListTile|CheckboxListTile|RadioListTile|"
      r"InkWell|NavigationDestination)(\.\w+|<\w+>)?\(",
    );
    final problems = <String>[];
    var checked = 0;
    for (final file in Directory(
      "lib",
    ).listSync(recursive: true).whereType<File>()) {
      if (!file.path.endsWith(".dart")) {
        continue;
      }
      final source = file.readAsStringSync();
      final rings = [
        for (final ring in RegExp(r"FocusRing\(").allMatches(source))
          (ring.end, _closing(source, ring.end)),
      ];
      for (final match in control.allMatches(source)) {
        final lineStart = source.lastIndexOf("\n", match.start) + 1;
        if (source.substring(lineStart, match.start).contains("//")) {
          continue;
        }
        final arguments = source.substring(
          match.end,
          _closing(source, match.end),
        );
        // A radio row gets its callback from its RadioGroup.
        final pressable =
            {
              "NavigationDestination",
              "RadioListTile",
            }.contains(match.group(1)) ||
            RegExp(r"\bon(Tap|Changed)\s*:").hasMatch(arguments);
        if (!pressable) {
          continue;
        }
        checked++;
        if (!rings.any((r) => r.$1 <= match.start && match.start < r.$2)) {
          final line = "\n".allMatches(source.substring(0, match.start)).length;
          problems.add("${file.path}:${line + 1} ${match.group(1)}");
        }
      }
    }
    expect(checked, greaterThan(20), reason: "The scan finds the controls.");
    expect(problems, isEmpty);
  });
}
