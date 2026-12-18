import "dart:typed_data";

import "package:flutter/semantics.dart";
import "package:flutter_test/flutter_test.dart";
import "package:image/image.dart" as img;
import "package:material_ui/material_ui.dart";
import "package:tailtag_mobile/core/fursuits/fursuit.dart";
import "package:tailtag_mobile/core/fursuits/photo_crop_math.dart";
import "package:tailtag_mobile/core/fursuits/photo_crop_screen.dart";
import "package:tailtag_mobile/core/fursuits/photo_cropper.dart";
import "package:tailtag_mobile/core/fursuits/photo_picker.dart";
import "package:tailtag_mobile/core/fursuits/photo_strings.dart";
import "package:tailtag_mobile/core/ui/tailtag_theme.dart";

import "../../support/app_test_support.dart";

/// Builds a valid PNG with distinct colored regions so tests can prove which
/// region was cropped:
/// - left third: red
/// - middle third: green
/// - right third: blue
Uint8List _threeStripePng({int width = 600, int height = 200}) {
  final image = img.Image(width: width, height: height);
  final third = width ~/ 3;
  for (var y = 0; y < height; y++) {
    for (var x = 0; x < width; x++) {
      if (x < third) {
        image.setPixelRgba(x, y, 220, 20, 20, 255);
      } else if (x < third * 2) {
        image.setPixelRgba(x, y, 20, 200, 20, 255);
      } else {
        image.setPixelRgba(x, y, 20, 20, 220, 255);
      }
    }
  }
  return Uint8List.fromList(img.encodePng(image));
}

/// Builds a solid square PNG of [side] by [side] pixels.
Uint8List _squarePng(int side) {
  final image = img.Image(width: side, height: side);
  img.fill(image, color: img.ColorRgba8(90, 60, 180, 255));
  return Uint8List.fromList(img.encodePng(image));
}

Future<void> _pumpDecoded(WidgetTester tester) async {
  // Let route transitions advance without waiting for the loading spinner's
  // infinite animation, then poll briefly until ui.instantiateImageCodec
  // completes (or closes on corrupt input) and settle the button transition.
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
  final deadline = DateTime.now().add(const Duration(seconds: 5));
  while (find.byKey(const Key("crop-loading")).evaluate().isNotEmpty &&
      DateTime.now().isBefore(deadline)) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump();
  }
  await tester.pumpAndSettle();
}

Future<void> _tapAndAwaitAsync(WidgetTester tester, Finder target) async {
  await tester.tap(target);
  await tester.pump();
  final deadline = DateTime.now().add(const Duration(seconds: 5));
  while (find.byType(PhotoCropScreen).evaluate().isNotEmpty &&
      DateTime.now().isBefore(deadline)) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump(const Duration(milliseconds: 100));
  }
  await tester.pumpAndSettle();
}

void main() {
  group("PhotoCropScreen and InAppPhotoCropper", () {
    testWidgets("confirms a centered crop, encodes JPEG, and preserves native "
        "small-photo dimensions", (tester) async {
      final png = _threeStripePng();
      final source = FakePhotoSource()
        ..results.add(PickedPhoto(bytes: png, name: "suit.png"));
      PhotoPickOutcome? outcome;

      await tester.pumpWidget(
        MaterialApp(
          theme: buildTailTagTheme(),
          home: Builder(
            builder: (context) => Scaffold(
              body: ElevatedButton(
                onPressed: () async {
                  outcome = await pickPhoto(
                    context,
                    source,
                    cropper: const InAppPhotoCropper(),
                    shape: PhotoCropShape.roundedSquare,
                  );
                },
                child: const Text("Open"),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text("Open"));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key("photo-choose")));
      await _pumpDecoded(tester);

      expect(find.byType(PhotoCropScreen), findsOneWidget);
      expect(find.byKey(const Key("crop-confirm")), findsOneWidget);

      await _tapAndAwaitAsync(tester, find.byKey(const Key("crop-confirm")));

      expect(outcome, isA<PhotoPicked>());
      final cropped = (outcome! as PhotoPicked).photo;
      expect(cropped.name, "suit.jpg");
      // JPEG SOI marker (0xFF 0xD8 0xFF).
      expect(cropped.bytes.take(3), [0xFF, 0xD8, 0xFF]);

      final decoded = img.decodeJpg(Uint8List.fromList(cropped.bytes))!;
      // 600x200 cover-fit center crop is 200x200 (never upscaled).
      expect(decoded.width, 200);
      expect(decoded.height, 200);
      expect(decoded.exif.isEmpty, isTrue);

      // Center of the cropped square comes from the green middle stripe.
      final center = decoded.getPixel(100, 100);
      expect(center.g, greaterThan(150));
      expect(center.r, lessThan(80));
      expect(center.b, lessThan(80));
    });

    testWidgets("zoom controls, reset, and accessible pan actions change the "
        "cropped JPEG region", (tester) async {
      final semantics = tester.ensureSemantics();
      try {
        final png = _threeStripePng();
        PhotoCropOutcome? outcome;

        await tester.pumpWidget(
          MaterialApp(
            theme: buildTailTagTheme(),
            home: Builder(
              builder: (context) => Scaffold(
                body: ElevatedButton(
                  onPressed: () async {
                    outcome = await const InAppPhotoCropper().crop(
                      context,
                      PickedPhoto(bytes: png, name: "avatar.heic"),
                      shape: PhotoCropShape.circle,
                    );
                  },
                  child: const Text("Crop"),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text("Crop"));
        await _pumpDecoded(tester);

        // Initially at 100% centered cover fit: zoom out and reset are off.
        expect(
          tester
              .widget<IconButton>(find.byKey(const Key("crop-zoom-out")))
              .onPressed,
          isNull,
        );
        expect(
          tester
              .widget<IconButton>(find.byKey(const Key("crop-reset")))
              .onPressed,
          isNull,
        );
        expect(
          tester
              .widget<IconButton>(find.byKey(const Key("crop-zoom-in")))
              .onPressed,
          isNotNull,
        );

        // Zoom in, verify Zoom out and Reset enable, then tap Reset to verify
        // it restores centered 100% cover fit.
        await tester.tap(find.byKey(const Key("crop-zoom-in")));
        await tester.pump();
        expect(
          tester
              .widget<IconButton>(find.byKey(const Key("crop-zoom-out")))
              .onPressed,
          isNotNull,
        );
        expect(
          tester
              .widget<IconButton>(find.byKey(const Key("crop-reset")))
              .onPressed,
          isNotNull,
        );

        await tester.tap(find.byKey(const Key("crop-reset")));
        await tester.pump();
        expect(
          tester
              .widget<IconButton>(find.byKey(const Key("crop-zoom-out")))
              .onPressed,
          isNull,
        );
        expect(
          tester
              .widget<IconButton>(find.byKey(const Key("crop-reset")))
              .onPressed,
          isNull,
        );

        // Zoom in to 1.25x (the 160 px floor on a 600x200 source) and pan
        // right using the Semantics custom action so the red left stripe moves
        // into the crop frame, then confirm.
        await tester.tap(find.byKey(const Key("crop-zoom-in")));
        await tester.pump();
        expect(
          tester
              .widget<IconButton>(find.byKey(const Key("crop-zoom-in")))
              .onPressed,
          isNull,
        );
        expect(
          tester
              .widget<IconButton>(find.byKey(const Key("crop-zoom-out")))
              .onPressed,
          isNotNull,
        );

        final frameNode = tester.getSemantics(
          find.byKey(const Key("crop-frame")),
        );
        final customActions = frameNode
            .getSemanticsData()
            .customSemanticsActionIds;
        expect(customActions, isNotNull);
        final moveRightId = customActions!.firstWhere(
          (id) =>
              CustomSemanticsAction.getAction(id)?.label ==
              PhotoStrings.moveRight,
        );
        for (var i = 0; i < 12; i++) {
          frameNode.owner!.performAction(
            frameNode.id,
            SemanticsAction.customAction,
            moveRightId,
          );
          await tester.pump();
        }

        expect(
          tester
              .widget<IconButton>(find.byKey(const Key("crop-reset")))
              .onPressed,
          isNotNull,
        );

        await _tapAndAwaitAsync(tester, find.byKey(const Key("crop-confirm")));

        expect(outcome, isA<PhotoCropped>());
        final cropped = (outcome! as PhotoCropped).photo;
        expect(cropped.name, "avatar.jpg");
        final decoded = img.decodeJpg(Uint8List.fromList(cropped.bytes))!;
        // Zoomed to 1.25x on a 200 px tall photo crops a 160x160 square.
        expect(decoded.width, 160);
        expect(decoded.height, 160);
        final center = decoded.getPixel(
          decoded.width ~/ 2,
          decoded.height ~/ 2,
        );
        expect(center.r, greaterThan(150));
        expect(center.g, lessThan(80));
        expect(center.b, lessThan(80));
      } finally {
        semantics.dispose();
      }
    });

    testWidgets("downscales cropped images larger than 2048 px to 2048 px", (
      tester,
    ) async {
      final largePng = _squarePng(2200);
      PhotoCropOutcome? outcome;

      await tester.pumpWidget(
        MaterialApp(
          theme: buildTailTagTheme(),
          home: Builder(
            builder: (context) => Scaffold(
              body: ElevatedButton(
                onPressed: () async {
                  outcome = await const InAppPhotoCropper().crop(
                    context,
                    PickedPhoto(bytes: largePng, name: "big.png"),
                    shape: PhotoCropShape.circle,
                  );
                },
                child: const Text("Crop"),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text("Crop"));
      await _pumpDecoded(tester);

      await _tapAndAwaitAsync(tester, find.byKey(const Key("crop-confirm")));

      expect(outcome, isA<PhotoCropped>());
      final cropped = (outcome! as PhotoCropped).photo;
      final decoded = img.decodeJpg(Uint8List.fromList(cropped.bytes))!;
      expect(decoded.width, 2048);
      expect(decoded.height, 2048);
    });

    testWidgets(
      "cancel closes the crop screen and returns PhotoPickCancelled",
      (tester) async {
        final source = FakePhotoSource()
          ..results.add(PickedPhoto(bytes: _squarePng(200), name: "me.png"));
        PhotoPickOutcome? outcome;

        await tester.pumpWidget(
          MaterialApp(
            theme: buildTailTagTheme(),
            home: Builder(
              builder: (context) => Scaffold(
                body: ElevatedButton(
                  onPressed: () async {
                    outcome = await pickPhoto(
                      context,
                      source,
                      cropper: const InAppPhotoCropper(),
                      shape: PhotoCropShape.circle,
                    );
                  },
                  child: const Text("Open"),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text("Open"));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key("photo-choose")));
        await _pumpDecoded(tester);

        await tester.tap(find.byKey(const Key("crop-cancel")));
        await tester.pumpAndSettle();

        expect(outcome, isA<PhotoPickCancelled>());
        expect(find.byType(PhotoCropScreen), findsNothing);
      },
    );

    for (final badCase in [
      (label: "corrupt", bytes: const [1, 2, 3, 4]),
      (label: "empty", bytes: const <int>[]),
    ]) {
      testWidgets("${badCase.label} image bytes close the crop screen and "
          "return PhotoPickProblem", (tester) async {
        final source = FakePhotoSource()
          ..results.add(PickedPhoto(bytes: badCase.bytes, name: "bad.jpg"));
        PhotoPickOutcome? outcome;

        await tester.pumpWidget(
          MaterialApp(
            theme: buildTailTagTheme(),
            home: Builder(
              builder: (context) => Scaffold(
                body: ElevatedButton(
                  onPressed: () async {
                    outcome = await pickPhoto(
                      context,
                      source,
                      cropper: const InAppPhotoCropper(),
                      shape: PhotoCropShape.roundedSquare,
                    );
                  },
                  child: const Text("Open"),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text("Open"));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key("photo-choose")));
        await _pumpDecoded(tester);
        await tester.pumpAndSettle();

        expect(outcome, isA<PhotoPickProblem>());
        expect((outcome! as PhotoPickProblem).message, PhotoStrings.pickFailed);
        expect(find.byType(PhotoCropScreen), findsNothing);
      });
    }

    testWidgets("system back during decode records closed so late completion "
        "does not pop the underlying route", (tester) async {
      PhotoCropOutcome? outcome;
      final validPng = _threeStripePng();

      await tester.pumpWidget(
        MaterialApp(
          theme: buildTailTagTheme(),
          home: Builder(
            builder: (rootContext) => Scaffold(
              body: ElevatedButton(
                onPressed: () {
                  Navigator.of(rootContext).push<void>(
                    MaterialPageRoute<void>(
                      builder: (innerContext) => Scaffold(
                        body: Column(
                          children: [
                            const Text("Inner screen"),
                            ElevatedButton(
                              onPressed: () async {
                                outcome = await const InAppPhotoCropper().crop(
                                  innerContext,
                                  PickedPhoto(bytes: validPng, name: "a.png"),
                                  shape: PhotoCropShape.circle,
                                );
                              },
                              child: const Text("Open crop"),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
                child: const Text("Push inner"),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text("Push inner"));
      await tester.pumpAndSettle();
      await tester.tap(find.text("Open crop"));
      // Pump one frame so PhotoCropScreen mounts and starts decoding, then
      // trigger system Back while decode is still in flight.
      await tester.pump();
      await tester.binding.handlePopRoute();
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 80)),
      );
      await tester.pumpAndSettle();

      expect(outcome, isA<PhotoCropCancelled>());
      expect(find.byType(PhotoCropScreen), findsNothing);
      expect(find.text("Inner screen"), findsOneWidget);
    });

    testWidgets("tapping Reset mid-fling stops inertia and keeps the photo "
        "centered", (tester) async {
      PhotoCropOutcome? outcome;

      await tester.pumpWidget(
        MaterialApp(
          theme: buildTailTagTheme(),
          home: Builder(
            builder: (context) => Scaffold(
              body: ElevatedButton(
                onPressed: () async {
                  outcome = await const InAppPhotoCropper().crop(
                    context,
                    PickedPhoto(bytes: _threeStripePng(), name: "suit.png"),
                    shape: PhotoCropShape.roundedSquare,
                  );
                },
                child: const Text("Crop"),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text("Crop"));
      await _pumpDecoded(tester);

      // Fling the photo hard to start InteractiveViewer inertia, then tap Reset
      // while the fling animation is still running.
      await tester.fling(
        find.byType(InteractiveViewer),
        const Offset(180, 0),
        1200,
      );
      await tester.pump(const Duration(milliseconds: 30));
      expect(
        tester
            .widget<IconButton>(find.byKey(const Key("crop-reset")))
            .onPressed,
        isNotNull,
      );

      await tester.tap(find.byKey(const Key("crop-reset")));
      await tester.pumpAndSettle();

      expect(
        tester
            .widget<IconButton>(find.byKey(const Key("crop-reset")))
            .onPressed,
        isNull,
      );

      await _tapAndAwaitAsync(tester, find.byKey(const Key("crop-confirm")));

      expect(outcome, isA<PhotoCropped>());
      final decoded = img.decodeJpg(
        Uint8List.fromList((outcome! as PhotoCropped).photo.bytes),
      )!;
      // Still centered on the green middle stripe, not dragged into red.
      final center = decoded.getPixel(decoded.width ~/ 2, decoded.height ~/ 2);
      expect(center.g, greaterThan(150));
      expect(center.r, lessThan(80));
      expect(center.b, lessThan(80));
    });

    for (final themeCase in [
      (
        name: "light",
        theme: buildTailTagTheme(),
        shape: PhotoCropShape.circle,
        frameLabel: PhotoStrings.cropFrameProfileLabel,
      ),
      (
        name: "dark",
        theme: buildTailTagDarkTheme(),
        shape: PhotoCropShape.roundedSquare,
        frameLabel: PhotoStrings.cropFrameSuitLabel,
      ),
    ]) {
      testWidgets("meets accessibility guidelines and 200% text scale in "
          "${themeCase.name} theme", (tester) async {
        final semantics = tester.ensureSemantics();
        tester.view
          ..devicePixelRatio = 1
          ..physicalSize = const Size(390, 844);
        addTearDown(tester.view.reset);
        tester.platformDispatcher.textScaleFactorTestValue = 2;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        try {
          await tester.pumpWidget(
            MaterialApp(
              theme: themeCase.theme,
              home: PhotoCropScreen(
                photo: PickedPhoto(
                  bytes: _threeStripePng(width: 900, height: 300),
                  name: "suit.png",
                ),
                shape: themeCase.shape,
              ),
            ),
          );
          await _pumpDecoded(tester);

          // Zoom in once so Zoom out, Reset, and Zoom in are all enabled when
          // the accessibility guidelines run.
          await tester.tap(find.byKey(const Key("crop-zoom-in")));
          await tester.pumpAndSettle();

          expect(tester.takeException(), isNull);
          expect(find.byTooltip(PhotoStrings.cropCancel), findsOneWidget);
          expect(find.byTooltip(PhotoStrings.zoomOut), findsOneWidget);
          expect(find.byTooltip(PhotoStrings.resetCrop), findsOneWidget);
          expect(find.byTooltip(PhotoStrings.zoomIn), findsOneWidget);
          expect(find.text(PhotoStrings.usePhoto), findsOneWidget);

          final frameNode = tester.getSemantics(
            find.byKey(const Key("crop-frame")),
          );
          final frameData = frameNode.getSemanticsData();
          expect(frameData.label, themeCase.frameLabel);
          final actionLabels = frameData.customSemanticsActionIds!
              .map((id) => CustomSemanticsAction.getAction(id)?.label)
              .toSet();
          expect(
            actionLabels,
            containsAll([
              PhotoStrings.moveUp,
              PhotoStrings.moveDown,
              PhotoStrings.moveLeft,
              PhotoStrings.moveRight,
            ]),
          );

          for (final guideline in [
            androidTapTargetGuideline,
            iOSTapTargetGuideline,
            textContrastGuideline,
            labeledTapTargetGuideline,
          ]) {
            await expectLater(tester, meetsGuideline(guideline));
          }
        } finally {
          semantics.dispose();
        }
      });
    }
  });
}
