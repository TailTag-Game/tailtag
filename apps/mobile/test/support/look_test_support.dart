import "package:flutter/rendering.dart";
import "package:flutter/services.dart";
import "package:flutter_test/flutter_test.dart";
import "package:material_ui/material_ui.dart";
import "package:tailtag_mobile/core/ui/tokens.dart";
import "package:tailtag_mobile/core/ui/widgets/focus_ring.dart";

/// The bundled font files of each family. The real fonts show where a word
/// breaks on a small phone. The test font is about twice as wide.
const Map<String, List<String>> _fonts = {
  TokenFontFamily.heading: [
    "assets/fonts/figtree/Figtree-VariableFont_wght.ttf",
  ],
  TokenFontFamily.body: [
    "assets/fonts/k2d/K2D-Regular.ttf",
    "assets/fonts/k2d/K2D-Medium.ttf",
    "assets/fonts/k2d/K2D-Bold.ttf",
  ],
};

/// Loads the bundled fonts, for `setUpAll`.
Future<void> loadBundledFonts() async {
  for (final MapEntry(key: family, value: assets) in _fonts.entries) {
    final loader = FontLoader(family);
    for (final asset in assets) {
      loader.addFont(rootBundle.load(asset));
    }
    await loader.load();
  }
}

/// Each word that a shown text breaks in the middle.
List<String> brokenWords(WidgetTester tester) {
  final broken = <String>[];
  for (final element in find.byType(RichText).hitTestable().evaluate()) {
    final paragraph = element.renderObject! as RenderParagraph;
    final text = paragraph.text.toPlainText();
    for (final word in RegExp(r"\S+").allMatches(text)) {
      final boxes = paragraph.getBoxesForSelection(
        TextSelection(baseOffset: word.start, extentOffset: word.end),
      );
      if (boxes.map((box) => box.top.round()).toSet().length > 1 &&
          !word.group(0)!.contains("-")) {
        broken.add("${word.group(0)} in: $text");
      }
    }
  }
  return broken;
}

/// Whether the ring around [control] shows.
bool ringShows(WidgetTester tester, Finder control) {
  final box = tester.widget<DecoratedBox>(
    find
        .descendant(
          of: find
              .ancestor(of: control, matching: find.byType(FocusRing))
              .first,
          matching: find.byWidgetPredicate(
            (widget) =>
                widget is DecoratedBox &&
                widget.position == DecorationPosition.foreground,
          ),
        )
        .first,
  );
  return box.decoration is ShapeDecoration;
}
