import "package:flutter/foundation.dart";
import "package:flutter/rendering.dart";
import "package:flutter/services.dart";
import "package:flutter_test/flutter_test.dart";
import "package:material_ui/material_ui.dart";
import "package:tailtag_mobile/core/catches/catch_models.dart";
import "package:tailtag_mobile/core/ui/font_licenses.dart";
import "package:tailtag_mobile/core/ui/tailtag_theme.dart";
import "package:tailtag_mobile/core/ui/tokens.dart";
import "package:tailtag_mobile/core/ui/widgets/status_badge.dart";
import "package:tailtag_mobile/features/catches/request_list.dart";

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
    "assets/fonts/k2d/K2D-Bold.ttf",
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
      "body 700": _width(TokenFontFamily.body, FontWeight.w700),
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

  testWidgets("a long badge wraps at 200% text scale and is not cut off", (
    tester,
  ) async {
    const label = "Waiting for review";
    Future<RenderParagraph> pump(double scale) async {
      await tester.pumpWidget(
        themed(
          const Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 200,
              child: Wrap(
                children: [StatusBadge(tone: StatusTone.neutral, label: label)],
              ),
            ),
          ),
          textScale: scale,
        ),
      );
      return tester.renderObject<RenderParagraph>(find.text(label));
    }

    final oneLine = await pump(1);
    expect(
      oneLine.size.width,
      greaterThanOrEqualTo(oneLine.getMaxIntrinsicWidth(double.infinity)),
    );
    final lineHeight = oneLine.size.height;

    final wrapped = await pump(2);
    expect(wrapped.didExceedMaxLines, isFalse);
    expect(wrapped.size.height, greaterThan(lineHeight * 3));
  });

  testWidgets("a badge with an icon shows its whole label when the label "
      "fits only without the icon (#639)", (tester) async {
    const label = "Not accepted";
    // The label needs about 160, so it fits in 176 but not beside the icon.
    await tester.pumpWidget(
      themed(
        const Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 176,
            child: Wrap(
              children: [StatusBadge(tone: StatusTone.error, label: label)],
            ),
          ),
        ),
        textScale: 2,
      ),
    );

    final text = tester.renderObject<RenderParagraph>(find.text(label));
    expect(text.didExceedMaxLines, isFalse);
    expect(
      text.size.height,
      greaterThanOrEqualTo(text.getMaxIntrinsicHeight(text.size.width)),
    );
  });

  testWidgets("a request card shows its longest badge in full on a 360 px "
      "phone at every text scale (#639)", (tester) async {
    useScreen(tester, const Size(360, 800));
    const label = "No longer available";
    for (final scale in [1.0, 1.15, 1.2, 1.3, 1.5, 2.0]) {
      await tester.pumpWidget(
        themed(
          SingleChildScrollView(
            child: RequestCard(
              suitName: "Alpha",
              photoUrl: null,
              title: "Alpha",
              details: const ["Mon, Dec 28, 10:01 AM"],
              badges: [requestBadge(CatchRequestState.unavailable, label)],
              semanticsLabel: label,
              menu: IconButton(
                icon: const Icon(Icons.more_vert),
                onPressed: () {},
              ),
            ),
          ),
          textScale: scale,
        ),
      );
      await tester.pump();

      final text = tester.renderObject<RenderParagraph>(find.text(label));
      expect(text.didExceedMaxLines, isFalse, reason: "scale $scale");
      final lines =
          text.size.height > text.getMinIntrinsicHeight(double.infinity) * 1.5
          ? 2
          : 1;
      if (lines == 1) {
        expect(
          text.size.width,
          greaterThanOrEqualTo(
            text.getMaxIntrinsicWidth(double.infinity) - 0.5,
          ),
          reason: "scale $scale cuts off the label",
        );
      }
    }
  });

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
