// The V0 design token values from docs/design/tokens.json (base and light)
// and docs/design/tokens.dark.json (dark colors).
//
// Each value is written by hand. Its doc comment names its token. The test
// test/core/ui/token_parity_test.dart fails when a value differs from
// tokens.json or tokens.dark.json, or when a token is missing on either side.
// Change a value in tokens.json or tokens.dark.json first, then here.

import "package:flutter/painting.dart";

/// Material 3 color roles from `color.scheme`.
abstract final class TokenColors {
  /// Token `color.scheme.primary`.
  static const primary = Color(0xFF14131A);

  /// Token `color.scheme.onPrimary`.
  static const onPrimary = Color(0xFFFFFFFF);

  /// Token `color.scheme.primaryContainer`.
  static const primaryContainer = Color(0xFFE6E4EC);

  /// Token `color.scheme.onPrimaryContainer`.
  static const onPrimaryContainer = Color(0xFF14131A);

  /// Token `color.scheme.primaryFixed`.
  static const primaryFixed = Color(0xFFE5E0F1);

  /// Token `color.scheme.primaryFixedDim`.
  static const primaryFixedDim = Color(0xFFC9C4D5);

  /// Token `color.scheme.onPrimaryFixed`.
  static const onPrimaryFixed = Color(0xFF1C1A26);

  /// Token `color.scheme.onPrimaryFixedVariant`.
  static const onPrimaryFixedVariant = Color(0xFF474552);

  /// Token `color.scheme.secondary`.
  static const secondary = Color(0xFF5C5967);

  /// Token `color.scheme.onSecondary`.
  static const onSecondary = Color(0xFFFFFFFF);

  /// Token `color.scheme.secondaryContainer`.
  static const secondaryContainer = Color(0xFFE6E4EC);

  /// Token `color.scheme.onSecondaryContainer`.
  static const onSecondaryContainer = Color(0xFF14131A);

  /// Token `color.scheme.secondaryFixed`.
  static const secondaryFixed = Color(0xFFE5E0EC);

  /// Token `color.scheme.secondaryFixedDim`.
  static const secondaryFixedDim = Color(0xFFC9C5D0);

  /// Token `color.scheme.onSecondaryFixed`.
  static const onSecondaryFixed = Color(0xFF1C1B23);

  /// Token `color.scheme.onSecondaryFixedVariant`.
  static const onSecondaryFixedVariant = Color(0xFF47454F);

  /// Token `color.scheme.tertiary`.
  static const tertiary = Color(0xFF5C5967);

  /// Token `color.scheme.onTertiary`.
  static const onTertiary = Color(0xFFFFFFFF);

  /// Token `color.scheme.tertiaryContainer`.
  static const tertiaryContainer = Color(0xFFECEAF1);

  /// Token `color.scheme.onTertiaryContainer`.
  static const onTertiaryContainer = Color(0xFF14131A);

  /// Token `color.scheme.tertiaryFixed`.
  static const tertiaryFixed = Color(0xFFE5E1E8);

  /// Token `color.scheme.tertiaryFixedDim`.
  static const tertiaryFixedDim = Color(0xFFC9C5CC);

  /// Token `color.scheme.onTertiaryFixed`.
  static const onTertiaryFixed = Color(0xFF1C1B20);

  /// Token `color.scheme.onTertiaryFixedVariant`.
  static const onTertiaryFixedVariant = Color(0xFF48464C);

  /// Token `color.scheme.error`.
  static const error = Color(0xFFC62F37);

  /// Token `color.scheme.onError`.
  static const onError = Color(0xFFFFFFFF);

  /// Token `color.scheme.errorContainer`.
  static const errorContainer = Color(0xFFFDE3E3);

  /// Token `color.scheme.onErrorContainer`.
  static const onErrorContainer = Color(0xFF5E1215);

  /// Token `color.scheme.surface`.
  static const surface = Color(0xFFF1F0F5);

  /// Token `color.scheme.onSurface`.
  static const onSurface = Color(0xFF14131A);

  /// Token `color.scheme.surfaceDim`.
  static const surfaceDim = Color(0xFFE4E2EA);

  /// Token `color.scheme.surfaceBright`.
  static const surfaceBright = Color(0xFFFFFFFF);

  /// Token `color.scheme.surfaceContainerLowest`.
  static const surfaceContainerLowest = Color(0xFFFFFFFF);

  /// Token `color.scheme.surfaceContainerLow`.
  static const surfaceContainerLow = Color(0xFFF8F7FA);

  /// Token `color.scheme.surfaceContainer`.
  static const surfaceContainer = Color(0xFFFFFFFF);

  /// Token `color.scheme.surfaceContainerHigh`.
  static const surfaceContainerHigh = Color(0xFFE6E4EB);

  /// Token `color.scheme.surfaceContainerHighest`.
  static const surfaceContainerHighest = Color(0xFFDCDAE3);

  /// Token `color.scheme.onSurfaceVariant`.
  static const onSurfaceVariant = Color(0xFF5C5967);

  /// Token `color.scheme.outline`.
  static const outline = Color(0xFF6F6C7A);

  /// Token `color.scheme.outlineVariant`.
  static const outlineVariant = Color(0xFFDDDBE3);

  /// Token `color.scheme.shadow`.
  static const shadow = Color(0xFF000000);

  /// Token `color.scheme.scrim`.
  static const scrim = Color(0xFF000000);

  /// Token `color.scheme.inverseSurface`.
  static const inverseSurface = Color(0xFF201F28);

  /// Token `color.scheme.onInverseSurface`.
  static const onInverseSurface = Color(0xFFF4F2F8);

  /// Token `color.scheme.inversePrimary`.
  static const inversePrimary = Color(0xFFB4B0C0);

  /// Token `color.scheme.surfaceTint`.
  static const surfaceTint = Color(0xFF14131A);
}

/// TailTag status colors from `color.status`.
abstract final class TokenStatusColors {
  /// Token `color.status.success`.
  static const success = Color(0xFF006C45);

  /// Token `color.status.onSuccess`.
  static const onSuccess = Color(0xFFFFFFFF);

  /// Token `color.status.successContainer`.
  static const successContainer = Color(0xFFD6E7E1);

  /// Token `color.status.onSuccessContainer`.
  static const onSuccessContainer = Color(0xFF006C45);

  /// Token `color.status.warning`.
  static const warning = Color(0xFF7A5900);

  /// Token `color.status.onWarning`.
  static const onWarning = Color(0xFFFFFFFF);

  /// Token `color.status.warningContainer`.
  static const warningContainer = Color(0xFFEAE4D6);

  /// Token `color.status.onWarningContainer`.
  static const onWarningContainer = Color(0xFF7A5900);

  /// Token `color.status.errorContainer`.
  static const errorContainer = Color(0xFFF6DEDF);

  /// Token `color.status.onErrorContainer`.
  static const onErrorContainer = Color(0xFF5E1215);
}

/// Dark Material 3 color roles from `docs/design/tokens.dark.json`.
abstract final class TokenDarkColors {
  /// Dark token `color.scheme.primary`.
  static const primary = Color(0xFFF4F2F8);

  /// Dark token `color.scheme.onPrimary`.
  static const onPrimary = Color(0xFF0F0E13);

  /// Dark token `color.scheme.primaryContainer`.
  static const primaryContainer = Color(0xFF34323F);

  /// Dark token `color.scheme.onPrimaryContainer`.
  static const onPrimaryContainer = Color(0xFFF4F2F8);

  /// Dark token `color.scheme.primaryFixed`.
  static const primaryFixed = Color(0xFFE5E0F1);

  /// Dark token `color.scheme.primaryFixedDim`.
  static const primaryFixedDim = Color(0xFFC9C4D5);

  /// Dark token `color.scheme.onPrimaryFixed`.
  static const onPrimaryFixed = Color(0xFF1C1A26);

  /// Dark token `color.scheme.onPrimaryFixedVariant`.
  static const onPrimaryFixedVariant = Color(0xFF474552);

  /// Dark token `color.scheme.secondary`.
  static const secondary = Color(0xFFB4B0C0);

  /// Dark token `color.scheme.onSecondary`.
  static const onSecondary = Color(0xFF0F0E13);

  /// Dark token `color.scheme.secondaryContainer`.
  static const secondaryContainer = Color(0xFF34323F);

  /// Dark token `color.scheme.onSecondaryContainer`.
  static const onSecondaryContainer = Color(0xFFF4F2F8);

  /// Dark token `color.scheme.secondaryFixed`.
  static const secondaryFixed = Color(0xFFE5E0EC);

  /// Dark token `color.scheme.secondaryFixedDim`.
  static const secondaryFixedDim = Color(0xFFC9C5D0);

  /// Dark token `color.scheme.onSecondaryFixed`.
  static const onSecondaryFixed = Color(0xFF1C1B23);

  /// Dark token `color.scheme.onSecondaryFixedVariant`.
  static const onSecondaryFixedVariant = Color(0xFF47454F);

  /// Dark token `color.scheme.tertiary`.
  static const tertiary = Color(0xFFB4B0C0);

  /// Dark token `color.scheme.onTertiary`.
  static const onTertiary = Color(0xFF0F0E13);

  /// Dark token `color.scheme.tertiaryContainer`.
  static const tertiaryContainer = Color(0xFF201F28);

  /// Dark token `color.scheme.onTertiaryContainer`.
  static const onTertiaryContainer = Color(0xFFF4F2F8);

  /// Dark token `color.scheme.tertiaryFixed`.
  static const tertiaryFixed = Color(0xFFE5E1E8);

  /// Dark token `color.scheme.tertiaryFixedDim`.
  static const tertiaryFixedDim = Color(0xFFC9C5CC);

  /// Dark token `color.scheme.onTertiaryFixed`.
  static const onTertiaryFixed = Color(0xFF1C1B20);

  /// Dark token `color.scheme.onTertiaryFixedVariant`.
  static const onTertiaryFixedVariant = Color(0xFF48464C);

  /// Dark token `color.scheme.error`.
  static const error = Color(0xFFFF6B6B);

  /// Dark token `color.scheme.onError`.
  static const onError = Color(0xFF0F0E13);

  /// Dark token `color.scheme.errorContainer`.
  static const errorContainer = Color(0xFF8C1520);

  /// Dark token `color.scheme.onErrorContainer`.
  static const onErrorContainer = Color(0xFFFFDAD8);

  /// Dark token `color.scheme.surface`.
  static const surface = Color(0xFF0F0E13);

  /// Dark token `color.scheme.onSurface`.
  static const onSurface = Color(0xFFF4F2F8);

  /// Dark token `color.scheme.surfaceDim`.
  static const surfaceDim = Color(0xFF0F0E13);

  /// Dark token `color.scheme.surfaceBright`.
  static const surfaceBright = Color(0xFF393842);

  /// Dark token `color.scheme.surfaceContainerLowest`.
  static const surfaceContainerLowest = Color(0xFF07070E);

  /// Dark token `color.scheme.surfaceContainerLow`.
  static const surfaceContainerLow = Color(0xFF13121B);

  /// Dark token `color.scheme.surfaceContainer`.
  static const surfaceContainer = Color(0xFF17161D);

  /// Dark token `color.scheme.surfaceContainerHigh`.
  static const surfaceContainerHigh = Color(0xFF201F28);

  /// Dark token `color.scheme.surfaceContainerHighest`.
  static const surfaceContainerHighest = Color(0xFF2A2932);

  /// Dark token `color.scheme.onSurfaceVariant`.
  static const onSurfaceVariant = Color(0xFFB4B0C0);

  /// Dark token `color.scheme.outline`.
  static const outline = Color(0xFF868394);

  /// Dark token `color.scheme.outlineVariant`.
  static const outlineVariant = Color(0xFF34323F);

  /// Dark token `color.scheme.shadow`.
  static const shadow = Color(0xFF000000);

  /// Dark token `color.scheme.scrim`.
  static const scrim = Color(0xFF000000);

  /// Dark token `color.scheme.inverseSurface`.
  static const inverseSurface = Color(0xFFF4F2F8);

  /// Dark token `color.scheme.onInverseSurface`.
  static const onInverseSurface = Color(0xFF201F28);

  /// Dark token `color.scheme.inversePrimary`.
  static const inversePrimary = Color(0xFF5F5D6B);

  /// Dark token `color.scheme.surfaceTint`.
  static const surfaceTint = Color(0xFFF4F2F8);
}

/// Dark TailTag status colors from `docs/design/tokens.dark.json`.
abstract final class TokenDarkStatusColors {
  /// Dark token `color.status.success`.
  static const success = Color(0xFF5BD69A);

  /// Dark token `color.status.onSuccess`.
  static const onSuccess = Color(0xFF003822);

  /// Dark token `color.status.successContainer`.
  static const successContainer = Color(0xFF293C3A);

  /// Dark token `color.status.onSuccessContainer`.
  static const onSuccessContainer = Color(0xFF5BD69A);

  /// Dark token `color.status.warning`.
  static const warning = Color(0xFFF5C04E);

  /// Dark token `color.status.onWarning`.
  static const onWarning = Color(0xFF402D00);

  /// Dark token `color.status.warningContainer`.
  static const warningContainer = Color(0xFF42392E);

  /// Dark token `color.status.onWarningContainer`.
  static const onWarningContainer = Color(0xFFF5C04E);

  /// Dark token `color.status.errorContainer`.
  static const errorContainer = Color(0xFF442B33);

  /// Dark token `color.status.onErrorContainer`.
  static const onErrorContainer = Color(0xFFFF6B6B);
}

/// Spacing steps from `spacing`, in logical pixels.
abstract final class TokenSpacing {
  /// Token `spacing.xs`.
  static const double xs = 4;

  /// Token `spacing.sm`.
  static const double sm = 8;

  /// Token `spacing.md`.
  static const double md = 12;

  /// Token `spacing.lg`.
  static const double lg = 16;

  /// Token `spacing.xl`.
  static const double xl = 24;

  /// Token `spacing.xxl`.
  static const double xxl = 32;

  /// Token `spacing.xxxl`.
  static const double xxxl = 48;
}

/// Corner radii from `radius`, in logical pixels.
abstract final class TokenRadius {
  /// Token `radius.none`.
  static const double none = 0;

  /// Token `radius.extraSmall`.
  static const double extraSmall = 4;

  /// Token `radius.small`.
  static const double small = 8;

  /// Token `radius.medium`.
  static const double medium = 12;

  /// Token `radius.large`.
  static const double large = 16;

  /// Token `radius.extraLarge`.
  static const double extraLarge = 28;
}

/// Elevation levels from `elevation`.
abstract final class TokenElevation {
  /// Token `elevation.level0`.
  static const double level0 = 0;

  /// Token `elevation.level1`.
  static const double level1 = 1;

  /// Token `elevation.level2`.
  static const double level2 = 3;

  /// Token `elevation.level3`.
  static const double level3 = 6;

  /// Token `elevation.level4`.
  static const double level4 = 8;

  /// Token `elevation.level5`.
  static const double level5 = 12;
}

/// Sizes from `size`, in logical pixels.
abstract final class TokenSize {
  /// Token `size.minTarget`.
  static const double minTarget = 48;

  /// Token `size.icon.small`.
  static const double iconSmall = 18;

  /// Token `size.icon.medium`.
  static const double iconMedium = 24;

  /// Token `size.icon.large`.
  static const double iconLarge = 48;

  /// Token `size.avatar.small`.
  static const double avatarSmall = 40;

  /// Token `size.avatar.large`.
  static const double avatarLarge = 80;

  /// Token `size.focusRing.width`.
  static const double focusRingWidth = 2;

  /// Token `size.focusRing.gap`.
  static const double focusRingGap = 2;
}

/// The bundled font families from `font.family`.
///
/// Each name matches a family in `pubspec.yaml`. For a character that a
/// family does not have, Flutter uses a platform font.
abstract final class TokenFontFamily {
  /// Token `font.family.heading`.
  static const heading = "Figtree";

  /// Token `font.family.body`.
  static const body = "K2D";
}

/// Text styles from `typography`.
abstract final class TokenTypography {
  /// Token `typography.displayLarge`.
  static const displayLarge = TextStyle(
    fontFamily: TokenFontFamily.heading,
    fontSize: 57,
    fontWeight: FontWeight.w400,
    letterSpacing: -0.25,
    height: 1.12,
  );

  /// Token `typography.displayMedium`.
  static const displayMedium = TextStyle(
    fontFamily: TokenFontFamily.heading,
    fontSize: 45,
    fontWeight: FontWeight.w400,
    letterSpacing: 0,
    height: 1.16,
  );

  /// Token `typography.displaySmall`.
  static const displaySmall = TextStyle(
    fontFamily: TokenFontFamily.heading,
    fontSize: 36,
    fontWeight: FontWeight.w400,
    letterSpacing: 0,
    height: 1.22,
  );

  /// Token `typography.headlineLarge`.
  static const headlineLarge = TextStyle(
    fontFamily: TokenFontFamily.heading,
    fontSize: 32,
    fontWeight: FontWeight.w400,
    letterSpacing: 0,
    height: 1.25,
  );

  /// Token `typography.headlineMedium`.
  static const headlineMedium = TextStyle(
    fontFamily: TokenFontFamily.heading,
    fontSize: 28,
    fontWeight: FontWeight.w400,
    letterSpacing: 0,
    height: 1.29,
  );

  /// Token `typography.headlineSmall`.
  static const headlineSmall = TextStyle(
    fontFamily: TokenFontFamily.heading,
    fontSize: 24,
    fontWeight: FontWeight.w700,
    letterSpacing: 0,
    height: 1.33,
  );

  /// Token `typography.titleLarge`.
  static const titleLarge = TextStyle(
    fontFamily: TokenFontFamily.heading,
    fontSize: 22,
    fontWeight: FontWeight.w700,
    letterSpacing: 0,
    height: 1.27,
  );

  /// Token `typography.titleMedium`.
  static const titleMedium = TextStyle(
    fontFamily: TokenFontFamily.heading,
    fontSize: 16,
    fontWeight: FontWeight.w700,
    letterSpacing: 0.15,
    height: 1.5,
  );

  /// Token `typography.titleSmall`.
  static const titleSmall = TextStyle(
    fontFamily: TokenFontFamily.heading,
    fontSize: 14,
    fontWeight: FontWeight.w400,
    letterSpacing: 0.1,
    height: 1.43,
  );

  /// Token `typography.bodyLarge`.
  static const bodyLarge = TextStyle(
    fontFamily: TokenFontFamily.body,
    fontSize: 16,
    fontWeight: FontWeight.w400,
    letterSpacing: 0.5,
    height: 1.5,
  );

  /// Token `typography.bodyMedium`.
  static const bodyMedium = TextStyle(
    fontFamily: TokenFontFamily.body,
    fontSize: 14,
    fontWeight: FontWeight.w400,
    letterSpacing: 0.25,
    height: 1.43,
  );

  /// Token `typography.bodySmall`.
  static const bodySmall = TextStyle(
    fontFamily: TokenFontFamily.body,
    fontSize: 12,
    fontWeight: FontWeight.w400,
    letterSpacing: 0.4,
    height: 1.33,
  );

  /// Token `typography.labelLarge`.
  static const labelLarge = TextStyle(
    fontFamily: TokenFontFamily.body,
    fontSize: 14,
    fontWeight: FontWeight.w500,
    letterSpacing: 0.1,
    height: 1.43,
  );

  /// Token `typography.labelMedium`.
  static const labelMedium = TextStyle(
    fontFamily: TokenFontFamily.body,
    fontSize: 12,
    fontWeight: FontWeight.w500,
    letterSpacing: 0.5,
    height: 1.33,
  );

  /// Token `typography.labelSmall`.
  static const labelSmall = TextStyle(
    fontFamily: TokenFontFamily.body,
    fontSize: 11,
    fontWeight: FontWeight.w500,
    letterSpacing: 0.5,
    height: 1.45,
  );
}
