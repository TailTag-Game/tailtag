import "package:flutter_test/flutter_test.dart";
import "package:material_ui/material_ui.dart";
import "package:tailtag_mobile/core/ui/tailtag_theme.dart";
import "package:tailtag_mobile/core/ui/widgets/banner_scroll_top.dart";
import "package:tailtag_mobile/core/ui/widgets/status_banner.dart";

import "support/ui_test_app.dart";

StatusBanner _banner(
  String message, {
  StatusTone tone = StatusTone.warning,
  bool loading = false,
}) => StatusBanner(
  tone: tone,
  message: message,
  actionLabel: "Try again",
  onAction: () {},
  actionLoading: loading,
);

/// A long list that shows [banner] first and uses the route's primary
/// scroll controller, as the screens do.
Widget _list(
  StatusBanner? banner, {
  bool disableAnimations = false,
  bool reduceMotion = false,
}) => themed(
  Builder(
    builder: (context) => MediaQuery(
      data: MediaQuery.of(context).copyWith(
        disableAnimations: disableAnimations,
        reduceMotion: reduceMotion,
      ),
      child: BannerScrollTop(
        banner: banner,
        child: ListView(
          primary: true,
          children: [
            ?banner,
            for (var i = 0; i < 40; i++)
              SizedBox(height: 100, child: Text("Row $i")),
          ],
        ),
      ),
    ),
  ),
);

ScrollPosition _scroll(WidgetTester tester) =>
    tester.state<ScrollableState>(find.byType(Scrollable).first).position;

Future<void> _scrollDown(WidgetTester tester) async {
  _scroll(tester).jumpTo(2000);
  await tester.pump();
}

/// Lets a scroll animation start and end. A loading action never settles.
Future<void> _finish(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(seconds: 1));
}

void main() {
  testWidgets("a new tone or message scrolls the list to its top with an "
      "animation, but a clear, the same banner, or a loading action does "
      "not", (tester) async {
    await tester.pumpWidget(_list(null));
    await _scrollDown(tester);

    await tester.pumpWidget(_list(_banner("First")));
    expect(_scroll(tester).pixels, 2000);
    await _finish(tester);
    expect(_scroll(tester).pixels, 0);
    expect(find.text("First").hitTestable(), findsOneWidget);

    for (final (label, next) in [
      ("a loading action", _banner("First", loading: true)),
      ("the same banner", _banner("First")),
      ("a clear", null),
    ]) {
      await _scrollDown(tester);
      await tester.pumpWidget(_list(next));
      await _finish(tester);
      expect(_scroll(tester).pixels, 2000, reason: label);
    }

    for (final (label, next) in [
      ("a new message", _banner("Second")),
      ("a new tone", _banner("Second", tone: StatusTone.error)),
    ]) {
      await _scrollDown(tester);
      await tester.pumpWidget(_list(next));
      await _finish(tester);
      expect(_scroll(tester).pixels, 0, reason: label);
    }
  });

  for (final (system, disableAnimations) in [
    ("Android", true),
    ("the iPhone", false),
  ]) {
    testWidgets("with the reduced motion setting of $system, the list jumps to "
        "its top (#577)", (tester) async {
      Widget list(StatusBanner? banner) => _list(
        banner,
        disableAnimations: disableAnimations,
        reduceMotion: !disableAnimations,
      );
      await tester.pumpWidget(list(null));
      await _scrollDown(tester);

      await tester.pumpWidget(list(_banner("First")));

      expect(_scroll(tester).pixels, 0);
    });
  }
}
