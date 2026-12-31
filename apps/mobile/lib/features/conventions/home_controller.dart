import "dart:async";

import "package:flutter/foundation.dart";
import "package:flutter_riverpod/flutter_riverpod.dart";
import "package:flutter_riverpod/misc.dart";
import "package:tailtag_mobile/app/entry/entry_controller.dart";
import "package:tailtag_mobile/core/api/api_failure.dart";
import "package:tailtag_mobile/core/catches/catch_models.dart";
import "package:tailtag_mobile/core/catches/catch_providers.dart";
import "package:tailtag_mobile/core/session/foreground_signal.dart";
import "package:tailtag_mobile/core/session/player_scope.dart";

/// The most tiles that one row of the home shows (#637 G13).
const int homeRowLimit = 10;

/// What the home shows about catches at one convention. It lives in memory
/// only.
@immutable
final class HomeState {
  /// Creates a state.
  const new({
    this.catches,
    this.catchCount,
    this.catchesReading = true,
    this.catchesFailed = false,
    this.toReview,
    this.toReviewReading = true,
    this.reviewOff = false,
  });

  /// The newest catches, at most [homeRowLimit], or null before a good read.
  final List<CaughtFursuit>? catches;

  /// The number of catches, or null before a good read.
  final int? catchCount;

  /// Whether a read of the catches runs. It is true before the first read, so
  /// that the home says "Loading" from its first frame.
  final bool catchesReading;

  /// Whether the last finished read of the catches failed.
  final bool catchesFailed;

  /// The requests that wait for the player at this convention, or null before
  /// a good read.
  final int? toReview;

  /// Whether a read of [toReview] runs. It is true before the first read.
  final bool toReviewReading;

  /// Whether the server has no catch review (#512 AC27).
  final bool reviewOff;

  HomeState _copy({
    List<CaughtFursuit>? catches,
    int? catchCount,
    bool? catchesReading,
    bool? catchesFailed,
    int? toReview,
    bool? toReviewReading,
    bool? reviewOff,
  }) => HomeState(
    catches: catches ?? this.catches,
    catchCount: catchCount ?? this.catchCount,
    catchesReading: catchesReading ?? this.catchesReading,
    catchesFailed: catchesFailed ?? this.catchesFailed,
    toReview: toReview ?? this.toReview,
    toReviewReading: toReviewReading ?? this.toReviewReading,
    reviewOff: reviewOff ?? this.reviewOff,
  );
}

/// Owns the newest catches and the counts of the home at one convention.
///
/// It does not use the provider of the Catches section, because that one
/// follows the filter that the player chose there (#637 G3). Each read is on
/// its own, so one failure leaves the other data as it is. A failed read keeps
/// the last data.
final class HomeController extends Notifier<HomeState> {
  /// Creates the controller for [conventionId].
  new(this.conventionId);

  /// The selected convention.
  final int conventionId;

  int _lastCatchesRead = 0;
  int _lastToReviewRead = 0;

  @override
  HomeState build() {
    ref
      ..watch(playerScopeProvider)
      ..listen(foregroundSignalProvider, (_, _) {
        // A covered home reads when it shows again.
        if (!ref.isPaused) {
          unawaited(read());
        }
      });
    // The data stays while the picker is open, like the Catches list (#572).
    if (ref.watch(selectedConventionIdProvider) == conventionId) {
      ref.keepAlive();
    }
    _lastCatchesRead++;
    _lastToReviewRead++;
    return const HomeState();
  }

  /// Reads the catches and the count of requests to review.
  Future<void> read() => Future.wait([readCatches(), _readToReview()]);

  /// Reads the newest catches and their count.
  Future<void> readCatches() async {
    if (!ref.mounted) {
      return;
    }
    final scope = ref.read(playerScopeProvider);
    final id = ++_lastCatchesRead;
    bool live() => ref.mounted && scope.isActive && id == _lastCatchesRead;
    state = state._copy(catchesReading: true);
    try {
      final page = await ref
          .read(catchRepositoryProvider)
          .listCatches(
            conventionId: conventionId,
            pageSize: homeRowLimit,
            cancellation: scope.cancellation,
          );
      if (live()) {
        state = state._copy(
          catches: page.items,
          catchCount: page.catchCount,
          catchesReading: false,
          catchesFailed: false,
        );
      }
    } on ApiFailure {
      if (live()) {
        state = state._copy(catchesReading: false, catchesFailed: true);
      }
    }
  }

  Future<void> _readToReview() async {
    if (!ref.mounted) {
      return;
    }
    final scope = ref.read(playerScopeProvider);
    final id = ++_lastToReviewRead;
    bool live() => ref.mounted && scope.isActive && id == _lastToReviewRead;
    state = state._copy(toReviewReading: true);
    try {
      final summary = await ref
          .read(catchRepositoryProvider)
          .pendingSummary(
            conventionId: conventionId,
            cancellation: scope.cancellation,
          );
      if (live()) {
        state = state._copy(
          toReview: summary.pendingCount,
          toReviewReading: false,
          reviewOff: false,
        );
      }
    } on ApiFailure catch (failure) {
      if (live()) {
        state = state._copy(
          toReviewReading: false,
          reviewOff: switch (failure) {
            ApiNotFoundFailure(code: null) => true,
            ApiFailure() => null,
          },
        );
      }
    }
  }
}

/// The home data of one convention. It ends when the player scope or the
/// selected convention changes.
final NotifierProviderFamily<HomeController, HomeState, int>
homeControllerProvider = NotifierProvider.autoDispose
    .family<HomeController, HomeState, int>(HomeController.new);
