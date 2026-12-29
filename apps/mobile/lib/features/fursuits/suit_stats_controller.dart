import "dart:async";

import "package:flutter/foundation.dart";
import "package:flutter_riverpod/flutter_riverpod.dart";
import "package:tailtag_mobile/core/api/api_failure.dart";
import "package:tailtag_mobile/core/fursuits/fursuit.dart";
import "package:tailtag_mobile/core/fursuits/fursuit_providers.dart";
import "package:tailtag_mobile/core/session/foreground_signal.dart";
import "package:tailtag_mobile/core/session/player_scope.dart";

/// The counts of the player's suits. They live in memory only.
@immutable
final class SuitStatsState {
  /// Creates a state.
  const new({this.stats = const {}, this.reading = true});

  /// The counts of the last good read, by suit ID.
  final Map<int, FursuitStats> stats;

  /// Whether a read runs. Before the first read it is true, so that a screen
  /// says "Loading" from its first frame.
  final bool reading;
}

/// Owns the counts of the player's suits over all conventions (#647).
///
/// The suit list and the suit detail read them when they open, on pull to
/// refresh, and after a confirmed session change. It also reads on foreground
/// return. A failed read keeps the last counts and shows no message, because
/// the counts must not block the other parts of the screen (#640 G3).
final class SuitStatsController extends Notifier<SuitStatsState> {
  int _lastRead = 0;

  @override
  SuitStatsState build() {
    ref
      ..watch(playerScopeProvider)
      ..listen(foregroundSignalProvider, (_, _) => unawaited(read()));
    _lastRead++;
    return const SuitStatsState();
  }

  /// Reads the counts.
  Future<void> read() async {
    if (!ref.mounted) {
      return;
    }
    final scope = ref.read(playerScopeProvider);
    final id = ++_lastRead;
    bool live() => ref.mounted && scope.isActive && id == _lastRead;
    state = SuitStatsState(stats: state.stats);
    try {
      final rows = await ref
          .read(fursuitRepositoryProvider)
          .listStats(cancellation: scope.cancellation);
      if (live()) {
        state = SuitStatsState(
          stats: {for (final row in rows) row.fursuitId: row},
          reading: false,
        );
      }
    } on ApiFailure {
      if (live()) {
        state = SuitStatsState(stats: state.stats, reading: false);
      }
    }
  }
}

/// The counts. They end when no suit screen shows them or the player scope
/// changes.
final NotifierProvider<SuitStatsController, SuitStatsState> suitStatsProvider =
    NotifierProvider.autoDispose<SuitStatsController, SuitStatsState>(
      SuitStatsController.new,
    );
