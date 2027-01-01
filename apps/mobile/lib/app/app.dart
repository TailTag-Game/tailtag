import "dart:async";

import "package:flutter/services.dart";
import "package:flutter_riverpod/flutter_riverpod.dart";
import "package:material_ui/material_ui.dart";
import "package:tailtag_mobile/app/entry/entry_controller.dart";
import "package:tailtag_mobile/app/router.dart";
import "package:tailtag_mobile/core/feature_flags/feature_flags_providers.dart";
import "package:tailtag_mobile/core/fursuits/fursuit_providers.dart";
import "package:tailtag_mobile/core/session/foreground_signal.dart";
import "package:tailtag_mobile/core/session/player_scope.dart";
import "package:tailtag_mobile/core/ui/tailtag_theme.dart";

/// Root application widget for TailTag.
class TailTagApp extends ConsumerStatefulWidget {
  /// Constructor for the TailTag widget.
  const new({super.key});

  @override
  ConsumerState<TailTagApp> createState() => _TailTagAppState();
}

class _TailTagAppState extends ConsumerState<TailTagApp> {
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    // `onShow` runs only after the app was hidden. A notification shade or
    // Face ID makes the app inactive but not hidden, so they do not fire it.
    _lifecycle = AppLifecycleListener(
      onShow: () => ref.read(foregroundSignalProvider.notifier).fire(),
    );
    // The passkey flag reads at start, before any screen needs it (#548).
    ref.read(passkeysEnabledProvider);
    // A tag image holds a QR code. Any left from an earlier run or an
    // earlier player goes at start, on sign-out, and on an account change.
    final share = ref.read(tagShareProvider);
    unawaited(share.clear());
    ref
      ..listenManual(playerScopeProvider, (_, _) => unawaited(share.clear()))
      // Keep the derived convention ID active so A -> B -> A switches flush on
      // B and clear kept lists from A even if B never opens those tabs (#572).
      ..listenManual(selectedConventionIdProvider, (_, _) {})
      // With no selection, only this one changes when the session ends.
      ..listenManual(homeOpenProvider, (_, _) {});
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // MaterialApp.router defaults to ThemeMode.system, following the phone's
    // light or dark setting.
    return MaterialApp.router(
      title: "TailTag",
      theme: buildTailTagTheme(),
      darkTheme: buildTailTagDarkTheme(),
      routerConfig: ref.watch(routerProvider),
      builder: (context, child) {
        final theme = Theme.of(context);
        final isDark = theme.brightness == Brightness.dark;
        final overlay =
            (isDark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark)
                .copyWith(
                  systemNavigationBarColor: theme.colorScheme.surface,
                  systemNavigationBarIconBrightness: isDark
                      ? Brightness.light
                      : Brightness.dark,
                );
        return AnnotatedRegion<SystemUiOverlayStyle>(
          value: overlay,
          child: child ?? const SizedBox.shrink(),
        );
      },
    );
  }
}
