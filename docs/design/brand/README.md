# TailTag brand files

This folder holds the TailTag logo and its exports. An export is a file that an app, a store, or a web page can use directly.

## Ownership and license

Finn the Panther (GitHub `FinnThePanther`) owns the TailTag name and brand.

Zen (GitHub `radiantcyrus`) drew the logo and keeps the copyright to the drawing. TailTag uses the logo with the permission of Zen. [Issue #432](https://github.com/TailTag-Game/tailtag/issues/432#issuecomment-8262025672) records that permission.

All rights to the files in this folder are reserved for Zen and TailTag. The [Apache License 2.0](../../../LICENSE) covers the TailTag code. It grants no rights to the logo or the TailTag name.

With the permission of Zen, you can use the unmodified logo files for these purposes:

- To build TailTag from this repository.
- To contribute to TailTag.
- To refer to TailTag, for example in an article.

You cannot use the logo for another product, or in a way that suggests that TailTag supports your product. If you publish a fork, replace the logo and the name. A fork is your own version of the code.

### Copies outside this folder

The same terms apply to each copy of the logo in this repository. If you add a copy, add its path here.

| Path | Made from |
|------|-----------|
| `apps/mobile/android/app/src/main/res/drawable/ic_launcher_foreground.xml` | `logo.svg` |
| `apps/mobile/android/app/src/main/res/drawable/ic_launcher_background.xml` | `logo.svg` |
| `apps/mobile/android/app/src/main/res/drawable/ic_launcher_monochrome.xml` | `logo-mono.svg` |
| `apps/mobile/ios/Runner/Assets.xcassets/AppIcon.appiconset/AppIcon.png` | `logo-tile-1024.png` |
| `apps/mobile/ios/Runner/Assets.xcassets/LaunchImage.imageset/*.png` | `logo-tile-rounded.svg` |
| `apps/site/logo.svg` | `logo-tile-rounded.svg` |
| `services/api/operator_console/static/operator_console/logo.svg` | `logo-tile-rounded.svg` |

## Files

| File | Use |
|------|-----|
| `logo.svg` | The source. It has the 1024 px logo and 256 px of extra drawing on each side, for icon shapes that crop the edges. |
| `logo-mono.svg` | The one-color version, with the same size and position as the source. The gaps between the fingers, claws, and tail are transparent. |
| `logo-tile.svg` | The 1024 px logo without the extra drawing. The PNG files come from it. |
| `logo-tile-rounded.svg` | The same logo with rounded corners, for web pages and the iOS splash screen. |
| `logo-tile-1024.png` | The iOS app icon. It has no transparency. |
| `logo-play-512.png` | The Google Play store icon. |

The square corners of the app icons are correct. iOS, Android, and Google Play make the rounded corners.

## Usage rules

- Show the logo on its blue tile. Only the Android themed icon uses the one-color version, because Android sets its colors.
- Show the tile at 32 px or larger. System icons and the browser tab icon can be smaller.
- Keep a clear space around the tile. The space is one eighth of the tile width on each side.
- Do not stretch, rotate, or recolor the logo, and do not add effects to it.
- Do not put a name inside the tile. The app name shows as plain text in the heading font. See [Typography](../README.md#typography).

### Colors

The app theme uses two of these colors as `primary`: `#3057CB` in light mode and `#B7CCF2` in dark mode. The gradients and the other colors are for the logo only. The app takes its colors from the [design tokens](../README.md#color) and not from this table.

| Part | Color |
|------|-------|
| Background | A radial gradient from `#3057CB` to `#5A23D1` |
| Tail | A linear gradient from `#FFFFFF` to `#EAECFF` |
| Arm and fingers | `#FFFFFF` and `#EDF0FF` |
| Claws | `#B7CCF2` |

## Make the exports again

The export tool is `@resvg/resvg-js-cli` version `2.6.2-beta.1`. It needs Node.js. The last step also needs uv.

1. Change `logo.svg`.
2. Copy `logo.svg` to `logo-tile.svg`. In the `<svg>` tag of the copy, set `width` and `height` to `1024` and `viewBox` to `0 0 1024 1024`.
3. Copy `logo.svg` to `logo-mono.svg`. In the copy, remove the `<rect>` and `<defs>` elements, and set the `fill` of each `<path>` to `black`.
4. Copy `logo-tile.svg` to `logo-tile-rounded.svg`. In the copy, put the `<rect>` and all `<path>` elements in `<g clip-path="url(#tile)">`. Add this element at the start of `<defs>`:

   ```xml
   <clipPath id="tile">
   <rect width="1024" height="1024" rx="229"/>
   </clipPath>
   ```

5. In this folder, make the two PNG files:

   ```bash
   npx -y @resvg/resvg-js-cli@2.6.2-beta.1 --fit-width 1024 logo-tile.svg logo-tile-1024.png
   npx -y @resvg/resvg-js-cli@2.6.2-beta.1 --fit-width 512 logo-tile.svg logo-play-512.png
   ```

6. In this folder, mark both PNG files as sRGB and remove the alpha channel from the iOS icon. The App Store rejects an icon with an alpha channel.

   ```bash
   uv run --no-project --with pillow==13.0.0 python -c '
   from PIL import Image, PngImagePlugin
   for name, mode in (("logo-tile-1024.png", "RGB"), ("logo-play-512.png", "RGBA")):
       info = PngImagePlugin.PngInfo()
       info.add(b"sRGB", b"\x00")
       Image.open(name).convert(mode).save(name, pnginfo=info)
   '
   ```

7. In this folder, copy the files for iOS, the homepage, and the operator console, and make the iOS splash images:

   ```bash
   ios=../../../apps/mobile/ios/Runner/Assets.xcassets
   cp logo-tile-1024.png "$ios/AppIcon.appiconset/AppIcon.png"
   cp logo-tile-rounded.svg ../../../apps/site/logo.svg
   cp logo-tile-rounded.svg ../../../services/api/operator_console/static/operator_console/logo.svg
   npx -y @resvg/resvg-js-cli@2.6.2-beta.1 --fit-width 160 logo-tile-rounded.svg "$ios/LaunchImage.imageset/LaunchImage.png"
   npx -y @resvg/resvg-js-cli@2.6.2-beta.1 --fit-width 320 logo-tile-rounded.svg "$ios/LaunchImage.imageset/LaunchImage@2x.png"
   npx -y @resvg/resvg-js-cli@2.6.2-beta.1 --fit-width 480 logo-tile-rounded.svg "$ios/LaunchImage.imageset/LaunchImage@3x.png"
   ```

8. Update the three Android files by hand. They use the same coordinates as `logo.svg`, so copy the `d` value of each `<path>` to the matching `android:pathData`. Copy a changed color or linear gradient too.

Android cannot draw the oval gradients of the arm and the fingers. In `ic_launcher_foreground.xml`, each of those shapes is a `#EDF0FF` path with a white oval on top. A `<clip-path>` with the same `d` value cuts the oval to the shape. If an oval gradient changes, change the oval path to match.
