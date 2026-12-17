# TailTag V0 design tokens

This folder is the source of truth for the TailTag V0 design tokens. A design token is a named design value, such as a color or a spacing step. The tokens set color roles, text styles, spacing, shape, elevation, icon rules, and the accessibility baseline. Shared Flutter widgets (#139) and the component set (#138) use them.

This folder has four files:

| File | Contents |
|------|----------|
| [`tokens.json`](tokens.json) | Every base token and every light color value. |
| [`tokens.dark.json`](tokens.dark.json) | Every dark color value, using the same color token names as `tokens.json`. |
| `README.md` | The meaning and usage of each token group, and the rules that go with them. |
| [`components.md`](components.md) | The V0 shared components, their states, and their accessibility rules. |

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

The color roles come from one seed color. A seed color is the single brand color that a palette is generated from.

| Item | Value |
|------|-------|
| Seed color | `#7C4DFF` (violet) |
| Scheme variant | `DynamicSchemeVariant.vibrant` |
| Tool | `ColorScheme.fromSeed` in Flutter 3.50.1 |

The project owner chose the Vibrant variant over the default Tonal Spot variant. Tonal Spot mutes this seed to a dusty violet.

To make either palette again, run this in Flutter 3.50.1 with `Brightness.light` or `Brightness.dark` and read each role:

```dart
ColorScheme.fromSeed(
  seedColor: const Color(0xFF7C4DFF),
  brightness: Brightness.light, // or Brightness.dark
  dynamicSchemeVariant: DynamicSchemeVariant.vibrant,
);
```

Shared widgets read the values from `tokens.json` and `tokens.dark.json`. They do not call `ColorScheme.fromSeed` at run time. A later Flutter version can then change its generator without changing the TailTag palettes.

### Material color roles

The `color.scheme` group holds each non-deprecated Material 3 `ColorScheme` role in Flutter 3.50.1. Each token name is the Flutter property name. An "on" role is the text and icon color for the role that it names.

| Roles | Use |
|-------|-----|
| `primary`, `onPrimary` | The main action on a screen and active states, for example a filled button or a selected tab |
| `primaryContainer`, `onPrimaryContainer` | A softer primary fill, for example a tonal button or the selected navigation pill |
| `secondary` and its container roles | Less prominent controls, for example filter chips |
| `tertiary` and its container roles | A contrasting accent where primary and secondary do not fit |
| `error` and its container roles | Errors and destructive actions |
| `surface`, `surfaceDim`, `surfaceBright` | Screen backgrounds |
| `surfaceContainerLowest` to `surfaceContainerHighest` | Backgrounds that sit on a surface, for example cards, sheets, and text fields. Higher levels sit on top of lower levels. |
| `onSurface` | Main text and icons on any surface role |
| `onSurfaceVariant` | Secondary text, hints, and icons on any surface role |
| `outline` | Edges that a user must see, for example a text field border or an outlined button |
| `outlineVariant` | Decorative dividers only. It has a contrast of 1.61:1 in light and 1.99:1 in dark, so it must not mark a meaningful edge. |
| `inverseSurface`, `onInverseSurface`, `inversePrimary` | Elements that sit in reverse colors, for example a snackbar and its action |
| The `Fixed` roles | Colors that stay the same in light and dark themes. |
| `shadow`, `scrim`, `surfaceTint` | Shadows, the dim layer behind a dialog, and the tint that Material adds to raised surfaces |

### Status colors

Material 3 has an error role but no success or warning role. The `color.status` group adds them in the same four-role shape as `error`.

| Roles | Use | Source color |
|-------|-----|--------------|
| `success`, `onSuccess`, `successContainer`, `onSuccessContainer` | A completed action, for example a confirmed catch | `#2E7D32` |
| `warning`, `onWarning`, `warningContainer`, `onWarningContainer` | A state that needs attention but is not an error, for example a slow connection | `#FFB300` |

Each status palette uses the Material custom color tones. In the light theme, tone 40 is the color, tone 100 is its "on" color, tone 90 is the container, and tone 10 is its "on" color. In the dark theme, tone 80 is the color, tone 20 is its "on" color, tone 30 is the container, and tone 90 is its "on" color. In both themes, the success container caps its chroma at the warning container chroma (21.9 in light, 32.9 in dark), so a success badge does not outshout the content next to it. Chroma is the colorfulness of a color in the Material HCT color space. The status colors are not harmonized with the seed. Harmonizing moves a color toward the seed hue, and here it moves warning toward error.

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
- In the dark theme, raised surfaces step up in luminance using `surfaceContainerLow` and `surfaceContainerHigh`, and cards use `color.scheme.shadow` instead of `color.scheme.primary`. See [Visual direction](components.md#visual-direction).

## Typography

Text uses the platform system font, `font.family.system`. Flutter uses Roboto on Android and SF Pro on iOS. The repository bundles no font file.

The `typography` group holds the 15 Material 3 text styles from Flutter 3.50.1 `Typography.englishLike2021`. Three styles are heavier than the Material default: `headlineSmall`, `titleLarge`, and `titleMedium` use weight 600, so screen, card, and row titles read clearly from a distance.

| Styles | Use |
|--------|-----|
| `displayLarge`, `displayMedium`, `displaySmall` | Large short text, for example a catch count |
| `headlineLarge`, `headlineMedium`, `headlineSmall` | Screen headings |
| `titleLarge`, `titleMedium`, `titleSmall` | App bar titles, section titles, and card titles |
| `bodyLarge`, `bodyMedium`, `bodySmall` | Paragraphs and list row text |
| `labelLarge`, `labelMedium`, `labelSmall` | Buttons, chips, tabs, and captions |

The sizes are for a text scale of 1.0. Flutter multiplies them by the user's text scale. See [Accessibility](#accessibility).

The app name shows as a plain-text "TailTag" wordmark in the system font. See [Brand](#brand).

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
- Icons inside buttons and chips use `size.icon.small`. The empty state icon uses `size.icon.large`. All other icons use `size.icon.medium`.
- Every icon-only control must have a text label for screen readers, for example through `tooltip` or `Semantics`.

## Image placeholders

A player or fursuit without an image shows a placeholder.

- The placeholder shows initials from the display name or fursuit name. It uses up to two initials.
- A player placeholder has a `primaryContainer` background and `onPrimaryContainer` initials.
- A fursuit placeholder has a `tertiaryContainer` background and `onTertiaryContainer` initials.
- If the name is empty, the placeholder shows `Icons.person_outlined` for a player or `Icons.pets_outlined` for a fursuit, in the same colors.
- The icon and the name next to the placeholder tell a player from a fursuit. Color is not the only signal.
- Avatars are circles. A list row avatar is `size.avatar.small`, and a header avatar is `size.avatar.large`.

## Accessibility

These rules are the V0 accessibility baseline. Shared widgets (#139) must meet them.

| Rule | Requirement |
|------|-------------|
| Text contrast | At least 4.5:1 for body text. This is WCAG 2.2 level AA. |
| Large text and UI contrast | At least 3:1 for large text, UI component edges, and focus indicators |
| Touch target | At least `size.minTarget` wide and high on Android and iOS |
| Text scale | Core controls stay usable at 200% text scale |
| Status | Color is never the only signal. See [Status needs more than color](#status-needs-more-than-color). |
| Selected state | A selected or toggled control tells screen readers its state. Use a standard Material control, or set `selected` or `toggled` in `Semantics` on a custom control. |
| Focus | The focus indicator color depends on the background. Use `primary` on `surface`, `surfaceDim`, `surfaceBright`, and the `surfaceContainer` roles. Use `inversePrimary` on `inverseSurface`, for example on a snackbar action. Buttons, icon buttons, and chips show a ring. The ring is `size.focusRing.width` wide and sits `size.focusRing.gap` outside the edge. Text fields show a thicker border. List rows, tappable cards, switch rows, and navigation destinations show the Material focus state layer, because Flutter cannot draw a ring on them through the theme. That state layer does not meet the 3:1 focus indicator minimum. This is a known V0 accessibility gap. The V0 accessibility review accepted it for V0 and opened a follow-up. See [Focus state layer](parity-review.md#focus-state-layer). |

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

The ratios use the WCAG 2.2 contrast formula on the values in `tokens.json` (light) and `tokens.dark.json` (dark). Each table includes every text and background pair in the tokens. It also includes the status pairs and the two placeholder pairs (`onPrimaryContainer` on `primaryContainer`, and `onTertiaryContainer` on `tertiaryContainer`).

#### Light theme

| Foreground | Background | Kind | Ratio | Minimum | Result |
|---|---|---|---|---|---|
| `onPrimary` | `primary` | Text | 6.46:1 | 4.5:1 | Pass |
| `onPrimaryContainer` | `primaryContainer` | Text | 7.28:1 | 4.5:1 | Pass |
| `onSecondary` | `secondary` | Text | 6.46:1 | 4.5:1 | Pass |
| `onSecondaryContainer` | `secondaryContainer` | Text | 7.20:1 | 4.5:1 | Pass |
| `onTertiary` | `tertiary` | Text | 6.44:1 | 4.5:1 | Pass |
| `onTertiaryContainer` | `tertiaryContainer` | Text | 7.25:1 | 4.5:1 | Pass |
| `onError` | `error` | Text | 6.46:1 | 4.5:1 | Pass |
| `onErrorContainer` | `errorContainer` | Text | 7.24:1 | 4.5:1 | Pass |
| `onSuccess` | `success` | Text | 6.44:1 | 4.5:1 | Pass |
| `onSuccessContainer` | `successContainer` | Text | 13.20:1 | 4.5:1 | Pass |
| `onWarning` | `warning` | Text | 6.46:1 | 4.5:1 | Pass |
| `onWarningContainer` | `warningContainer` | Text | 13.26:1 | 4.5:1 | Pass |
| `onPrimaryFixed` | `primaryFixed` | Text | 13.31:1 | 4.5:1 | Pass |
| `onPrimaryFixed` | `primaryFixedDim` | Text | 10.04:1 | 4.5:1 | Pass |
| `onPrimaryFixedVariant` | `primaryFixed` | Text | 7.28:1 | 4.5:1 | Pass |
| `onPrimaryFixedVariant` | `primaryFixedDim` | Text | 5.49:1 | 4.5:1 | Pass |
| `onSecondaryFixed` | `secondaryFixed` | Text | 13.20:1 | 4.5:1 | Pass |
| `onSecondaryFixed` | `secondaryFixedDim` | Text | 10.03:1 | 4.5:1 | Pass |
| `onSecondaryFixedVariant` | `secondaryFixed` | Text | 7.20:1 | 4.5:1 | Pass |
| `onSecondaryFixedVariant` | `secondaryFixedDim` | Text | 5.47:1 | 4.5:1 | Pass |
| `onTertiaryFixed` | `tertiaryFixed` | Text | 13.25:1 | 4.5:1 | Pass |
| `onTertiaryFixed` | `tertiaryFixedDim` | Text | 10.08:1 | 4.5:1 | Pass |
| `onTertiaryFixedVariant` | `tertiaryFixed` | Text | 7.25:1 | 4.5:1 | Pass |
| `onTertiaryFixedVariant` | `tertiaryFixedDim` | Text | 5.51:1 | 4.5:1 | Pass |
| `onSurface` | `surface` | Text | 16.26:1 | 4.5:1 | Pass |
| `onSurface` | `surfaceDim` | Text | 12.21:1 | 4.5:1 | Pass |
| `onSurface` | `surfaceBright` | Text | 16.26:1 | 4.5:1 | Pass |
| `onSurface` | `surfaceContainerLowest` | Text | 17.14:1 | 4.5:1 | Pass |
| `onSurface` | `surfaceContainerLow` | Text | 15.52:1 | 4.5:1 | Pass |
| `onSurface` | `surfaceContainer` | Text | 14.72:1 | 4.5:1 | Pass |
| `onSurface` | `surfaceContainerHigh` | Text | 13.94:1 | 4.5:1 | Pass |
| `onSurface` | `surfaceContainerHighest` | Text | 13.28:1 | 4.5:1 | Pass |
| `onSurfaceVariant` | `surface` | Text | 8.82:1 | 4.5:1 | Pass |
| `onSurfaceVariant` | `surfaceDim` | Text | 6.62:1 | 4.5:1 | Pass |
| `onSurfaceVariant` | `surfaceBright` | Text | 8.82:1 | 4.5:1 | Pass |
| `onSurfaceVariant` | `surfaceContainerLowest` | Text | 9.29:1 | 4.5:1 | Pass |
| `onSurfaceVariant` | `surfaceContainerLow` | Text | 8.42:1 | 4.5:1 | Pass |
| `onSurfaceVariant` | `surfaceContainer` | Text | 7.98:1 | 4.5:1 | Pass |
| `onSurfaceVariant` | `surfaceContainerHigh` | Text | 7.56:1 | 4.5:1 | Pass |
| `onSurfaceVariant` | `surfaceContainerHighest` | Text | 7.20:1 | 4.5:1 | Pass |
| `primary` | `surface` | Text | 6.13:1 | 4.5:1 | Pass |
| `error` | `surface` | Text | 6.13:1 | 4.5:1 | Pass |
| `success` | `surface` | Text | 6.11:1 | 4.5:1 | Pass |
| `warning` | `surface` | Text | 6.13:1 | 4.5:1 | Pass |
| `onInverseSurface` | `inverseSurface` | Text | 11.56:1 | 4.5:1 | Pass |
| `inversePrimary` | `inverseSurface` | Text | 7.68:1 | 4.5:1 | Pass |
| `outline` | `surface` | Component edge | 4.23:1 | 3:1 | Pass |
| `outline` | `surfaceContainerHighest` | Component edge | 3.45:1 | 3:1 | Pass |
| `primary` | `surface` | Focus indicator | 6.13:1 | 3:1 | Pass |
| `primary` | `surfaceDim` | Focus indicator | 4.60:1 | 3:1 | Pass |
| `inversePrimary` | `inverseSurface` | Focus indicator | 7.68:1 | 3:1 | Pass |
| `outlineVariant` | `surface` | Decorative divider | 1.61:1 | None | Decorative only |

#### Dark theme

| Foreground | Background | Kind | Ratio | Minimum | Result |
|---|---|---|---|---|---|
| `onPrimary` | `primary` | Text | 7.69:1 | 4.5:1 | Pass |
| `onPrimaryContainer` | `primaryContainer` | Text | 7.28:1 | 4.5:1 | Pass |
| `onSecondary` | `secondary` | Text | 7.75:1 | 4.5:1 | Pass |
| `onSecondaryContainer` | `secondaryContainer` | Text | 7.20:1 | 4.5:1 | Pass |
| `onTertiary` | `tertiary` | Text | 7.71:1 | 4.5:1 | Pass |
| `onTertiaryContainer` | `tertiaryContainer` | Text | 7.25:1 | 4.5:1 | Pass |
| `onError` | `error` | Text | 7.72:1 | 4.5:1 | Pass |
| `onErrorContainer` | `errorContainer` | Text | 7.24:1 | 4.5:1 | Pass |
| `onSuccess` | `success` | Text | 7.74:1 | 4.5:1 | Pass |
| `onSuccessContainer` | `successContainer` | Text | 7.25:1 | 4.5:1 | Pass |
| `onWarning` | `warning` | Text | 7.71:1 | 4.5:1 | Pass |
| `onWarningContainer` | `warningContainer` | Text | 7.23:1 | 4.5:1 | Pass |
| `onPrimaryFixed` | `primaryFixed` | Text | 13.31:1 | 4.5:1 | Pass |
| `onPrimaryFixed` | `primaryFixedDim` | Text | 10.04:1 | 4.5:1 | Pass |
| `onPrimaryFixedVariant` | `primaryFixed` | Text | 7.28:1 | 4.5:1 | Pass |
| `onPrimaryFixedVariant` | `primaryFixedDim` | Text | 5.49:1 | 4.5:1 | Pass |
| `onSecondaryFixed` | `secondaryFixed` | Text | 13.20:1 | 4.5:1 | Pass |
| `onSecondaryFixed` | `secondaryFixedDim` | Text | 10.03:1 | 4.5:1 | Pass |
| `onSecondaryFixedVariant` | `secondaryFixed` | Text | 7.20:1 | 4.5:1 | Pass |
| `onSecondaryFixedVariant` | `secondaryFixedDim` | Text | 5.47:1 | 4.5:1 | Pass |
| `onTertiaryFixed` | `tertiaryFixed` | Text | 13.25:1 | 4.5:1 | Pass |
| `onTertiaryFixed` | `tertiaryFixedDim` | Text | 10.08:1 | 4.5:1 | Pass |
| `onTertiaryFixedVariant` | `tertiaryFixed` | Text | 7.25:1 | 4.5:1 | Pass |
| `onTertiaryFixedVariant` | `tertiaryFixedDim` | Text | 5.51:1 | 4.5:1 | Pass |
| `onSurface` | `surface` | Text | 14.36:1 | 4.5:1 | Pass |
| `onSurface` | `surfaceDim` | Text | 14.36:1 | 4.5:1 | Pass |
| `onSurface` | `surfaceBright` | Text | 8.97:1 | 4.5:1 | Pass |
| `onSurface` | `surfaceContainerLowest` | Text | 14.93:1 | 4.5:1 | Pass |
| `onSurface` | `surfaceContainerLow` | Text | 13.28:1 | 4.5:1 | Pass |
| `onSurface` | `surfaceContainer` | Text | 12.69:1 | 4.5:1 | Pass |
| `onSurface` | `surfaceContainerHigh` | Text | 11.19:1 | 4.5:1 | Pass |
| `onSurface` | `surfaceContainerHighest` | Text | 9.57:1 | 4.5:1 | Pass |
| `onSurfaceVariant` | `surface` | Text | 10.92:1 | 4.5:1 | Pass |
| `onSurfaceVariant` | `surfaceDim` | Text | 10.92:1 | 4.5:1 | Pass |
| `onSurfaceVariant` | `surfaceBright` | Text | 6.82:1 | 4.5:1 | Pass |
| `onSurfaceVariant` | `surfaceContainerLowest` | Text | 11.34:1 | 4.5:1 | Pass |
| `onSurfaceVariant` | `surfaceContainerLow` | Text | 10.09:1 | 4.5:1 | Pass |
| `onSurfaceVariant` | `surfaceContainer` | Text | 9.64:1 | 4.5:1 | Pass |
| `onSurfaceVariant` | `surfaceContainerHigh` | Text | 8.51:1 | 4.5:1 | Pass |
| `onSurfaceVariant` | `surfaceContainerHighest` | Text | 7.28:1 | 4.5:1 | Pass |
| `primary` | `surface` | Text | 10.87:1 | 4.5:1 | Pass |
| `error` | `surface` | Text | 10.92:1 | 4.5:1 | Pass |
| `success` | `surface` | Text | 10.85:1 | 4.5:1 | Pass |
| `warning` | `surface` | Text | 10.88:1 | 4.5:1 | Pass |
| `onInverseSurface` | `inverseSurface` | Text | 10.15:1 | 4.5:1 | Pass |
| `inversePrimary` | `inverseSurface` | Text | 5.01:1 | 4.5:1 | Pass |
| `outline` | `surface` | Component edge | 5.85:1 | 3:1 | Pass |
| `outline` | `surfaceContainerHighest` | Component edge | 3.90:1 | 3:1 | Pass |
| `primary` | `surface` | Focus indicator | 10.87:1 | 3:1 | Pass |
| `primary` | `surfaceBright` | Focus indicator | 6.79:1 | 3:1 | Pass |
| `inversePrimary` | `inverseSurface` | Focus indicator | 5.01:1 | 3:1 | Pass |
| `outlineVariant` | `surface` | Decorative divider | 1.99:1 | None | Decorative only |

## Brand

Finn the Panther (GitHub `FinnThePanther`) owns the TailTag name and brand.

The TailTag code uses the [Apache License 2.0](../../LICENSE). Section 6 of that license grants no permission to use the TailTag name, logos, or other marks.

- V0 has no logo. The app name shows as a plain-text "TailTag" wordmark in the system font.
- Brand files, such as a future logo, go in `docs/design/brand/`. Each brand file must state its own license terms.
- The Flutter default launcher icon and splash screen stay in V0 until a logo exists. #432 tracks the logo, the launcher icon, and the splash screen.
