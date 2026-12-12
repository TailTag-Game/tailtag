# TailTag mobile

This directory is the TailTag V0 Flutter host for Android and iOS. FVM selects
Flutter 3.50.1; Dart is bundled with that Flutter SDK.

The Dart project is `tailtag_mobile`. Installed apps use the name `TailTag` and
the identifier `app.tailtag`.

The current UI is only a neutral scaffold proving startup, routing, and
Riverpod composition.

The launcher icon is a temporary placeholder: a tag in the `scheme.primary`
token color with a paw-print cutout, on white. The official logo in #432
replaces it. Android uses an adaptive vector icon in `android/app/src/main/res/`.
iOS uses the PNG set in `ios/Runner/Assets.xcassets/AppIcon.appiconset/`. The
splash screen is still the Flutter default.

Run these from the repository root on Windows, macOS, or Linux (iOS targets
need macOS with Xcode):

- `task mobile-setup` installs locked dependencies (needs FVM and the pinned
  SDK; run `fvm install` here once).
- `task mobile-check` checks the generated API client against the OpenAPI
  snapshot, then runs format, analysis, and tests; it does not build.
- `task mobile-api-generate` regenerates the API client after a contract change.
- `task mobile-doctor` diagnoses the environment.
- `task mobile-run DEVICE=<id>` launches the app on one connected Android or iOS
  target, using `config/development.json` copied from
  `config/development.example.json`.
- `task mobile-showcase DEVICE=<id>` launches the component showcase, a
  development-only app that shows the shared components and tokens. It needs no
  configuration file. See [Shared UI](lib/core/ui/README.md#showcase).

Setup, configuration, local connectivity, CI, and the API contract and client
conventions are in
[Mobile contributor environment](../../docs/development/mobile.md). The Clerk
auth boundary is described in its
[Authentication](../../docs/development/mobile.md#authentication) section.
