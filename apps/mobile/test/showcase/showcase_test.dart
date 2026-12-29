import "dart:io";

import "package:flutter_test/flutter_test.dart";
import "package:material_ui/material_ui.dart";
import "package:tailtag_mobile/core/ui/tailtag_theme.dart";
import "package:tailtag_mobile/core/ui/widgets/tailtag_button.dart";
import "package:tailtag_mobile/showcase/showcase_app.dart";
import "package:tailtag_mobile/showcase/showcase_parts.dart";
import "package:tailtag_mobile/showcase/token_catalog.dart";
import "package:tailtag_mobile/showcase/tokens_page.dart";

import "../core/ui/support/ui_test_app.dart";
import "../support/image_cache_test_support.dart";

/// `docs/design/components.md`, read from the `apps/mobile` package root.
final File _componentsFile = File(
  ["..", "..", "docs", "design", "components.md"].join(Platform.pathSeparator),
);

/// The component names in the Inventory table of `components.md`.
List<String> _inventory() {
  final lines = _componentsFile.readAsLinesSync();
  final start = lines.indexOf("## Inventory");
  expect(start, isNonNegative, reason: "components.md has an Inventory.");
  final names = <String>[];
  for (final line in lines.skip(start + 1)) {
    if (line.startsWith("#")) {
      break;
    }
    final name = RegExp(r"^\| \[([^\]]+)\]\(#").firstMatch(line)?.group(1);
    if (name != null) {
      names.add(name);
    }
  }
  return names;
}

/// Every request that the showcase makes through `dart:io`, by URL.
final List<Uri> _ioRequests = [];

/// Every request that the showcase makes, by URL: image downloads through
/// the test image cache, and any other `dart:io` request.
List<Uri> get _requests => [...testImageCache.files.requests, ..._ioRequests];

/// Pumps the showcase on [size] while every HTTP request is recorded and
/// fails, so no test reaches a network.
///
/// The showcase gets loopback image URLs, as `lib/showcase/main.dart` gives
/// it. Images load through the test image cache, which fails each download.
Future<void> _pumpShowcase(
  WidgetTester tester,
  Future<void> Function() body, {
  Size size = smallPhone,
}) async {
  useScreen(tester, size);
  _ioRequests.clear();
  await HttpOverrides.runZoned(() async {
    await tester.pumpWidget(
      const ShowcaseApp(
        sampleImage: "http://127.0.0.1:9/sample.bmp",
        missingImage: "http://127.0.0.1:9/missing.bmp",
      ),
    );
    await tester.pump();
    await body();
    // Let the 500 ms loading delays and the spinners run out.
    await tester.pump(const Duration(seconds: 1));
  }, createHttpClient: (_) => _RecordingHttpClient());
}

Future<void> _setShowcaseBrightness(
  WidgetTester tester,
  Brightness target,
) async {
  final current = Theme.of(tester.element(find.byType(Scaffold).first))
      .brightness;
  if (current == target) {
    return;
  }
  await tester.tap(
    find.byTooltip(target == Brightness.dark ? "Dark theme" : "Light theme"),
  );
  // MaterialApp animates theme switches with AnimatedTheme (200 ms), and child
  // widgets such as ButtonStyleButton start their own AnimatedDefaultTextStyle
  // transition when AnimatedTheme finishes. Pump twice without pumpAndSettle
  // because showcase spinners never stop.
  await tester.pump();
  await tester.pump(const Duration(seconds: 1));
  await tester.pump(const Duration(seconds: 1));
  expect(
    Theme.of(tester.element(find.byType(Scaffold).first)).brightness,
    target,
  );
}

Future<void> _openTab(WidgetTester tester, String label) async {
  await tester.tap(
    find.descendant(of: find.byType(NavigationBar), matching: find.text(label)),
  );
  await tester.pump();
}

/// The scrolling page of the open tab.
Finder _openPage() {
  // Finders skip offstage widgets, so this finds only the open tab.
  return find.byWidgetPredicate((widget) => widget is SingleChildScrollView);
}

/// The scroll position of the open tab page, not of a list inside it.
ScrollPosition _pagePosition(WidgetTester tester) {
  return tester
      .state<ScrollableState>(
        find
            .descendant(
              of: _openPage().first,
              matching: find.byType(Scrollable),
            )
            .first,
      )
      .position;
}

void main() {
  for (final brightness in Brightness.values) {
    for (final textScale in const [1, 2]) {
      for (final tab in showcaseTabs) {
        testWidgets("the ${tab.label} tab builds in ${brightness.name} mode at "
            "${textScale * 100}% text with no app setup and no network", (
          tester,
        ) async {
          await _pumpShowcase(tester, () async {
            await _setShowcaseBrightness(tester, brightness);
            if (textScale == 2) {
              await tester.tap(find.byTooltip("200% text size"));
              await tester.pump();
            }
            await _openTab(tester, tab.label);
            await tester.drag(_openPage().first, const Offset(0, -2000));
            await tester.pump();
          });

          expect(tester.takeException(), isNull);
          expect(
            _requests.where((url) => url.host != "127.0.0.1"),
            isEmpty,
            reason: "The showcase must not reach a network host.",
          );
          expect(_requests, isNotEmpty, reason: "The image guard is live.");
        });
      }
    }
  }

  testWidgets("the fixed focused example of each button variant shows the "
      "focus ring", (tester) async {
    await _pumpShowcase(tester, () async {
      final buttons = find.descendant(
        of: find.byWidgetPredicate(
          (widget) =>
              widget is ForcedStates &&
              widget.states.contains(WidgetState.focused),
        ),
        matching: find.byType(TailTagButton),
      );
      final variants = <TailTagButtonVariant>{};
      for (final element in buttons.evaluate()) {
        final button = element.widget as TailTagButton;
        final shape =
            materialOf(tester, find.byWidget(button)).shape! as OutlinedBorder;
        expect(
          shape.side,
          focusRingSide(Theme.of(element).colorScheme.primary),
          reason: "${button.variant}",
        );
        variants.add(button.variant);
      }
      expect(variants, TailTagButtonVariant.values.toSet());
    });
  });

  testWidgets("the showcase has one section for each inventory component", (
    tester,
  ) async {
    await _pumpShowcase(tester, () async {});

    final sections = tester
        .widgetList<ShowcaseSection>(
          find.byType(ShowcaseSection, skipOffstage: false),
        )
        .map((section) => section.title)
        .toList();
    final inventory = _inventory();
    expect(inventory, hasLength(24));
    expect(sections..sort(), inventory..sort());
  });

  testWidgets("the Tokens tab shows light tokens and switches to dark tokens "
      "when toggled", (tester) async {
    await _pumpShowcase(tester, () async {
      await _openTab(tester, "Tokens");
      for (final name in tokenCatalog.keys) {
        expect(find.text(name, skipOffstage: false), findsOneWidget);
      }
      final lightPrimaryHex = hexOf(
        tokenCatalog["color.scheme.primary"]! as Color,
      );
      expect(find.text(lightPrimaryHex, skipOffstage: false), findsWidgets);

      await _setShowcaseBrightness(tester, Brightness.dark);
      final darkSurfaceHex = hexOf(
        darkColorTokenCatalog["color.scheme.surface"]!,
      );
      expect(find.text(darkSurfaceHex, skipOffstage: false), findsWidgets);

      await _setShowcaseBrightness(tester, Brightness.light);
    });
  });

  final guidelines = <AccessibilityGuideline>[
    androidTapTargetGuideline,
    iOSTapTargetGuideline,
    textContrastGuideline,
    labeledTapTargetGuideline,
  ];
  for (final brightness in Brightness.values) {
    for (final tab in showcaseTabs) {
      testWidgets(
        "the ${tab.label} tab meets the four accessibility guidelines in "
        "${brightness.name} mode",
        (tester) async {
          final semantics = tester.ensureSemantics();
          await _pumpShowcase(tester, () async {
            await _setShowcaseBrightness(tester, brightness);
            await _openTab(tester, tab.label);
            // Make the screen tall enough to show every section of the tab, so
            // the guidelines see all of it.
            final extent = _pagePosition(tester).maxScrollExtent;
            useScreen(
              tester,
              Size(smallPhone.width, smallPhone.height + extent),
            );
            await tester.pump();
            expect(_pagePosition(tester).maxScrollExtent, 0);
            for (final guideline in guidelines) {
              await expectLater(tester, meetsGuideline(guideline));
            }
          });
          semantics.dispose();
        },
      );
    }
  }
}

/// An HTTP client that records each URL and fails the request.
final class _RecordingHttpClient extends Fake implements HttpClient {
  @override
  bool autoUncompress = true;

  @override
  Future<HttpClientRequest> getUrl(Uri url) async {
    _ioRequests.add(url);
    throw const SocketException("The showcase test blocks the network.");
  }
}
