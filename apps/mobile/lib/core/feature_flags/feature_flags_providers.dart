import "dart:async";

import "package:flutter_riverpod/flutter_riverpod.dart";
import "package:tailtag_mobile/core/api/api_providers.dart";
import "package:tailtag_mobile/core/feature_flags/feature_flags_repository.dart";
import "package:tailtag_mobile/core/session/foreground_signal.dart";

/// The repository for the public feature flags.
final featureFlagsRepositoryProvider = Provider<FeatureFlagsRepository>(
  (ref) => FeatureFlagsRepository(ref.watch(apiTransportProvider)),
);

/// Whether the server shows passkey options in this environment (#548).
///
/// It is a display control only. Clerk still decides whether it accepts a
/// passkey. The value is false until a read succeeds, and any failed read
/// sets it to false. It reads when first used and on each foreground
/// return. It does not depend on the signed-in player, and nothing stores it
/// on the device.
final class PasskeysEnabled extends Notifier<bool> {
  int _lastRead = 0;

  @override
  bool build() {
    ref.listen(foregroundSignalProvider, (_, _) => unawaited(read()));
    scheduleMicrotask(() => unawaited(read()));
    return false;
  }

  /// Reads the flag. Only the latest read may change the value.
  Future<void> read() async {
    final id = ++_lastRead;
    bool enabled;
    try {
      enabled = await ref
          .read(featureFlagsRepositoryProvider)
          .fetchPasskeysEnabled();
    } on Object {
      enabled = false;
    }
    if (ref.mounted && id == _lastRead) {
      state = enabled;
    }
  }
}

/// The passkey display flag.
final passkeysEnabledProvider = NotifierProvider<PasskeysEnabled, bool>(
  PasskeysEnabled.new,
);
