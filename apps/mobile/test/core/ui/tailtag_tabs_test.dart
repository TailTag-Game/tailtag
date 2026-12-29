import "package:flutter/rendering.dart";
import "package:flutter/services.dart";
import "package:flutter_test/flutter_test.dart";
import "package:material_ui/material_ui.dart";
import "package:tailtag_mobile/core/ui/tokens.dart";
import "package:tailtag_mobile/core/ui/widgets/focus_ring.dart";
import "package:tailtag_mobile/core/ui/widgets/tailtag_tabs.dart";

import "support/ui_test_app.dart";

const _received = "Received \u00b7 12";
const _sent = "Sent \u00b7 4";

Widget _tabs({double textScale = 1}) => themed(
  const Align(
    alignment: Alignment.topCenter,
    child: DefaultTabController(
      length: 2,
      child: TailTagTabs(
        tabs: [(label: "Received", count: 12), (label: "Sent", count: 4)],
      ),
    ),
  ),
  textScale: textScale,
);

Finder _tab(String text) =>
    find.ancestor(of: find.text(text), matching: find.byType(InkWell));

bool _ringShows(WidgetTester tester, String text) {
  final box = tester.widget<DecoratedBox>(
    find
        .descendant(
          of: find.ancestor(
            of: find.text(text),
            matching: find.byType(FocusRing),
          ),
          matching: find.byType(DecoratedBox),
        )
        .first,
  );
  return box.decoration is ShapeDecoration;
}

void main() {
  testWidgets("tabs have equal widths, are at least size.minTarget high, and "
      "report the selected one", (tester) async {
    final semantics = tester.ensureSemantics();
    useScreen(tester, smallPhone);
    await tester.pumpWidget(_tabs());

    final sizes = [
      tester.getSize(_tab(_received)),
      tester.getSize(_tab(_sent)),
    ];
    expect(sizes.first.width, smallPhone.width / 2);
    expect(sizes.last.width, sizes.first.width);
    expect(sizes.first.height, greaterThanOrEqualTo(TokenSize.minTarget));

    expect(
      tester.getSemantics(find.text(_received)),
      isSemantics(isSelected: true),
    );
    await tester.tap(find.text(_sent));
    await tester.pumpAndSettle();
    expect(
      tester.getSemantics(find.text(_sent)),
      isSemantics(isSelected: true),
    );
    expect(find.bySemanticsLabel(RegExp("Sent, 4")), findsOneWidget);
    semantics.dispose();
  });

  for (final scale in const [2.0, 3.1]) {
    testWidgets("at ${scale}x text the tabs scroll and no label is cut off", (
      tester,
    ) async {
      useScreen(tester, smallPhone);
      await tester.pumpWidget(_tabs(textScale: scale));

      expect(tester.takeException(), isNull);
      for (final text in const [_received, _sent]) {
        final label = tester.renderObject<RenderParagraph>(
          find.descendant(of: find.text(text), matching: find.byType(RichText)),
        );
        expect(label.didExceedMaxLines, isFalse, reason: text);
        expect(
          label.size.width,
          greaterThanOrEqualTo(label.getMaxIntrinsicWidth(double.infinity)),
          reason: text,
        );
        expect(
          tester.getSize(_tab(text)).height,
          greaterThanOrEqualTo(label.size.height),
          reason: text,
        );
      }
      await tester.ensureVisible(find.text(_sent));
      await tester.pumpAndSettle();
      await tester.tap(find.text(_sent));
      await tester.pumpAndSettle();
      expect(
        tester.getRect(find.text(_sent)).right,
        lessThanOrEqualTo(smallPhone.width),
      );
    });
  }

  testWidgets("only the tab with keyboard focus shows a ring", (tester) async {
    await tester.pumpWidget(_tabs());
    expect(_ringShows(tester, _received), isFalse);

    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    expect(_ringShows(tester, _received), isTrue);
    expect(_ringShows(tester, _sent), isFalse);

    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    expect(_ringShows(tester, _received), isFalse);
    expect(_ringShows(tester, _sent), isTrue);
  });
}
