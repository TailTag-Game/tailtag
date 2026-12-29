import "package:flutter/rendering.dart";
import "package:flutter/services.dart";
import "package:flutter_test/flutter_test.dart";
import "package:material_ui/material_ui.dart";
import "package:tailtag_mobile/core/ui/tokens.dart";
import "package:tailtag_mobile/core/ui/widgets/focus_ring.dart";
import "package:tailtag_mobile/core/ui/widgets/grouped_list_card.dart";
import "package:tailtag_mobile/core/ui/widgets/photo_tile.dart";
import "package:tailtag_mobile/core/ui/widgets/section_header.dart";

import "../../support/image_cache_test_support.dart";
import "support/ui_test_app.dart";

Widget _narrow(Widget child, {double width = 160, double textScale = 1}) =>
    themed(
      SingleChildScrollView(
        child: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(width: width, child: child),
        ),
      ),
      textScale: textScale,
    );

void main() {
  group("SectionHeader", () {
    testWidgets("the title is a header with its count, and the action names "
        "its section", (tester) async {
      final semantics = tester.ensureSemantics();
      var opened = 0;
      await tester.pumpWidget(
        themed(
          SectionHeader(
            title: "Recent catches",
            count: 2,
            actionLabel: "See all",
            actionSemanticsLabel: "See all catches",
            onAction: () => opened++,
          ),
        ),
      );

      expect(
        tester.getSemantics(find.text("Recent catches \u00b7 2")),
        isSemantics(label: "Recent catches, 2", isHeader: true),
      );
      expect(find.bySemanticsLabel("See all catches"), findsOneWidget);
      await tester.tap(find.text("See all"));
      expect(opened, 1);
      semantics.dispose();
    });

    testWidgets("at 200% text scale on a small phone, nothing overflows", (
      tester,
    ) async {
      useScreen(tester, smallPhone);
      await tester.pumpWidget(
        themed(
          SectionHeader(
            title: "Recent catches",
            actionLabel: "See all",
            actionSemanticsLabel: "See all catches",
            onAction: () {},
          ),
          textScale: 2,
        ),
      );
      expect(tester.takeException(), isNull);
    });
  });

  testWidgets("a grouped list card has a divider only between two rows", (
    tester,
  ) async {
    await tester.pumpWidget(
      themed(
        const GroupedListCard(
          title: "Catch approval",
          children: [
            ListTile(title: Text("One")),
            ListTile(title: Text("Two")),
            ListTile(title: Text("Three")),
          ],
        ),
      ),
    );

    final dividers = tester.widgetList<Divider>(find.byType(Divider)).toList();
    expect(dividers, hasLength(2));
    expect(dividers.first.color, TokenColors.outlineVariant);
    expect(dividers.first.indent, TokenSpacing.lg);
    expect(
      tester.getRect(find.byType(Divider).first).top,
      greaterThanOrEqualTo(tester.getRect(find.text("One")).bottom),
    );
  });

  group("PhotoTile", () {
    testWidgets("the photo area is a square to the edges of the tile, and the "
        "initials show with no photo", (tester) async {
      await tester.pumpWidget(
        _narrow(PhotoTile(name: "Midnight Velvet", onTap: () {})),
      );
      final photo = find.byType(AspectRatio);
      expect(tester.getSize(photo), const Size.square(160));
      expect(tester.getTopLeft(photo), tester.getTopLeft(find.byType(Card)));
      expect(find.text("MV"), findsOneWidget);
    });

    testWidgets("the initials show while the photo loads, then the photo", (
      tester,
    ) async {
      testImageCache.files.statusFor = (_) => 200;
      await tester.pumpWidget(
        _narrow(
          PhotoTile(
            name: "Midnight Velvet",
            imageUrl: "https://media.example/velvet.png",
            onTap: () {},
          ),
        ),
      );
      expect(find.text("MV"), findsOneWidget);

      for (var i = 0; i < 50 && find.text("MV").evaluate().isNotEmpty; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump();
      }
      expect(find.byType(RawImage), findsOneWidget);
      expect(find.text("MV"), findsNothing);
    });

    testWidgets("a tile that its parent stretches takes a press on its whole "
        "area", (tester) async {
      var presses = 0;
      await tester.pumpWidget(
        _narrow(
          SizedBox(
            height: 400,
            child: PhotoTile(name: "Blaze", onTap: () => presses++),
          ),
        ),
      );
      final rect = tester.getRect(find.byType(PhotoTile));
      expect(rect.height, 400);
      await tester.tapAt(rect.bottomCenter - const Offset(0, 8));
      expect(presses, 1);
    });

    testWidgets("a suit that is not available shows the paw and takes no "
        "press", (tester) async {
      final semantics = tester.ensureSemantics();
      await tester.pumpWidget(
        _narrow(const PhotoTile.unavailable(name: "Unavailable suit")),
      );
      expect(find.byIcon(Icons.pets_outlined), findsOneWidget);
      expect(find.text("US"), findsNothing);
      expect(find.byType(InkWell), findsNothing);
      expect(
        tester.getSemantics(find.text("Unavailable suit")),
        isSemantics(isButton: false, hasTapAction: false),
      );
      semantics.dispose();
    });

    testWidgets("the tile and its menu are two controls, each with its own "
        "ring", (tester) async {
      final semantics = tester.ensureSemantics();
      final presses = <String>[];
      await tester.pumpWidget(
        _narrow(
          PhotoTile(
            name: "Blaze",
            detail: "Sat, 9:07 AM",
            onTap: () => presses.add("tile"),
            menu: IconButton(
              tooltip: "More actions for Blaze",
              icon: const Icon(Icons.more_vert),
              onPressed: () => presses.add("menu"),
            ),
          ),
        ),
      );
      expect(
        tester.getSemantics(find.text("Blaze")),
        isSemantics(
          label: "Blaze\nSat, 9:07 AM",
          isButton: true,
          hasTapAction: true,
        ),
      );
      await tester.tap(find.byIcon(Icons.more_vert));
      await tester.tap(find.text("Blaze"));
      expect(presses, ["menu", "tile"]);

      bool ring() =>
          tester
                  .widget<DecoratedBox>(
                    find
                        .descendant(
                          of: find.byType(FocusRing),
                          matching: find.byType(DecoratedBox),
                        )
                        .first,
                  )
                  .decoration
              is ShapeDecoration;
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      expect(ring(), isTrue, reason: "The tile has focus.");
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      expect(ring(), isFalse, reason: "The menu has focus.");
      semantics.dispose();
    });

    testWidgets("at 200% text scale the tile grows and cuts off only a long "
        "name", (tester) async {
      const detail = "Mon, Dec 28, 9:56 AM";
      Widget tile(double scale) => _narrow(
        PhotoTile(
          name: "Midnight Velvet Thunderpaw the Third of the Woods",
          detail: detail,
          onTap: () {},
        ),
        textScale: scale,
      );
      await tester.pumpWidget(tile(1));
      final height = tester.getSize(find.byType(PhotoTile)).height;
      await tester.pumpWidget(tile(2));

      expect(tester.takeException(), isNull);
      expect(
        tester.getSize(find.byType(PhotoTile)).height,
        greaterThan(height),
      );
      final paragraph = tester.renderObject<RenderParagraph>(find.text(detail));
      expect(paragraph.didExceedMaxLines, isFalse);
      expect(paragraph.maxLines, isNull);
    });
  });
}
