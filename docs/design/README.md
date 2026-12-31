# TailTag design tokens

This folder is the source of truth for the TailTag design tokens. A design token is a named design value, such as a color or a spacing step. The tokens set color roles, text styles, spacing, shape, elevation, icon rules, and the accessibility baseline. Shared Flutter widgets (#139) and the component set (#138) use them.

This folder has four files:

| File | Contents |
|------|----------|
| [`tokens.json`](tokens.json) | Every base token and every light color value. |
| [`tokens.dark.json`](tokens.dark.json) | Every dark color value, using the same color token names as `tokens.json`. |
| `README.md` | The meaning and usage of each token group, and the rules that go with them. |
| [`components.md`](components.md) | The shared components, their states, and their accessibility rules. |

This README does not repeat token values. To find a value, look it up in `tokens.json` (light and base tokens) or `tokens.dark.json` (dark color tokens) by its token name, for example `color.scheme.primary`.

## Format

`tokens.json` uses the [Design Tokens Format Module 2025.10](https://www.designtokens.org/TR/2025.10/format/). This format is a stable JSON format from a W3C community group. Design tools such as Tokens Studio for Figma can read and write it.

- Each token has a `$type` and a `$value`.
- A color value is an sRGB object with `components` and a `hex` fallback.
- A `px` value is one Flutter logical pixel. That is one dp on Android and one pt on iOS.
- A text style `lineHeight` is a multiplier of the font size. It is the same number as the Flutter `TextStyle.height` value.

## Change process

The current approved definition is the version of this folder on `main`.

To propose a change:

1. Open one pull request that changes `tokens.json` or `tokens.dark.json` and this README together.
2. If a color value changes, update the matching contrast table in this README and in `components.md`.
3. The project owner approves and merges the pull request.

gtrotsuka and RadiantCyrus can review a change before or after the merge. If a designer raises a concern after the merge, a new pull request revises or reverts the change.

## Color

### How the palette was made

The palette comes from the TailTag logo. It uses the logo blue, a soft white, and near-black, with grays that have the same cool tint. Red, green, and amber show only errors and status.

Blue marks a part that a player can press, or a part that is selected. A part that only decorates the screen is gray, so the photos of the suits stand out. The logo blue `#3057CB` has a contrast of only 3.03:1 on the dark screen, so the dark theme uses the pale blue of the claws, `#B7CCF2`.

The blue style sheet in the design file names each Material color role in light and dark, except one. `surfaceTint` is not on the sheet, so it has the `primary` value.

Shared widgets read the values from `tokens.json` and `tokens.dark.json`. They do not call `ColorScheme.fromSeed`, so a Flutter upgrade cannot change the palette.

### Material color roles

The `color.scheme` group holds each non-deprecated Material 3 `ColorScheme` role in Flutter 3.50.1. Each token name is the Flutter property name. An "on" role is the text and icon color for the role that it names.

| Roles | Use |
|-------|-----|
| `primary`, `onPrimary` | The main action on a screen and active states, for example a filled button or a selected tab |
| `primaryContainer`, `onPrimaryContainer` | A softer blue fill, for example a tonal button or the selected navigation pill |
| `secondary` and its container roles | Gray parts that only decorate, for example the circle of a row icon or an image placeholder |
| `tertiary` and its container roles | A contrasting accent where primary and secondary do not fit |
| `error` and its container roles | Errors and destructive actions |
| `surface`, `surfaceDim`, `surfaceBright` | Screen backgrounds |
| `surfaceContainerLowest` to `surfaceContainerHighest` | Backgrounds that sit on a surface, for example cards, sheets, and text fields. Higher levels sit on top of lower levels. |
| `onSurface` | Main text and icons on any surface role |
| `onSurfaceVariant` | Secondary text, hints, and icons on any surface role |
| `outline` | Edges that a user must see, for example a text field border or an outlined button |
| `outlineVariant` | Decorative dividers only. It has a contrast of 1.23:1 in light and 1.60:1 in dark, so it must not mark a meaningful edge. |
| `inverseSurface`, `onInverseSurface`, `inversePrimary` | Elements that sit in reverse colors, for example a snackbar and its action |
| The `Fixed` roles | Colors that stay the same in light and dark themes. `primaryFixedDim` is the splash background in light mode. |
| `shadow`, `scrim`, `surfaceTint` | Shadows, the dim layer behind a dialog, and the tint that Material adds to raised surfaces |

### Status colors

Material 3 has an error role but no success or warning role. The `color.status` group adds them. It also has the soft fill behind an error message.

| Roles | Use | Source color in light and dark |
|-------|-----|-------------------------------|
| `success`, `onSuccess`, `successContainer`, `onSuccessContainer` | A completed action, for example a confirmed catch | `#006C45`, `#5BD69A` |
| `warning`, `onWarning`, `warningContainer`, `onWarningContainer` | A state that needs attention but is not an error, for example a slow connection | `#7A5900`, `#F5C04E` |
| `errorContainer`, `onErrorContainer` | A failure, for example no connection. The `color.scheme` roles with these names are stronger fills, and no component uses them. | `#C62F37`, `#FF6B6B` |

The v1 style sheet gives the `success` and `warning` colors. It also says that a status fill is a 16% tint of its color. So each container token is 16% of its color over the raised surface, which is white in light and `surfaceContainerHigh` in dark.

| Role | Value |
|------|-------|
| `onSuccessContainer`, `onWarningContainer` | The status color itself |
| `onErrorContainer` in light | `color.scheme.onErrorContainer`. The error color on its tint is only 4.25:1. |
| `onErrorContainer` in dark | `#FF7F7F`, a lighter error color. The error color on its tint is only 4.51:1. |
| `onSuccess`, `onWarning` | Tone 100 in light and tone 20 in dark, with the hue and chroma of the status color |

Hue, chroma, and tone are the three parts of a color in the Material HCT color space. Tone is the lightness. To make an "on" value again, run this with the `material_color_utilities` package:

```dart
final source = Hct.fromInt(0xFF5BD69A); // The status color.
Hct.from(source.hue, source.chroma, 20).toInt(); // The tone of the role.
```

### Status needs more than color

Color alone must never carry a status. Each status also has an icon and a text label.

| Status | Icon | Text label |
|--------|------|------------|
| Success | `Icons.check_circle_outlined` | Says what succeeded, for example "Catch confirmed" |
| Warning | `Icons.warning_amber_outlined` | Says what needs attention |
| Error | `Icons.error_outlined` | Says what failed and what to do next |
| Selected | The Filled version of the icon replaces the Outlined version | The control label stays visible or readable by a screen reader |

## Light and dark themes

The app supports both the light theme and the dark theme. It follows the phone's appearance setting (`ThemeMode.system`).

- `tokens.json` holds the light color values and all theme-independent tokens (typography, spacing, radius, elevation, and size).
- `tokens.dark.json` overrides `color.scheme.*` and `color.status.*` with dark values using the exact same token names.
- Both themes meet the same WCAG 2.2 contrast rules. See [Contrast table](#contrast-table).
- In the dark theme, raised surfaces step up in luminance using `surfaceContainer` and `surfaceContainerHigh`, so they do not depend on their shadow. See [Visual direction](components.md#visual-direction).

## Typography

Text uses two bundled fonts.

| Token | Font | Styles |
|-------|------|--------|
| `font.family.heading` | Figtree | Display, headline, and title |
| `font.family.body` | K2D | Body and label |

The app bundles both fonts and downloads none. For a character that a font does not have, Flutter uses a platform font. For example, both fonts have no Cyrillic, Greek, or Japanese letters and no emoji.

The "Continue with Google" button keeps the platform system font, because Google sets its look. The printed tag image also keeps the platform system font, so its look does not change.

The `typography` group holds the 15 text styles of the v1 style sheet. The sheet has a Baseline and an Emphasized weight for each style. `headlineSmall`, `titleLarge`, and `titleMedium` use the Emphasized weight, 700, so screen and card titles read clearly from a distance. The other styles use the Baseline weight. [Visual direction](components.md#visual-direction) lists the four parts that change the weight of their style.

### Font files

The files are in `apps/mobile/assets/fonts/`. They are unmodified files from [Google Fonts](https://github.com/google/fonts) at commit `d50d12f162efc7bde4ce60f64b03949c56c9f317`.

| File | Source | Weights |
|------|--------|---------|
| `figtree/Figtree-VariableFont_wght.ttf` | `ofl/figtree/Figtree[wght].ttf` | 300 to 900 in one variable file |
| `k2d/K2D-Regular.ttf` | `ofl/k2d/K2D-Regular.ttf` | 400 |
| `k2d/K2D-Medium.ttf` | `ofl/k2d/K2D-Medium.ttf` | 500 |
| `k2d/K2D-Bold.ttf` | `ofl/k2d/K2D-Bold.ttf` | 700, for the selected navigation label |

If a text style needs another K2D weight, add the file for that weight.

The fonts are under the SIL Open Font License 1.1 and not under the Apache License 2.0 of this repository. The `OFL.txt` file beside each font has the license. The app also bundles both license files and adds them to the Flutter license list. #651 adds the screen that shows the list.

| Styles | Use |
|--------|-----|
| `displayLarge`, `displayMedium`, `displaySmall` | Large short text, for example a catch count |
| `headlineLarge`, `headlineMedium`, `headlineSmall` | Screen headings |
| `titleLarge`, `titleMedium`, `titleSmall` | App bar titles, section titles, and card titles. The app bar title uses the Baseline weight, 400. |
| `bodyLarge`, `bodyMedium`, `bodySmall` | Paragraphs and list row text |
| `labelLarge`, `labelMedium`, `labelSmall` | Buttons, chips, tabs, and captions |

The sizes are for a text scale of 1.0. Flutter multiplies them by the user's text scale. See [Accessibility](#accessibility).

The app name shows as a plain-text "TailTag" wordmark in the heading font. See [Brand](#brand).

## Spacing

The `spacing` group is a 4 px grid. Use these steps for padding and gaps. Do not use other values in shared widgets.

| Token | Use |
|-------|-----|
| `spacing.xs` | The gap between an icon and its label |
| `spacing.sm` | Gaps inside a compact group, for example between chips |
| `spacing.md` | Gaps between the parts of a list row or card |
| `spacing.lg` | Screen side padding and card padding |
| `spacing.xl` | Gaps between sections of a screen |
| `spacing.xxl` | Large breaks, for example above a screen's first section |
| `spacing.xxxl` | The space around an empty state |

## Shape

The `radius` group is the Material 3 shape scale. It sets corner radii.

| Token | Use |
|-------|-----|
| `radius.none` | Edge-to-edge images and full-width bars |
| `radius.extraSmall` | Menus |
| `radius.small` | Badges, and a photo inside a card |
| `radius.medium` | Text fields and snackbars |
| `radius.large` | Cards, status banners, and the pressed or selected shape of a list row |
| `radius.extraLarge` | Dialogs and bottom sheets |

A larger container has a larger radius. Buttons, chips, the switch, and the navigation bar indicator use a stadium shape (`StadiumBorder`), because a pill means "press me". A stadium shape has fully round ends, so it has no radius token. The [component set](components.md#visual-direction) explains these rules.

## Elevation

The `elevation` group holds the Material 3 elevation levels. Material 3 shows elevation mostly with the surface tint, not with heavy shadows.

| Token | Use |
|-------|-----|
| `elevation.level0` | Flat surfaces |
| `elevation.level1` | Elevated cards and elevated buttons |
| `elevation.level2` | The navigation bar, menus, and an app bar while content scrolls under it |
| `elevation.level3` | Floating action buttons, dialogs, and search bars |
| `elevation.level4` | The hover and focus state of a level 3 element |
| `elevation.level5` | The pressed or dragged state of a level 3 element |

## Icons

Icons come from Material Icons. Flutter includes them through `uses-material-design: true` in `apps/mobile/pubspec.yaml`, so they need no new dependency.

- The default style is Outlined, for example `Icons.home_outlined`.
- The Filled version marks a selected state, for example `Icons.home` on the selected tab.
- Back, share, and more use `Icons.adaptive.arrow_back`, `Icons.adaptive.share`, and `Icons.adaptive.more`. On iOS these show the iOS-style shapes.
- Icons inside buttons and chips use `size.icon.small`. The circle of the empty state icon uses `size.icon.large`. All other icons use `size.icon.medium`.
- Every icon-only control must have a text label for screen readers, for example through `tooltip` or `Semantics`.

## Image placeholders

A player or fursuit without an image shows a placeholder.

- The placeholder shows initials from the display name or fursuit name. It uses up to two initials.
- Both kinds have a `secondaryContainer` background and `onSecondaryContainer` initials.
- If the name is empty, the placeholder shows `Icons.person_outlined` for a player or `Icons.pets_outlined` for a fursuit, in the same colors.
- The icon and the name next to the placeholder tell a player from a fursuit. Color is not the only signal.
- Avatars are circles. A list row avatar is `size.avatar.small`, and a header avatar is `size.avatar.large`.

## Accessibility

These rules are the accessibility baseline. Shared widgets (#139) must meet them.

| Rule | Requirement |
|------|-------------|
| Text contrast | At least 4.5:1 for body text. This is WCAG 2.2 level AA. |
| Large text and UI contrast | At least 3:1 for large text, UI component edges, and focus indicators |
| Touch target | At least `size.minTarget` wide and high on Android and iOS |
| Text scale | Core controls stay usable at 200% text scale |
| Status | Color is never the only signal. See [Status needs more than color](#status-needs-more-than-color). |
| Selected state | A selected or toggled control tells screen readers its state. Use a standard Material control, or set `selected` or `toggled` in `Semantics` on a custom control. |
| Focus | The focus indicator color depends on the background. Use `primary` on `surface`, `surfaceDim`, `surfaceBright`, and the `surfaceContainer` roles. Use `inversePrimary` on `inverseSurface`, for example on a snackbar action. Buttons, icon buttons, chips, list rows, tappable cards, switch rows, navigation destinations, and tabs show a ring. The ring is `size.focusRing.width` wide. Text fields show a thicker border. [Focus ring](components.md#focus-ring) says where each ring sits. |

The `size.minTarget` minimum also covers the 44 pt minimum in the Apple guidelines.

#139 will use these `flutter_test` checks to prove the contrast, target, and label rules:

- `androidTapTargetGuideline`
- `iOSTapTargetGuideline`
- `textContrastGuideline`
- `labeledTapTargetGuideline`

These four checks do not test text scale or selected state. #139 will add two widget tests for those rules:

- A text-scale test sets `TextScaler.linear(2.0)`. It makes sure that no text overflows and that each core control can still be tapped.
- A selected-state test uses `isSemantics` to make sure that a selected control reports its state.

### Contrast table

The ratios use the WCAG 2.2 contrast formula on the values in `tokens.json` (light) and `tokens.dark.json` (dark). Each table includes every text and background pair in the tokens. It also includes the status pairs and the placeholder pair (`onSecondaryContainer` on `secondaryContainer`).

#### Light theme

| Foreground | Background | Kind | Ratio | Minimum | Result |
|---|---|---|---|---|---|
| `onPrimary` | `primary` | Text | 6.27:1 | 4.5:1 | Pass |
| `onPrimaryContainer` | `primaryContainer` | Text | 10.03:1 | 4.5:1 | Pass |
| `onSecondary` | `secondary` | Text | 6.64:1 | 4.5:1 | Pass |
| `onSecondaryContainer` | `secondaryContainer` | Text | 14.73:1 | 4.5:1 | Pass |
| `onTertiary` | `tertiary` | Text | 6.64:1 | 4.5:1 | Pass |
| `onTertiaryContainer` | `tertiaryContainer` | Text | 15.41:1 | 4.5:1 | Pass |
| `onError` | `error` | Text | 5.44:1 | 4.5:1 | Pass |
| `onErrorContainer` | `errorContainer` | Text | 10.98:1 | 4.5:1 | Pass |
| `onSuccess` | `success` | Text | 6.50:1 | 4.5:1 | Pass |
| `onSuccessContainer` | `successContainer` | Text | 5.07:1 | 4.5:1 | Pass |
| `onWarning` | `warning` | Text | 6.45:1 | 4.5:1 | Pass |
| `onWarningContainer` | `warningContainer` | Text | 5.09:1 | 4.5:1 | Pass |
| `status.onErrorContainer` | `status.errorContainer` | Text | 10.44:1 | 4.5:1 | Pass |
| `onPrimaryFixed` | `primaryFixed` | Text | 13.93:1 | 4.5:1 | Pass |
| `onPrimaryFixed` | `primaryFixedDim` | Text | 12.60:1 | 4.5:1 | Pass |
| `onPrimaryFixedVariant` | `primaryFixed` | Text | 10.03:1 | 4.5:1 | Pass |
| `onPrimaryFixedVariant` | `primaryFixedDim` | Text | 9.07:1 | 4.5:1 | Pass |
| `onSecondaryFixed` | `secondaryFixed` | Text | 13.93:1 | 4.5:1 | Pass |
| `onSecondaryFixed` | `secondaryFixedDim` | Text | 10.82:1 | 4.5:1 | Pass |
| `onSecondaryFixedVariant` | `secondaryFixed` | Text | 7.21:1 | 4.5:1 | Pass |
| `onSecondaryFixedVariant` | `secondaryFixedDim` | Text | 5.60:1 | 4.5:1 | Pass |
| `onTertiaryFixed` | `tertiaryFixed` | Text | 13.93:1 | 4.5:1 | Pass |
| `onTertiaryFixed` | `tertiaryFixedDim` | Text | 10.82:1 | 4.5:1 | Pass |
| `onTertiaryFixedVariant` | `tertiaryFixed` | Text | 7.21:1 | 4.5:1 | Pass |
| `onTertiaryFixedVariant` | `tertiaryFixedDim` | Text | 5.60:1 | 4.5:1 | Pass |
| `onSurface` | `surface` | Text | 16.43:1 | 4.5:1 | Pass |
| `onSurface` | `surfaceDim` | Text | 14.33:1 | 4.5:1 | Pass |
| `onSurface` | `surfaceBright` | Text | 18.04:1 | 4.5:1 | Pass |
| `onSurface` | `surfaceContainerLowest` | Text | 18.04:1 | 4.5:1 | Pass |
| `onSurface` | `surfaceContainerLow` | Text | 17.15:1 | 4.5:1 | Pass |
| `onSurface` | `surfaceContainer` | Text | 18.04:1 | 4.5:1 | Pass |
| `onSurface` | `surfaceContainerHigh` | Text | 14.72:1 | 4.5:1 | Pass |
| `onSurface` | `surfaceContainerHighest` | Text | 13.41:1 | 4.5:1 | Pass |
| `onSurfaceVariant` | `surface` | Text | 6.05:1 | 4.5:1 | Pass |
| `onSurfaceVariant` | `surfaceDim` | Text | 5.28:1 | 4.5:1 | Pass |
| `onSurfaceVariant` | `surfaceBright` | Text | 6.64:1 | 4.5:1 | Pass |
| `onSurfaceVariant` | `surfaceContainerLowest` | Text | 6.64:1 | 4.5:1 | Pass |
| `onSurfaceVariant` | `surfaceContainerLow` | Text | 6.32:1 | 4.5:1 | Pass |
| `onSurfaceVariant` | `surfaceContainer` | Text | 6.64:1 | 4.5:1 | Pass |
| `onSurfaceVariant` | `surfaceContainerHigh` | Text | 5.42:1 | 4.5:1 | Pass |
| `onSurfaceVariant` | `surfaceContainerHighest` | Text | 4.94:1 | 4.5:1 | Pass |
| `primary` | `surface` | Text | 5.71:1 | 4.5:1 | Pass |
| `error` | `surface` | Text | 4.95:1 | 4.5:1 | Pass |
| `success` | `surface` | Text | 5.92:1 | 4.5:1 | Pass |
| `warning` | `surface` | Text | 5.88:1 | 4.5:1 | Pass |
| `onInverseSurface` | `inverseSurface` | Text | 14.25:1 | 4.5:1 | Pass |
| `inversePrimary` | `inverseSurface` | Text | 9.64:1 | 4.5:1 | Pass |
| `outline` | `surface` | Component edge | 4.42:1 | 3:1 | Pass |
| `outline` | `surfaceContainerHighest` | Component edge | 3.60:1 | 3:1 | Pass |
| `primary` | `surface` | Focus indicator | 5.71:1 | 3:1 | Pass |
| `primary` | `surfaceDim` | Focus indicator | 4.98:1 | 3:1 | Pass |
| `inversePrimary` | `inverseSurface` | Focus indicator | 9.64:1 | 3:1 | Pass |
| `outlineVariant` | `surface` | Decorative divider | 1.23:1 | None | Decorative only |

#### Dark theme

| Foreground | Background | Kind | Ratio | Minimum | Result |
|---|---|---|---|---|---|
| `onPrimary` | `primary` | Text | 10.52:1 | 4.5:1 | Pass |
| `onPrimaryContainer` | `primaryContainer` | Text | 9.98:1 | 4.5:1 | Pass |
| `onSecondary` | `secondary` | Text | 9.48:1 | 4.5:1 | Pass |
| `onSecondaryContainer` | `secondaryContainer` | Text | 11.96:1 | 4.5:1 | Pass |
| `onTertiary` | `tertiary` | Text | 9.48:1 | 4.5:1 | Pass |
| `onTertiaryContainer` | `tertiaryContainer` | Text | 14.44:1 | 4.5:1 | Pass |
| `onError` | `error` | Text | 6.85:1 | 4.5:1 | Pass |
| `onErrorContainer` | `errorContainer` | Text | 7.25:1 | 4.5:1 | Pass |
| `onSuccess` | `success` | Text | 7.26:1 | 4.5:1 | Pass |
| `onSuccessContainer` | `successContainer` | Text | 6.16:1 | 4.5:1 | Pass |
| `onWarning` | `warning` | Text | 7.87:1 | 4.5:1 | Pass |
| `onWarningContainer` | `warningContainer` | Text | 6.63:1 | 4.5:1 | Pass |
| `status.onErrorContainer` | `status.errorContainer` | Text | 5.12:1 | 4.5:1 | Pass |
| `onPrimaryFixed` | `primaryFixed` | Text | 13.93:1 | 4.5:1 | Pass |
| `onPrimaryFixed` | `primaryFixedDim` | Text | 12.60:1 | 4.5:1 | Pass |
| `onPrimaryFixedVariant` | `primaryFixed` | Text | 10.03:1 | 4.5:1 | Pass |
| `onPrimaryFixedVariant` | `primaryFixedDim` | Text | 9.07:1 | 4.5:1 | Pass |
| `onSecondaryFixed` | `secondaryFixed` | Text | 13.93:1 | 4.5:1 | Pass |
| `onSecondaryFixed` | `secondaryFixedDim` | Text | 10.82:1 | 4.5:1 | Pass |
| `onSecondaryFixedVariant` | `secondaryFixed` | Text | 7.21:1 | 4.5:1 | Pass |
| `onSecondaryFixedVariant` | `secondaryFixedDim` | Text | 5.60:1 | 4.5:1 | Pass |
| `onTertiaryFixed` | `tertiaryFixed` | Text | 13.93:1 | 4.5:1 | Pass |
| `onTertiaryFixed` | `tertiaryFixedDim` | Text | 10.82:1 | 4.5:1 | Pass |
| `onTertiaryFixedVariant` | `tertiaryFixed` | Text | 7.21:1 | 4.5:1 | Pass |
| `onTertiaryFixedVariant` | `tertiaryFixedDim` | Text | 5.60:1 | 4.5:1 | Pass |
| `onSurface` | `surface` | Text | 17.30:1 | 4.5:1 | Pass |
| `onSurface` | `surfaceDim` | Text | 17.30:1 | 4.5:1 | Pass |
| `onSurface` | `surfaceBright` | Text | 10.00:1 | 4.5:1 | Pass |
| `onSurface` | `surfaceContainerLowest` | Text | 18.21:1 | 4.5:1 | Pass |
| `onSurface` | `surfaceContainerLow` | Text | 16.72:1 | 4.5:1 | Pass |
| `onSurface` | `surfaceContainer` | Text | 15.97:1 | 4.5:1 | Pass |
| `onSurface` | `surfaceContainerHigh` | Text | 14.44:1 | 4.5:1 | Pass |
| `onSurface` | `surfaceContainerHighest` | Text | 12.50:1 | 4.5:1 | Pass |
| `onSurfaceVariant` | `surface` | Text | 9.48:1 | 4.5:1 | Pass |
| `onSurfaceVariant` | `surfaceDim` | Text | 9.48:1 | 4.5:1 | Pass |
| `onSurfaceVariant` | `surfaceBright` | Text | 5.48:1 | 4.5:1 | Pass |
| `onSurfaceVariant` | `surfaceContainerLowest` | Text | 9.98:1 | 4.5:1 | Pass |
| `onSurfaceVariant` | `surfaceContainerLow` | Text | 9.17:1 | 4.5:1 | Pass |
| `onSurfaceVariant` | `surfaceContainer` | Text | 8.75:1 | 4.5:1 | Pass |
| `onSurfaceVariant` | `surfaceContainerHigh` | Text | 7.91:1 | 4.5:1 | Pass |
| `onSurfaceVariant` | `surfaceContainerHighest` | Text | 6.85:1 | 4.5:1 | Pass |
| `primary` | `surface` | Text | 11.71:1 | 4.5:1 | Pass |
| `error` | `surface` | Text | 6.85:1 | 4.5:1 | Pass |
| `success` | `surface` | Text | 10.44:1 | 4.5:1 | Pass |
| `warning` | `surface` | Text | 11.35:1 | 4.5:1 | Pass |
| `onInverseSurface` | `inverseSurface` | Text | 14.44:1 | 4.5:1 | Pass |
| `inversePrimary` | `inverseSurface` | Text | 5.70:1 | 4.5:1 | Pass |
| `outline` | `surface` | Component edge | 5.45:1 | 3:1 | Pass |
| `outline` | `surfaceContainerHighest` | Component edge | 3.94:1 | 3:1 | Pass |
| `primary` | `surface` | Focus indicator | 11.71:1 | 3:1 | Pass |
| `primary` | `surfaceBright` | Focus indicator | 6.77:1 | 3:1 | Pass |
| `inversePrimary` | `inverseSurface` | Focus indicator | 5.70:1 | 3:1 | Pass |
| `outlineVariant` | `surface` | Decorative divider | 1.60:1 | None | Decorative only |

## Brand

Finn the Panther (GitHub `FinnThePanther`) owns the TailTag name and brand.

The TailTag code uses the [Apache License 2.0](../../LICENSE). Section 6 of that license grants no permission to use the TailTag name, logos, or other marks.

- The [brand files](brand/README.md) hold the logo, its license terms, its usage rules, and its export steps.
- The theme uses the blue of the logo background and the pale blue of the claws. The gradients and the other logo colors are not design tokens.
- The app name shows as a plain-text "TailTag" wordmark in the heading font.
- The launcher icon and the splash screen of the apps show the logo. The splash background is `primaryFixedDim` in light mode and `surface` in dark mode. In light mode, `surface` is too close to the pale arm of the logo, so the edge of the logo does not show on it. `token_parity_test.dart` compares the native colors with the token files.
