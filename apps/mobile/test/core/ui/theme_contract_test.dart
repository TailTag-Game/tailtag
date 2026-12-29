import "package:flutter_test/flutter_test.dart";
import "package:material_ui/material_ui.dart";
import "package:tailtag_mobile/core/ui/tailtag_theme.dart";
import "package:tailtag_mobile/core/ui/tokens.dart";

/// Resolves [property] for [states].
T? _at<T>(
  WidgetStateProperty<T>? property, [
  Set<WidgetState> states = const {},
]) => property?.resolve(states);

void main() {
  for (final brightness in Brightness.values) {
    final isDark = brightness == Brightness.dark;
    final scheme = isDark ? tailTagDarkColorScheme : tailTagColorScheme;
    final theme = buildTailTagTheme(brightness: brightness);
    final focusRing = focusRingSide(scheme.primary);
    final fieldSurface = scheme.surfaceContainer;
    final raisedSurface = isDark
        ? scheme.surfaceContainerHigh
        : scheme.surfaceContainerLowest;

    group("${brightness.name} theme contract", () {
      // Each TailTag choice in components.md that differs from the Material 3
      // default. The token values themselves are in token_parity_test.dart.
      final cases = <String, (Object? Function(), Matcher)>{
        "filled buttons are stadium pills at least size.minTarget high": (
          () => (
            _at(theme.filledButtonTheme.style?.shape),
            _at(theme.filledButtonTheme.style?.minimumSize),
          ),
          equals((
            const StadiumBorder(),
            const Size(TokenSize.minTarget, TokenSize.minTarget),
          )),
        ),
        "every button label is labelLarge": (
          () => [
            _at(theme.filledButtonTheme.style?.textStyle),
            _at(theme.textButtonTheme.style?.textStyle),
            _at(theme.outlinedButtonTheme.style?.textStyle),
          ],
          everyElement(TokenTypography.labelLarge),
        ),
        "text buttons are pills with spacing.lg side padding": (
          () => (
            _at(theme.textButtonTheme.style?.shape),
            _at(theme.textButtonTheme.style?.padding),
          ),
          equals((
            const StadiumBorder(),
            const EdgeInsets.symmetric(horizontal: TokenSpacing.lg),
          )),
        ),
        "focused buttons and icon buttons draw the offset primary ring": (
          () => [
            _at(theme.filledButtonTheme.style?.side, {WidgetState.focused}),
            _at(theme.textButtonTheme.style?.side, {WidgetState.focused}),
            _at(theme.iconButtonTheme.style?.side, {WidgetState.focused}),
            _at(theme.outlinedButtonTheme.style?.side, {WidgetState.focused}),
          ],
          everyElement(focusRing),
        ),
        "focused filter chips draw the offset primary ring": (
          () => WidgetStateProperty.resolveAs<BorderSide?>(
            theme.chipTheme.side,
            {WidgetState.focused},
          ),
          equals(focusRing),
        ),
        "selected chips are gray pills that keep their edge": (
          () => (
            _at(theme.chipTheme.color, {WidgetState.selected}),
            _at(theme.chipTheme.color),
            WidgetStateProperty.resolveAs<BorderSide?>(theme.chipTheme.side, {
              WidgetState.selected,
            }),
            theme.chipTheme.shape,
          ),
          equals((
            scheme.primaryContainer,
            fieldSurface,
            BorderSide(color: scheme.outline),
            const StadiumBorder(),
          )),
        ),
        "a selected chip has a primary label and check mark": (
          () => (
            WidgetStateProperty.resolveAs<Color?>(
              theme.chipTheme.labelStyle?.color,
              {WidgetState.selected},
            ),
            theme.chipTheme.checkmarkColor,
          ),
          equals((scheme.primary, scheme.primary)),
        ),
        "list row titles are regular body text": (
          () => theme.listTileTheme.titleTextStyle,
          equals(TokenTypography.bodyLarge.copyWith(color: scheme.onSurface)),
        ),
        "dialog titles have the regular weight": (
          () => theme.dialogTheme.titleTextStyle,
          equals(
            TokenTypography.headlineSmall.copyWith(
              color: scheme.onSurface,
              fontWeight: FontWeight.w400,
            ),
          ),
        ),
        "text fields are filled boxes with a thicker primary focused border": (
          () => (
            theme.inputDecorationTheme.filled,
            theme.inputDecorationTheme.fillColor,
            theme.inputDecorationTheme.focusedBorder,
          ),
          equals((
            true,
            fieldSurface,
            OutlineInputBorder(
              borderRadius: BorderRadius.circular(TokenRadius.medium),
              borderSide: BorderSide(
                color: scheme.primary,
                width: TokenSize.focusRingWidth,
              ),
            ),
          )),
        ),
        "cards use the expected surface fill and shadow": (
          () => (
            theme.cardTheme.color,
            theme.cardTheme.shadowColor,
            theme.cardTheme.elevation,
            theme.cardTheme.shape,
          ),
          equals((
            raisedSurface,
            scheme.shadow,
            TokenElevation.level1,
            RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(TokenRadius.large),
            ),
          )),
        ),
        "a selected choice row is primaryContainer with a rounded shape": (
          () => (
            theme.listTileTheme.selectedTileColor,
            theme.listTileTheme.selectedColor,
            theme.listTileTheme.shape,
          ),
          equals((
            scheme.primaryContainer,
            scheme.onPrimaryContainer,
            RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(TokenRadius.large),
            ),
          )),
        ),
        "the switch thumb shows a check when on and a cross when off": (
          () => (
            _at(theme.switchTheme.thumbIcon, {WidgetState.selected})?.icon,
            _at(theme.switchTheme.thumbIcon)?.icon,
          ),
          equals((Icons.check, Icons.close)),
        ),
        "the app bar title starts at the leading edge on every platform": (
          () => theme.appBarTheme.centerTitle,
          isFalse,
        ),
        "the app bar title is titleLarge in the regular weight": (
          () => (
            theme.appBarTheme.titleTextStyle,
            theme.textTheme.titleLarge?.fontWeight,
          ),
          equals((
            TokenTypography.titleLarge.copyWith(
              color: scheme.onSurface,
              fontWeight: FontWeight.w400,
            ),
            FontWeight.w700,
          )),
        ),
        "the app bar is surface, and surfaceContainer when scrolled under": (
          () => (
            _at(theme.appBarTheme.backgroundColor as WidgetStateColor?),
            _at(theme.appBarTheme.backgroundColor as WidgetStateColor?, {
              WidgetState.scrolledUnder,
            }),
            theme.appBarTheme.scrolledUnderElevation,
          ),
          equals((
            scheme.surface,
            scheme.surfaceContainer,
            TokenElevation.level2,
          )),
        ),
        "the navigation bar selects with a gray pill and a bold label": (
          () => (
            theme.navigationBarTheme.indicatorColor,
            theme.navigationBarTheme.indicatorShape,
            theme.navigationBarTheme.labelBehavior,
            _at(theme.navigationBarTheme.iconTheme, {
              WidgetState.selected,
            })?.color,
            _at(theme.navigationBarTheme.labelTextStyle, {
              WidgetState.selected,
            }),
            _at(theme.navigationBarTheme.labelTextStyle),
          ),
          equals((
            scheme.primaryContainer,
            const StadiumBorder(),
            NavigationDestinationLabelBehavior.alwaysShow,
            scheme.primary,
            TokenTypography.labelMedium.copyWith(
              color: scheme.primary,
              fontWeight: FontWeight.w700,
            ),
            TokenTypography.labelMedium.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          )),
        ),
        "dialogs and sheets use the expected overlay surface": (
          () => (
            theme.dialogTheme.backgroundColor,
            theme.bottomSheetTheme.backgroundColor,
            theme.bottomSheetTheme.showDragHandle,
          ),
          equals((raisedSurface, raisedSurface, true)),
        ),
        "snackbars float in inverseSurface": (
          () => (
            theme.snackBarTheme.behavior,
            theme.snackBarTheme.backgroundColor,
          ),
          equals((SnackBarBehavior.floating, scheme.inverseSurface)),
        ),
        "spinners are primary with round ends": (
          () => (
            theme.progressIndicatorTheme.color,
            theme.progressIndicatorTheme.strokeCap,
          ),
          equals((scheme.primary, StrokeCap.round)),
        ),
        "segmented buttons are stadium pills with solid primary selection": (
          () => (
            _at(theme.segmentedButtonTheme.style?.shape),
            _at(theme.segmentedButtonTheme.style?.padding),
            _at(theme.segmentedButtonTheme.style?.backgroundColor),
            _at(theme.segmentedButtonTheme.style?.backgroundColor, {
              WidgetState.selected,
            }),
            _at(theme.segmentedButtonTheme.style?.foregroundColor, {
              WidgetState.selected,
            }),
            _at(theme.segmentedButtonTheme.style?.side, {WidgetState.focused}),
          ),
          equals((
            const StadiumBorder(),
            const EdgeInsets.symmetric(
              horizontal: TokenSpacing.lg,
              vertical: TokenSpacing.lg,
            ),
            fieldSurface,
            scheme.primary,
            scheme.onPrimary,
            focusRing,
          )),
        ),
        "tabs have bold labels and a primary line under the selected one": (
          () => (
            theme.tabBarTheme.labelStyle,
            theme.tabBarTheme.unselectedLabelStyle,
            theme.tabBarTheme.labelColor,
            theme.tabBarTheme.unselectedLabelColor,
            theme.tabBarTheme.indicatorSize,
            (theme.tabBarTheme.indicator! as UnderlineTabIndicator)
                .borderSide
                .color,
          ),
          equals((
            TokenTypography.titleSmall.copyWith(fontWeight: FontWeight.w700),
            TokenTypography.titleSmall.copyWith(fontWeight: FontWeight.w700),
            scheme.primary,
            scheme.onSurfaceVariant,
            TabBarIndicatorSize.label,
            scheme.primary,
          )),
        ),
        "count badges use high-contrast error colors": (
          () => (theme.badgeTheme.backgroundColor, theme.badgeTheme.textColor),
          equals((scheme.error, scheme.onError)),
        ),
      };

      for (final MapEntry(key: name, value: (actual, matcher))
          in cases.entries) {
        test(name, () => expect(actual(), matcher));
      }
    });
  }

  for (final brightness in Brightness.values) {
    testWidgets("context.tailTag falls back to ${brightness.name} status "
        "colors when the extension is absent", (tester) async {
      late TailTagColors resolved;
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(brightness: brightness),
          home: Builder(
            builder: (context) {
              resolved = context.tailTag;
              return const SizedBox.shrink();
            },
          ),
        ),
      );

      expect(
        resolved,
        same(
          brightness == Brightness.dark
              ? TailTagColors.dark
              : TailTagColors.light,
        ),
      );
    });
  }

  testWidgets(
    "the back button uses the adaptive back icon on iOS",
    variant: TargetPlatformVariant.only(TargetPlatform.iOS),
    (tester) async {
      final navigator = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: navigator,
          theme: buildTailTagTheme(),
          home: const Scaffold(body: Text("Home")),
        ),
      );
      navigator.currentState!.push(
        MaterialPageRoute<void>(
          builder: (_) => Scaffold(appBar: AppBar(title: const Text("Detail"))),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.arrow_back_ios), findsOneWidget);
    },
  );

  testWidgets("segmented button segments paint at least size.minTarget tall "
      "and grow with text scale", (tester) async {
    Future<double> measure(double scale) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTailTagTheme(),
          home: MediaQuery(
            data: MediaQueryData(textScaler: TextScaler.linear(scale)),
            child: Scaffold(
              body: Center(
                child: SegmentedButton<String>(
                  showSelectedIcon: false,
                  segments: const [
                    ButtonSegment(value: "received", label: Text("Received")),
                    ButtonSegment(value: "sent", label: Text("Sent")),
                  ],
                  selected: const {"received"},
                  onSelectionChanged: (_) {},
                ),
              ),
            ),
          ),
        ),
      );
      return tester.getSize(find.byType(TextButton).first).height;
    }

    final normalHeight = await measure(1);
    final largeHeight = await measure(2);
    expect(normalHeight, greaterThanOrEqualTo(TokenSize.minTarget));
    expect(largeHeight, greaterThan(normalHeight));
  });
}
