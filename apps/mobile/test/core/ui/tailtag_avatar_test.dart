import "dart:async";

import "package:flutter_test/flutter_test.dart";
import "package:material_ui/material_ui.dart";
import "package:tailtag_mobile/core/ui/image_cache.dart";
import "package:tailtag_mobile/core/ui/tailtag_theme.dart";
import "package:tailtag_mobile/core/ui/tokens.dart";
import "package:tailtag_mobile/core/ui/widgets/tailtag_avatar.dart";

import "../../support/image_cache_test_support.dart";
import "support/ui_test_app.dart";

/// Pumps real time until [finder] matches, because the cache files and image
/// decoding run outside the fake test clock.
Future<void> _pumpUntil(WidgetTester tester, Finder finder) async {
  await _pumpWhile(tester, () => finder.evaluate().isEmpty);
}

/// Pumps real time while [waiting] is true, for at most five seconds.
Future<void> _pumpWhile(WidgetTester tester, bool Function() waiting) async {
  for (var i = 0; i < 500 && waiting(); i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
    // The image stream shows a frame on a frame callback, so test time must
    // pass too.
    await tester.pump(const Duration(milliseconds: 10));
  }
}

/// A small fursuit avatar of [url].
Widget _avatar(String? url) => themed(
  TailTagAvatar(name: "Sable", kind: AvatarKind.fursuit, imageUrl: url),
);

void main() {
  group("initials", () {
    const cases = {
      "Finn the Panther": "FT",
      "  sable  ": "S",
      "émile zola": "ÉZ",
      "🦊 Fox": "🦊F",
      "   ": "",
    };
    for (final MapEntry(key: name, value: initials) in cases.entries) {
      test("'$name' gives '$initials'", () {
        expect(TailTagAvatar.initialsOf(name), initials);
      });
    }
  });

  group("the image cache key", () {
    const cases = {
      "https://bucket.r2.example/images/a.png?X-Amz-Expires=600&X-Amz-Signature=1":
          "https://bucket.r2.example/images/a.png",
      "https://media.example/images/a%20b.png#top":
          "https://media.example/images/a%20b.png",
      "http://127.0.0.1:9/sample.bmp?x=1": "http://127.0.0.1:9/sample.bmp",
      "not a url": "not a url",
    };
    for (final MapEntry(key: url, value: key) in cases.entries) {
      test("of '$url' is '$key'", () {
        expect(TailTagImageCache.keyFor(url), key);
      });
    }
  });

  const kinds = {
    AvatarKind.player: (
      Icons.person_outlined,
      (TokenColors.secondaryContainer, TokenColors.onSecondaryContainer),
    ),
    AvatarKind.fursuit: (
      Icons.pets_outlined,
      (TokenColors.secondaryContainer, TokenColors.onSecondaryContainer),
    ),
  };
  for (final MapEntry(key: kind, value: (icon, (background, foreground)))
      in kinds.entries) {
    testWidgets("a $kind placeholder uses its colors, and its icon when the "
        "name is empty", (tester) async {
      await tester.pumpWidget(themed(TailTagAvatar(name: "", kind: kind)));
      expect(tester.widget<Icon>(find.byIcon(icon)).color, foreground);
      expect(
        tester.widget<ColoredBox>(find.byType(ColoredBox).last).color,
        background,
      );

      await tester.pumpWidget(themed(TailTagAvatar(name: "Sable", kind: kind)));
      expect(find.byIcon(icon), findsNothing);
      expect(tester.widget<Text>(find.text("S")).style?.color, foreground);
    });
  }

  for (final brightness in Brightness.values) {
    testWidgets("a ${brightness.name} placeholder differs from each surface "
        "that it sits on", (tester) async {
      final theme = buildTailTagTheme(brightness: brightness);
      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          home: const TailTagAvatar(name: "Sable", kind: AvatarKind.player),
        ),
      );

      final fill = tester.widget<ColoredBox>(find.byType(ColoredBox).last);
      expect({
        theme.colorScheme.surface,
        theme.cardTheme.color,
        theme.bottomSheetTheme.backgroundColor,
      }, isNot(contains(fill.color)));
    });
  }

  const sizes = {AvatarSize.small: 40.0, AvatarSize.large: 80.0};
  for (final MapEntry(key: size, value: diameter) in sizes.entries) {
    testWidgets("a $size avatar is a $diameter circle at any text scale", (
      tester,
    ) async {
      for (final scale in [1.0, 2.0]) {
        await tester.pumpWidget(
          themed(
            Center(
              child: TailTagAvatar(
                name: "Finn Panther",
                kind: AvatarKind.player,
                size: size,
              ),
            ),
            textScale: scale,
          ),
        );
        expect(
          tester.getSize(find.byType(TailTagAvatar)),
          Size.square(diameter),
        );
        expect(find.byType(ClipOval), findsOneWidget);
      }
      // The initials scale with the avatar, not with the text.
      await tester.pumpWidget(
        themed(
          Center(
            child: TailTagAvatar(
              name: "Finn Panther",
              kind: AvatarKind.player,
              size: size,
            ),
          ),
        ),
      );
      final atOne = tester.getSize(find.text("FP"));
      await tester.pumpWidget(
        themed(
          Center(
            child: TailTagAvatar(
              name: "Finn Panther",
              kind: AvatarKind.player,
              size: size,
            ),
          ),
          textScale: 2,
        ),
      );
      expect(tester.getSize(find.text("FP")), atOne);
    });
  }

  for (final MapEntry(key: size, value: diameter) in sizes.entries) {
    testWidgets("a $size avatar decodes its image at twice its pixel width", (
      tester,
    ) async {
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        themed(
          TailTagAvatar(
            name: "Sable",
            kind: AvatarKind.fursuit,
            imageUrl: "https://media.example/sable.png",
            size: size,
          ),
        ),
      );
      final image = tester.widget<Image>(find.byType(Image)).image;
      expect(image, isA<ResizeImage>());
      expect((image as ResizeImage).width, (diameter * 2 * 3).ceil());
    });
  }

  testWidgets("a photo avatar is a square at the full width of its parent", (
    tester,
  ) async {
    await tester.pumpWidget(
      themed(
        const Center(
          child: SizedBox(
            width: 200,
            child: TailTagAvatar(
              name: "Sable",
              kind: AvatarKind.fursuit,
              size: AvatarSize.photo,
            ),
          ),
        ),
      ),
    );
    expect(tester.getSize(find.byType(TailTagAvatar)), const Size.square(200));
    expect(find.byType(ClipRRect), findsOneWidget);
  });

  testWidgets("a photo avatar decodes its image at twice its rendered pixel "
      "width", (tester) async {
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      themed(
        const Center(
          child: SizedBox(
            width: 160,
            child: TailTagAvatar(
              name: "Sable",
              kind: AvatarKind.fursuit,
              imageUrl: "https://media.example/sable.png",
              size: AvatarSize.photo,
            ),
          ),
        ),
      ),
    );
    final image = tester.widget<Image>(find.byType(Image)).image;
    expect(image, isA<ResizeImage>());
    expect((image as ResizeImage).width, 160 * 2 * 3);
  });

  testWidgets("the placeholder shows while the image loads, then the image", (
    tester,
  ) async {
    testImageCache.files.statusFor = (_) => 200;
    await tester.pumpWidget(_avatar("https://media.example/sable.png"));
    expect(find.text("S"), findsOneWidget);
    expect(find.byType(RawImage), findsNothing);

    await _pumpUntil(tester, find.byType(RawImage));
    expect(find.byType(RawImage), findsOneWidget);
    expect(find.text("S"), findsNothing);
  });

  // An expired presigned media URL answers 403.
  testWidgets("the placeholder stays when an image with no cached copy fails", (
    tester,
  ) async {
    testImageCache.files.statusFor = (_) => 403;
    await tester.pumpWidget(_avatar("https://media.example/expired.png"));
    // Wait until the image request has failed, so the error builder runs.
    var failed = false;
    tester
        .widget<Image>(find.byType(Image))
        .image
        .resolve(ImageConfiguration.empty)
        .addListener(
          ImageStreamListener((_, _) {}, onError: (_, _) => failed = true),
        );
    await _pumpWhile(tester, () => !failed);

    expect(failed, isTrue);
    expect(tester.takeException(), isNull);
    expect(find.text("S"), findsOneWidget);
    expect(find.byType(RawImage), findsNothing);
  });

  testWidgets("a failed image loads again when a refresh gives a new URL for "
      "the same object key", (tester) async {
    // The first URL has expired. A refresh gives a fresh one.
    testImageCache.files.statusFor = (url) =>
        url.query == "X-Amz-Signature=fresh" ? 200 : 403;
    await tester.pumpWidget(
      _avatar("https://media.example/images/a.png?X-Amz-Signature=old"),
    );
    // Let the failed request reach the error builder.
    var steps = 0;
    await _pumpWhile(tester, () => steps++ < 5);
    expect(testImageCache.files.requests, hasLength(1));
    expect(find.text("S"), findsOneWidget);

    // The same avatar element gets the new URL, as a pull to refresh does.
    await tester.pumpWidget(
      _avatar("https://media.example/images/a.png?X-Amz-Signature=fresh"),
    );
    await _pumpUntil(tester, find.byType(RawImage));
    expect(find.byType(RawImage), findsOneWidget);
  });

  for (final freshStatus in [200, 403]) {
    testWidgets("a refreshed URL that joined a failing older load for the same "
        "object key loads once more (fresh URL answers $freshStatus)", (
      tester,
    ) async {
      const old = "https://media.example/images/a.png?X-Amz-Signature=old";
      const fresh = "https://media.example/images/a.png?X-Amz-Signature=fresh";
      final files = testImageCache.files;
      final oldResponse = Completer<void>();
      files
        ..holdFor = ((url) => url == Uri.parse(old) ? oldResponse.future : null)
        ..statusFor = ((url) => url == Uri.parse(old) ? 403 : freshStatus);

      await tester.pumpWidget(_avatar(old));
      await _pumpWhile(tester, () => files.requests.isEmpty);
      // The refresh gives a new URL while the old request still runs.
      await tester.pumpWidget(_avatar(fresh));
      await tester.pump();
      oldResponse.complete();

      if (freshStatus == 200) {
        await _pumpUntil(tester, find.byType(RawImage));
        expect(find.byType(RawImage), findsOneWidget);
      } else {
        await _pumpWhile(tester, () => files.requests.length < 2);
        var steps = 0;
        await _pumpWhile(tester, () => steps++ < 5);
        expect(find.text("S"), findsOneWidget);
      }
      // One more load for the fresh URL, and no loop after its own failure.
      expect(files.requests, [Uri.parse(old), Uri.parse(fresh)]);
    });
  }

  testWidgets("a new presigned URL for a cached object key shows the cached "
      "image with no download, and a new key downloads", (tester) async {
    // Only the first URL is fresh. Any later URL has expired.
    testImageCache.files.statusFor = (url) =>
        url.query == "X-Amz-Signature=first" ? 200 : 403;
    final files = testImageCache.files;

    await tester.pumpWidget(
      _avatar("https://media.example/images/a.png?X-Amz-Signature=first"),
    );
    await _pumpUntil(tester, find.byType(RawImage));
    expect(files.requests, hasLength(1));

    // Drop the decoded image from memory, as an app restart does, so only
    // the image cache can answer the next URL.
    await tester.pumpWidget(_avatar(null));
    imageCache
      ..clear()
      ..clearLiveImages();

    await tester.pumpWidget(
      _avatar("https://media.example/images/a.png?X-Amz-Signature=second"),
    );
    await _pumpUntil(tester, find.byType(RawImage));
    expect(find.byType(RawImage), findsOneWidget);
    expect(files.requests, hasLength(1));

    // A replaced photo has a new object key, so it downloads.
    testImageCache.files.statusFor = (_) => 200;
    await tester.pumpWidget(
      _avatar("https://media.example/images/b.png?X-Amz-Signature=third"),
    );
    await _pumpWhile(tester, () => files.requests.length < 2);
    expect(files.requests.last.path, "/images/b.png");
    await _pumpUntil(tester, find.byType(RawImage));
    expect(find.byType(RawImage), findsOneWidget);
  });

  testWidgets("the avatar adds nothing to the semantics tree", (tester) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(
      themed(const TailTagAvatar(name: "Sable Fox", kind: AvatarKind.fursuit)),
    );
    expect(find.bySemanticsLabel(RegExp("SF")), findsNothing);
    semantics.dispose();
  });
}
