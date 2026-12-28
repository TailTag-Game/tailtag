import "package:flutter/foundation.dart";
import "package:flutter/rendering.dart";
import "package:flutter/services.dart";
import "package:flutter_test/flutter_test.dart";
import "package:material_ui/material_ui.dart";
import "package:tailtag_mobile/core/ui/font_licenses.dart";
import "package:tailtag_mobile/core/ui/tokens.dart";

import "support/component_fixture.dart";
import "support/ui_test_app.dart";

/// The bundled font files of each family.
const Map<String, List<String>> _fontAssets = {
  TokenFontFamily.heading: [
    "assets/fonts/figtree/Figtree-VariableFont_wght.ttf",
  ],
  TokenFontFamily.body: [
    "assets/fonts/k2d/K2D-Regular.ttf",
    "assets/fonts/k2d/K2D-Medium.ttf",
  ],
};

/// The width of a sample in [family] at [weight].
double _width(String? family, FontWeight weight) {
  final painter = TextPainter(
    text: TextSpan(
      text: "Blaze the red fox",
      style: TextStyle(fontFamily: family, fontSize: 40, fontWeight: weight),
    ),
    textDirection: TextDirection.ltr,
  )..layout();
  addTearDown(painter.dispose);
  return painter.width;
}

/// Flutter tests draw text in a test font by default. These tests load the
/// real fonts, so a font that is too wide fails here (#635 G11).
void main() {
  setUpAll(() async {
    for (final MapEntry(key: family, value: assets) in _fontAssets.entries) {
      final loader = FontLoader(family);
      for (final asset in assets) {
        loader.addFont(rootBundle.load(asset));
      }
      await loader.load();
    }
  });

  test("each family draws its own glyphs at each weight that it ships", () {
    final widths = {
      "test font": _width(null, FontWeight.w400),
      "heading 400": _width(TokenFontFamily.heading, FontWeight.w400),
      // One variable file gives both weights.
      "heading 700": _width(TokenFontFamily.heading, FontWeight.w700),
      "body 400": _width(TokenFontFamily.body, FontWeight.w400),
      "body 500": _width(TokenFontFamily.body, FontWeight.w500),
    };
    expect(widths.values.toSet(), hasLength(widths.length), reason: "$widths");
  });

  for (final brightness in Brightness.values) {
    testWidgets("the ${brightness.name} components fit a small phone at 200% "
        "text scale in the real fonts", (tester) async {
      useScreen(tester, smallPhone);
      await tester.pumpWidget(
        ComponentFixture(onTap: (_) {}, textScale: 2, brightness: brightness),
      );

      expect(tester.takeException(), isNull);
      for (final label in [...fixtureControls.values, ...fixtureNavLabels]) {
        final paragraph = tester.renderObject<RenderParagraph>(
          find.text(label).first,
        );
        expect(paragraph.didExceedMaxLines, isFalse, reason: label);
        // A word that is wider than its box breaks in the middle.
        expect(
          paragraph.size.width,
          greaterThanOrEqualTo(
            paragraph.getMinIntrinsicWidth(double.infinity).floorToDouble(),
          ),
          reason: "$label breaks inside a word",
        );
      }
    });
  }

  testWidgets("the license list has the license of each bundled font", (
    tester,
  ) async {
    registerFontLicenses();

    final entries = (await tester.runAsync(LicenseRegistry.licenses.toList))!;
    for (final family in _fontAssets.keys) {
      final text = entries
          .where((entry) => entry.packages.contains(family))
          .expand((entry) => entry.paragraphs)
          .map((paragraph) => paragraph.text)
          .join("\n");
      expect(text, contains("The $family Project Authors"));
      expect(text, contains("SIL OPEN FONT LICENSE"));
    }
  });
}
