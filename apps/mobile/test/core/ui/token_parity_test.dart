import "dart:convert";
import "dart:io";
import "dart:math" as math;

import "package:flutter/foundation.dart";
import "package:flutter_test/flutter_test.dart";
import "package:material_ui/material_ui.dart";
import "package:tailtag_mobile/core/ui/tailtag_theme.dart";
import "package:tailtag_mobile/showcase/token_catalog.dart";

/// `docs/design/tokens.json`, read from the `apps/mobile` package root.
final File _tokensFile = File(
  ["..", "..", "docs", "design", "tokens.json"].join(Platform.pathSeparator),
);

/// `docs/design/tokens.dark.json`, read from the `apps/mobile` package root.
final File _darkTokensFile = File(
  [
    "..",
    "..",
    "docs",
    "design",
    "tokens.dark.json",
  ].join(Platform.pathSeparator),
);

/// `lib/core/ui/tokens.dart`, whose doc comments name each token.
final File _dartTokensFile = File(
  ["lib", "core", "ui", "tokens.dart"].join(Platform.pathSeparator),
);

/// Every token in [file] by its dotted name.
Map<String, Map<String, Object?>> _jsonTokens(File file) {
  final tokens = <String, Map<String, Object?>>{};
  void walk(Object? node, List<String> path) {
    if (node is! Map<String, Object?>) {
      return;
    }
    if (node.containsKey(r"$value")) {
      tokens[path.join(".")] = node;
      return;
    }
    for (final MapEntry(:key, :value) in node.entries) {
      if (!key.startsWith(r"$")) {
        walk(value, [...path, key]);
      }
    }
  }

  walk(jsonDecode(file.readAsStringSync()), []);
  return tokens;
}

/// Each font family name by the reference that a text style uses, for example
/// `{font.family.body}`.
final Map<String, Object?> _fontFamilies = {
  for (final MapEntry(:key, :value) in _jsonTokens(_tokensFile).entries)
    if (value[r"$type"] == "fontFamily") "{$key}": value[r"$value"],
};

/// WCAG 2.2 relative luminance of [color].
double _luminance(Color color) {
  double linear(double channel) => channel <= 0.03928
      ? channel / 12.92
      : math.pow((channel + 0.055) / 1.055, 2.4).toDouble();
  return 0.2126 * linear(color.r) +
      0.7152 * linear(color.g) +
      0.0722 * linear(color.b);
}

/// WCAG 2.2 contrast ratio between [foreground] and [background].
double _contrastRatio(Color foreground, Color background) {
  final a = _luminance(foreground);
  final b = _luminance(background);
  final lighter = math.max(a, b);
  final darker = math.min(a, b);
  return (lighter + 0.05) / (darker + 0.05);
}

/// The value of a `{"value": n, "unit": "px"}` dimension.
double _px(Object? dimension) {
  final map = dimension! as Map<String, Object?>;
  expect(map["unit"], "px");
  return (map["value"]! as num).toDouble();
}

/// Each mismatch between [dart] and the JSON [token] named [name].
List<String> _mismatches(String name, Map<String, Object?> token, Object dart) {
  final value = token[r"$value"];
  final problems = <String>[];
  void check(String what, Object? actual, Object? expected) {
    if (actual != expected) {
      problems.add("$name $what: Dart $actual, tokens.json $expected");
    }
  }

  switch (token[r"$type"]) {
    case "color":
      final color = dart as Color;
      final json = value! as Map<String, Object?>;
      final hex = (json["hex"]! as String).substring(1).toUpperCase();
      check(
        "hex",
        color.toARGB32().toRadixString(16).padLeft(8, "0").toUpperCase(),
        "FF$hex",
      );
      final components = (json["components"]! as List<Object?>)
          .map((c) => (c! as num).toDouble())
          .toList();
      final channels = [color.r, color.g, color.b];
      for (var i = 0; i < 3; i++) {
        if ((channels[i] - components[i]).abs() > 0.0005) {
          problems.add(
            "$name component $i: hex gives ${channels[i]}, "
            "components give ${components[i]}",
          );
        }
      }
    case "dimension":
      check("value", dart, _px(value));
    case "number":
      check("value", dart, (value! as num).toDouble());
    case "fontFamily":
      check("value", dart, value);
    case "typography":
      final style = dart as TextStyle;
      final json = value! as Map<String, Object?>;
      final family = _fontFamilies[json["fontFamily"]];
      if (family == null) {
        problems.add("$name names no font family token");
      }
      check("fontFamily", style.fontFamily, family);
      check("fontSize", style.fontSize, _px(json["fontSize"]));
      check("fontWeight", style.fontWeight?.value, json["fontWeight"]);
      check("letterSpacing", style.letterSpacing, _px(json["letterSpacing"]));
      check(
        "lineHeight",
        style.height,
        (json["lineHeight"]! as num).toDouble(),
      );
    default:
      problems.add("$name has the unhandled type ${token[r"$type"]}");
  }
  return problems;
}

/// The named diagnostics properties of [object], for example each
/// `ColorScheme` role.
Map<String, Object?> _properties(Diagnosticable object) {
  return {
    for (final property in object.toDiagnosticsNode().getProperties())
      property.name!: property.value,
  };
}

void main() {
  final json = _jsonTokens(_tokensFile);
  final darkJson = _jsonTokens(_darkTokensFile);

  test("every tokens.json token has a Dart value, and the reverse", () {
    final dartNames = RegExp("/// Token `([^`]+)`")
        .allMatches(_dartTokensFile.readAsStringSync())
        .map((match) => match.group(1)!)
        .toSet();
    final expected = json.keys.toSet();

    expect(
      dartNames,
      expected,
      reason: "tokens.dart doc comments must name each token exactly once.",
    );
    expect(tokenCatalog.keys.toSet(), expected);
  });

  test("every tokens.dark.json token matches the color roles and Dart "
      "constants", () {
    final dartDarkNames = RegExp("/// Dark token `([^`]+)`")
        .allMatches(_dartTokensFile.readAsStringSync())
        .map((match) => match.group(1)!)
        .toSet();
    final lightColorKeys = json.keys
        .where((key) => key.startsWith("color."))
        .toSet();

    expect(
      darkJson.keys.toSet(),
      lightColorKeys,
      reason: "tokens.dark.json must override the exact color token set.",
    );
    expect(
      dartDarkNames,
      darkJson.keys.toSet(),
      reason:
          "tokens.dart dark doc comments must name each dark token exactly "
          "once.",
    );
    expect(darkColorTokenCatalog.keys.toSet(), darkJson.keys.toSet());
  });

  test("every Dart token value matches tokens.json and tokens.dark.json", () {
    final problems = [
      for (final MapEntry(:key, :value) in tokenCatalog.entries)
        ..._mismatches(key, json[key]!, value),
      for (final MapEntry(:key, :value) in darkColorTokenCatalog.entries)
        ..._mismatches("dark:$key", darkJson[key]!, value),
    ];
    expect(problems, isEmpty);
  });

  test("the native splash and window colors match their tokens", () {
    String path(List<String> parts) => parts.join(Platform.pathSeparator);
    String androidColor(String folder, String name) =>
        RegExp('<color name="$name">#([0-9A-Fa-f]{6})</color>')
            .firstMatch(
              File(
                path([
                  "android",
                  "app",
                  "src",
                  "main",
                  "res",
                  folder,
                  "colors.xml",
                ]),
              ).readAsStringSync(),
            )!
            .group(1)!
            .toUpperCase();

    final catalog = jsonDecode(
      File(
        path([
          "ios",
          "Runner",
          "Assets.xcassets",
          "SplashBackground.colorset",
          "Contents.json",
        ]),
      ).readAsStringSync(),
    ) as Map<String, Object?>;
    final iosColors = {
      for (final entry
          in (catalog["colors"]! as List<Object?>).cast<Map<String, Object?>>())
        if (entry["color"] case {
          "components": {
            "red": final String red,
            "green": final String green,
            "blue": final String blue,
          },
        })
          switch (entry["appearances"]) {
            null => "light",
            [{"appearance": "luminosity", "value": "dark"}] => "dark",
            final other => "unexpected $other",
          }: [
            red,
            green,
            blue,
          ].map((part) => part.replaceFirst("0x", "")).join().toUpperCase(),
    };

    String token(Map<String, Map<String, Object?>> tokens, String role) =>
        ((tokens["color.scheme.$role"]![r"$value"]!
                    as Map<String, Object?>)["hex"]!
                as String)
            .substring(1)
            .toUpperCase();

    // The light splash screen is deeper than the app, because the pale arm of
    // the logo has no visible edge on the surface color (#674).
    final splash = {
      "light": token(json, "primaryFixedDim"),
      "dark": token(darkJson, "surface"),
    };
    expect({
      "light": androidColor("values", "splash_background"),
      "dark": androidColor("values-night", "splash_background"),
    }, splash);
    expect(iosColors, splash);
    expect(androidColor("values", "app_background"), token(json, "surface"));
    expect(
      androidColor("values-night", "app_background"),
      token(darkJson, "surface"),
    );
  });

  for (final brightness in Brightness.values) {
    final isDark = brightness == Brightness.dark;
    final source = isDark ? darkJson : json;
    final theme = buildTailTagTheme(brightness: brightness);

    test("the ${brightness.name} theme takes each color role from its token "
        "file by name", () {
      final scheme = _properties(theme.colorScheme);
      final problems = [
        for (final MapEntry(:key, :value) in source.entries)
          if (key.startsWith("color.scheme."))
            ..._mismatches(key, value, scheme[key.substring(13)]! as Color),
      ];
      expect(problems, isEmpty);
      expect(theme.colorScheme.brightness, brightness);
    });

    test("the ${brightness.name} status colors come from its token file by "
        "name", () {
      final colors = theme.extension<TailTagColors>()!;
      expect(colors, same(isDark ? TailTagColors.dark : TailTagColors.light));
      final status = {
        "success": colors.success,
        "onSuccess": colors.onSuccess,
        "successContainer": colors.successContainer,
        "onSuccessContainer": colors.onSuccessContainer,
        "warning": colors.warning,
        "onWarning": colors.onWarning,
        "warningContainer": colors.warningContainer,
        "onWarningContainer": colors.onWarningContainer,
        "errorContainer": colors.errorContainer,
        "onErrorContainer": colors.onErrorContainer,
      };
      final problems = [
        for (final MapEntry(:key, :value) in source.entries)
          if (key.startsWith("color.status."))
            ..._mismatches(key, value, status[key.substring(13)]!),
      ];
      expect(problems, isEmpty);
    });

    test("every non-decorative ${brightness.name} token and component pair "
        "meets WCAG 2.2 AA contrast", () {
      final scheme = theme.colorScheme;
      final status = theme.extension<TailTagColors>()!;
      final cardSurface = theme.cardTheme.color!;
      final fieldSurface = theme.inputDecorationTheme.fillColor!;
      final overlaySurface = theme.dialogTheme.backgroundColor!;
      final pairs = <(String, Color, Color, double)>[
        ("onPrimary on primary", scheme.onPrimary, scheme.primary, 4.5),
        (
          "onPrimaryContainer on primaryContainer",
          scheme.onPrimaryContainer,
          scheme.primaryContainer,
          4.5,
        ),
        ("onSecondary on secondary", scheme.onSecondary, scheme.secondary, 4.5),
        (
          "onSecondaryContainer on secondaryContainer",
          scheme.onSecondaryContainer,
          scheme.secondaryContainer,
          4.5,
        ),
        ("onTertiary on tertiary", scheme.onTertiary, scheme.tertiary, 4.5),
        (
          "onTertiaryContainer on tertiaryContainer",
          scheme.onTertiaryContainer,
          scheme.tertiaryContainer,
          4.5,
        ),
        ("onError on error", scheme.onError, scheme.error, 4.5),
        (
          "onErrorContainer on errorContainer",
          scheme.onErrorContainer,
          scheme.errorContainer,
          4.5,
        ),
        ("onSuccess on success", status.onSuccess, status.success, 4.5),
        (
          "onSuccessContainer on successContainer",
          status.onSuccessContainer,
          status.successContainer,
          4.5,
        ),
        ("onWarning on warning", status.onWarning, status.warning, 4.5),
        (
          "onWarningContainer on warningContainer",
          status.onWarningContainer,
          status.warningContainer,
          4.5,
        ),
        (
          "status onErrorContainer on errorContainer",
          status.onErrorContainer,
          status.errorContainer,
          4.5,
        ),
        (
          "onPrimaryFixed on primaryFixed",
          scheme.onPrimaryFixed,
          scheme.primaryFixed,
          4.5,
        ),
        (
          "onPrimaryFixed on primaryFixedDim",
          scheme.onPrimaryFixed,
          scheme.primaryFixedDim,
          4.5,
        ),
        (
          "onPrimaryFixedVariant on primaryFixed",
          scheme.onPrimaryFixedVariant,
          scheme.primaryFixed,
          4.5,
        ),
        (
          "onPrimaryFixedVariant on primaryFixedDim",
          scheme.onPrimaryFixedVariant,
          scheme.primaryFixedDim,
          4.5,
        ),
        (
          "onSecondaryFixed on secondaryFixed",
          scheme.onSecondaryFixed,
          scheme.secondaryFixed,
          4.5,
        ),
        (
          "onSecondaryFixed on secondaryFixedDim",
          scheme.onSecondaryFixed,
          scheme.secondaryFixedDim,
          4.5,
        ),
        (
          "onSecondaryFixedVariant on secondaryFixed",
          scheme.onSecondaryFixedVariant,
          scheme.secondaryFixed,
          4.5,
        ),
        (
          "onSecondaryFixedVariant on secondaryFixedDim",
          scheme.onSecondaryFixedVariant,
          scheme.secondaryFixedDim,
          4.5,
        ),
        (
          "onTertiaryFixed on tertiaryFixed",
          scheme.onTertiaryFixed,
          scheme.tertiaryFixed,
          4.5,
        ),
        (
          "onTertiaryFixed on tertiaryFixedDim",
          scheme.onTertiaryFixed,
          scheme.tertiaryFixedDim,
          4.5,
        ),
        (
          "onTertiaryFixedVariant on tertiaryFixed",
          scheme.onTertiaryFixedVariant,
          scheme.tertiaryFixed,
          4.5,
        ),
        (
          "onTertiaryFixedVariant on tertiaryFixedDim",
          scheme.onTertiaryFixedVariant,
          scheme.tertiaryFixedDim,
          4.5,
        ),
        for (final (name, bg) in [
          ("surface", scheme.surface),
          ("surfaceDim", scheme.surfaceDim),
          ("surfaceBright", scheme.surfaceBright),
          ("surfaceContainerLowest", scheme.surfaceContainerLowest),
          ("surfaceContainerLow", scheme.surfaceContainerLow),
          ("surfaceContainer", scheme.surfaceContainer),
          ("surfaceContainerHigh", scheme.surfaceContainerHigh),
          ("surfaceContainerHighest", scheme.surfaceContainerHighest),
        ]) ...[
          ("onSurface on $name", scheme.onSurface, bg, 4.5),
          ("onSurfaceVariant on $name", scheme.onSurfaceVariant, bg, 4.5),
        ],
        ("primary on surface", scheme.primary, scheme.surface, 4.5),
        ("error on surface", scheme.error, scheme.surface, 4.5),
        ("success on surface", status.success, scheme.surface, 4.5),
        ("warning on surface", status.warning, scheme.surface, 4.5),
        (
          "onInverseSurface on inverseSurface",
          scheme.onInverseSurface,
          scheme.inverseSurface,
          4.5,
        ),
        (
          "inversePrimary on inverseSurface",
          scheme.inversePrimary,
          scheme.inverseSurface,
          4.5,
        ),
        ("outline on surface", scheme.outline, scheme.surface, 3.0),
        (
          "outline on surfaceContainerHighest",
          scheme.outline,
          scheme.surfaceContainerHighest,
          3.0,
        ),
        (
          "primary focus on worst surface",
          scheme.primary,
          isDark ? scheme.surfaceBright : scheme.surfaceDim,
          3.0,
        ),
        // Component pairs from docs/design/components.md.
        ("primary on card surface", scheme.primary, cardSurface, 4.5),
        ("primary on overlay surface", scheme.primary, overlaySurface, 4.5),
        ("error on card surface", scheme.error, cardSurface, 4.5),
        ("error on overlay surface", scheme.error, overlaySurface, 4.5),
        (
          "primary on surfaceContainer (nav bar)",
          scheme.primary,
          scheme.surfaceContainer,
          4.5,
        ),
        (
          "primary on primaryContainer (selected chip and nav item)",
          scheme.primary,
          scheme.primaryContainer,
          4.5,
        ),
        (
          "onSurfaceVariant on primaryContainer (row and empty state icon)",
          scheme.onSurfaceVariant,
          scheme.primaryContainer,
          3.0,
        ),
        ("outline on card surface", scheme.outline, cardSurface, 3.0),
        ("onSurface on field surface", scheme.onSurface, fieldSurface, 4.5),
        ("error on field surface", scheme.error, fieldSurface, 4.5),
        ("outline on field surface", scheme.outline, fieldSurface, 3.0),
        ("outline on overlay surface", scheme.outline, overlaySurface, 3.0),
      ];

      final failures = <String>[];
      for (final (label, fg, bg, minimum) in pairs) {
        final ratio = _contrastRatio(fg, bg);
        if (ratio < minimum) {
          failures.add("$label: ${ratio.toStringAsFixed(2)}:1 < $minimum:1");
        }
      }
      expect(failures, isEmpty);
    });
  }

  test("each status container is a 16% tint of its color on a raised "
      "surface", () {
    for (final brightness in Brightness.values) {
      final theme = buildTailTagTheme(brightness: brightness);
      final status = theme.extension<TailTagColors>()!;
      final tints = {
        "success": (status.success, status.successContainer),
        "warning": (status.warning, status.warningContainer),
        "error": (theme.colorScheme.error, status.errorContainer),
      };
      for (final MapEntry(:key, value: (color, container)) in tints.entries) {
        final tint = Color.alphaBlend(
          color.withValues(alpha: 0.16),
          theme.cardTheme.color!,
        );
        for (final (actual, expected) in [
          (container.r, tint.r),
          (container.g, tint.g),
          (container.b, tint.b),
        ]) {
          expect(
            actual,
            closeTo(expected, 1.01 / 255),
            reason: "${brightness.name} $key",
          );
        }
      }
    }
  });

  test("the theme takes each text style from tokens.json by name", () {
    final styles = _properties(buildTailTagTheme().textTheme);
    final problems = <String>[];
    for (final MapEntry(:key, :value) in json.entries) {
      if (!key.startsWith("typography.")) {
        continue;
      }
      problems.addAll(_mismatches(key, value, styles[key.substring(11)]!));
    }
    expect(problems, isEmpty);
  });
}
