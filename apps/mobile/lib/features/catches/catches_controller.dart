import "dart:async";

import "package:flutter/foundation.dart";
import "package:flutter_riverpod/flutter_riverpod.dart";
import "package:flutter_riverpod/misc.dart";
import "package:tailtag_mobile/app/entry/entry_controller.dart";
import "package:tailtag_mobile/core/api/api_failure.dart";
import "package:tailtag_mobile/core/catches/catch_models.dart";
import "package:tailtag_mobile/core/catches/catch_providers.dart";
import "package:tailtag_mobile/core/conventions/convention.dart";
import "package:tailtag_mobile/core/conventions/convention_providers.dart";
import "package:tailtag_mobile/core/session/foreground_signal.dart";
import "package:tailtag_mobile/core/session/player_scope.dart";

/// What the collection shows. It lives in memory only.
@immutable
final class CatchesState {
  /// Creates a state.
  const new({
    required this.filter,
    this.catches,
    this.catchCount,
    this.conventions = const [],
    this.hasNext = false,
    this.reading = false,
    this.loadingMore = false,
    this.moreFailed = false,
    this.readFailure,
  });

  /// The convention filter, or null for every convention.
  final int? filter;

  /// The loaded catches, newest first, or null before the first read.
  final List<CaughtFursuit>? catches;

  /// The number of catches on all pages, or null before the first read.
  final int? catchCount;

  /// The player's conventions, for the filter chips.
  final List<Convention> conventions;

  /// Whether a later page exists.
  final bool hasNext;

  /// Whether a first-page read runs.
  final bool reading;

  /// Whether a later page loads.
  final bool loadingMore;

  /// Whether the last read of a later page failed. The next page then loads
  /// only when the player asks (#638 G9).
  final bool moreFailed;

  /// The failure of the last first-page read, or null.
  final ApiFailure? readFailure;
}

/// Owns the private collection while the Catches section is alive. It shows
/// only completed catches, never a pending request.
final class CatchesController extends Notifier<CatchesState> {
  /// Creates the controller for the selected convention [conventionId],
  /// which is the default filter. With none, the default is every convention.
  new(this.conventionId);

  /// The selected convention of the home, or null when none is selected.
  final int? conventionId;

  int _lastRead = 0;
  int _page = 1;

  /// Whether a later page that no longer exists already started a new read.
  /// A second one in a row counts as a failure, so the reads never loop.
  bool _restarted = false;

  @override
  CatchesState build() {
    ref
      ..watch(playerScopeProvider)
      ..listen(foregroundSignalProvider, (_, _) {
        if (!ref.isPaused) {
          unawaited(read());
        }
      });
    final selectedConvention = ref.watch(selectedConventionIdProvider);
    if (ref.watch(homeOpenProvider) && selectedConvention == conventionId) {
      ref.keepAlive();
    }
    _lastRead++;
    _page = 1;
    _restarted = false;
    return CatchesState(filter: conventionId, reading: true);
  }

  /// Shows [filter] and reads its first page.
  Future<void> select(int? filter) async {
    if (filter == state.filter) {
      return;
    }
    _lastRead++;
    state = CatchesState(filter: filter, conventions: state.conventions);
    await read();
  }

  /// Reads the conventions and the first page of the filter again.
  Future<void> read() async {
    if (!ref.mounted) {
      return;
    }
    final scope = ref.read(playerScopeProvider);
    final id = ++_lastRead;
    bool live() => ref.mounted && scope.isActive && id == _lastRead;
    final filter = state.filter;
    state = CatchesState(
      filter: filter,
      catches: state.catches,
      catchCount: state.catchCount,
      conventions: state.conventions,
      hasNext: state.hasNext,
      reading: true,
      moreFailed: state.moreFailed,
    );
    try {
      final enrollments = await ref
          .read(conventionRepositoryProvider)
          .listEnrollments(cancellation: scope.cancellation);
      if (!live()) {
        return;
      }
      final page = await ref
          .read(catchRepositoryProvider)
          .listCatches(conventionId: filter, cancellation: scope.cancellation);
      if (!live()) {
        return;
      }
      _page = 1;
      state = CatchesState(
        filter: filter,
        catches: page.items,
        catchCount: page.catchCount,
        conventions: [
          for (final enrollment in enrollments) enrollment.convention,
        ],
        hasNext: page.hasNext,
      );
    } on ApiCancelledFailure {
      return;
    } on ApiFailure catch (failure) {
      if (live()) {
        state = CatchesState(
          filter: filter,
          catches: state.catches,
          catchCount: state.catchCount,
          conventions: state.conventions,
          hasNext: state.hasNext,
          moreFailed: state.moreFailed,
          readFailure: failure,
        );
      }
    }
  }

  /// Loads the next page, at the end of the list.
  Future<void> loadMore() async {
    if (!state.hasNext || state.loadingMore || state.reading) {
      return;
    }
    final scope = ref.read(playerScopeProvider);
    final id = _lastRead;
    bool live() => ref.mounted && scope.isActive && id == _lastRead;
    final current = state;
    CatchesState withMore({
      List<CaughtFursuit>? catches,
      int? catchCount,
      bool? hasNext,
      bool loadingMore = false,
      bool moreFailed = false,
      ApiFailure? readFailure,
    }) => CatchesState(
      filter: current.filter,
      catches: catches ?? current.catches,
      catchCount: catchCount ?? current.catchCount,
      conventions: current.conventions,
      hasNext: hasNext ?? current.hasNext,
      loadingMore: loadingMore,
      moreFailed: moreFailed,
      readFailure: readFailure,
    );
    // The message of a failed refresh stays until a page loads.
    CatchesState failed() =>
        withMore(moreFailed: true, readFailure: current.readFailure);
    state = withMore(
      loadingMore: true,
      moreFailed: current.moreFailed,
      readFailure: current.readFailure,
    );
    try {
      final page = await ref
          .read(catchRepositoryProvider)
          .listCatches(
            conventionId: current.filter,
            page: _page + 1,
            cancellation: scope.cancellation,
          );
      if (!live()) {
        return;
      }
      _page++;
      _restarted = false;
      // A new catch moves the others down, so a page can repeat one.
      final shown = {
        for (final item in current.catches ?? const <CaughtFursuit>[]) item.id,
      };
      state = withMore(
        catches: [
          ...?current.catches,
          for (final item in page.items)
            if (!shown.contains(item.id)) item,
        ],
        catchCount: page.catchCount,
        hasNext: page.hasNext,
      );
    } on ApiCancelledFailure {
      return;
    } on ApiNotFoundFailure {
      // The list is shorter now, so this page can never load.
      if (!live()) {
        return;
      }
      if (_restarted) {
        state = failed();
      } else {
        _restarted = true;
        await read();
      }
    } on ApiFailure {
      if (live()) {
        state = failed();
      }
    }
  }
}

/// The collection of the selected convention's home. It stays in memory for
/// the signed-in session and selected convention, and ends when the player
/// scope or selected convention changes (#572).
final NotifierProviderFamily<CatchesController, CatchesState, int?>
catchesControllerProvider = NotifierProvider.autoDispose
    .family<CatchesController, CatchesState, int?>(CatchesController.new);
