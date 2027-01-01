import "dart:async";

import "package:flutter/foundation.dart";
import "package:flutter_riverpod/flutter_riverpod.dart";
import "package:tailtag_mobile/app/entry/entry_controller.dart";
import "package:tailtag_mobile/core/api/api_failure.dart";
import "package:tailtag_mobile/core/auth/auth_providers.dart";
import "package:tailtag_mobile/core/auth/auth_state.dart";
import "package:tailtag_mobile/core/catches/catch_models.dart";
import "package:tailtag_mobile/core/catches/catch_providers.dart";
import "package:tailtag_mobile/core/conventions/convention.dart";
import "package:tailtag_mobile/core/session/foreground_signal.dart";
import "package:tailtag_mobile/core/session/player_scope.dart";
import "package:tailtag_mobile/features/catches/convention_headers.dart";

/// The message at the top of the request list.
enum RequestsBanner {
  /// The server has no catch flow.
  serviceOff,

  /// The player cannot use catches at the selected convention.
  ineligible,

  /// The API refused the token while the native session stayed active.
  apiAccess,

  /// Another action changed the request before the withdrawal.
  changed,

  /// The request is gone: the window closed or cleanup deleted it.
  gone,

  /// A withdrawal ended with no definite answer.
  withdrawUnknown,

  /// A withdrawal failed, in [RequestsState.failure].
  withdrawFailed,
}

/// What the request list shows. It lives in memory only.
@immutable
final class RequestsState {
  /// Creates a state.
  const new({
    this.requests,
    this.conventions = const {},
    this.reading = false,
    this.readFailure,
    this.banner,
    this.failure,
    this.withdrawing,
    this.ineligibleEvents = 0,
  });

  /// The requests in server order, or null before the first read.
  final List<PlayerCatchRequest>? requests;

  /// The known conventions by ID, for the group headers.
  final Map<int, Convention> conventions;

  /// Whether a read runs.
  final bool reading;

  /// The failure of the last read, or null.
  final ApiFailure? readFailure;

  /// The message, or null.
  final RequestsBanner? banner;

  /// The failure for [RequestsBanner.withdrawFailed].
  final ApiFailure? failure;

  /// The request whose withdrawal runs, or null.
  final int? withdrawing;

  /// Increments on each transition into [RequestsBanner.ineligible], so a
  /// fast follow-up read that clears [banner] before the next build frame does
  /// not swallow the home reload.
  final int ineligibleEvents;

  RequestsState _copy({
    List<PlayerCatchRequest>? requests,
    Map<int, Convention>? conventions,
    bool? reading,
    RequestsBanner? banner,
    ApiFailure? failure,
    bool clearReadFailure = false,
    bool clearBanner = false,
    bool clearWithdrawing = false,
    int? withdrawing,
    ApiFailure? readFailure,
  }) => RequestsState(
    requests: requests ?? this.requests,
    conventions: conventions ?? this.conventions,
    reading: reading ?? this.reading,
    readFailure: clearReadFailure ? null : readFailure ?? this.readFailure,
    banner: clearBanner ? null : banner ?? this.banner,
    failure: clearBanner ? null : failure ?? this.failure,
    withdrawing: clearWithdrawing ? null : withdrawing ?? this.withdrawing,
    ineligibleEvents:
        !clearBanner &&
            banner == RequestsBanner.ineligible &&
            this.banner != RequestsBanner.ineligible
        ? ineligibleEvents + 1
        : ineligibleEvents,
  );
}

/// The banners that describe a read, not an action. A successful read
/// always clears them.
const Set<RequestsBanner> _readBanners = {
  RequestsBanner.serviceOff,
  RequestsBanner.ineligible,
  RequestsBanner.apiAccess,
};

/// Owns the player's request list while the Requests section is alive.
///
/// It reads on open, on foreground return, on pull to refresh, after a
/// withdrawal, and once at the earliest review deadline on screen. It
/// never polls. A withdrawal with no definite answer is never repeated by
/// itself: the list is read again instead.
final class RequestsController extends Notifier<RequestsState> {
  int _lastRead = 0;
  int _buildToken = 0;
  Timer? _deadline;

  /// Whether the action banner stays through the next successful read. An
  /// action that reads again sets it, so the banner shows next to the
  /// current state once. The read after that clears it (#543).
  bool _keepBanner = false;

  @override
  RequestsState build() {
    ref
      ..watch(playerScopeProvider)
      ..listen(foregroundSignalProvider, (_, _) {
        if (!ref.isPaused) {
          unawaited(read());
        }
      })
      ..onCancel(() => _deadline?.cancel())
      ..onDispose(() => _deadline?.cancel());
    // A new selection starts a new list.
    ref.watch(selectedConventionIdProvider);
    if (ref.watch(homeOpenProvider)) {
      ref.keepAlive();
    }
    _buildToken++;
    _lastRead++;
    _keepBanner = false;
    _deadline?.cancel();
    return const RequestsState(reading: true);
  }

  /// Reads the requests and the conventions that their headers need.
  Future<void> read() async {
    if (!ref.mounted) {
      return;
    }
    final scope = ref.read(playerScopeProvider);
    final id = ++_lastRead;
    bool live() => ref.mounted && scope.isActive && id == _lastRead;
    state = state._copy(reading: true);
    try {
      final requests = await ref
          .read(catchRepositoryProvider)
          .listRequests(cancellation: scope.cancellation);
      if (!live()) {
        return;
      }
      final conventions = await readHeaderConventions(
        ref,
        scope,
        requests.map((request) => request.conventionId),
        live: live,
      );
      if (conventions == null) {
        return;
      }
      final keep = _keepBanner && !_readBanners.contains(state.banner);
      _keepBanner = false;
      state = RequestsState(
        requests: requests,
        conventions: conventions,
        banner: keep ? state.banner : null,
        failure: keep ? state.failure : null,
        ineligibleEvents: state.ineligibleEvents,
      );
      _publishCount();
      _armDeadline(requests);
    } on ApiFailure catch (failure) {
      if (live()) {
        await _afterFailedRead(scope, failure, live);
      }
    }
  }

  /// Withdraws [request]. It returns true when the server confirmed it.
  Future<bool> withdraw(PlayerCatchRequest request) async {
    if (state.withdrawing != null) {
      return false;
    }
    final scope = ref.read(playerScopeProvider);
    final buildToken = _buildToken;
    bool live() => ref.mounted && scope.isActive && buildToken == _buildToken;
    // A read that runs now can carry the state from before the withdrawal.
    _lastRead++;
    _keepBanner = false;
    state = state._copy(
      reading: false,
      withdrawing: request.id,
      clearBanner: true,
    );
    try {
      final updated = await ref
          .read(catchRepositoryProvider)
          .withdraw(request.id, cancellation: scope.cancellation);
      if (!live()) {
        return false;
      }
      state = state._copy(
        clearWithdrawing: true,
        requests: [
          for (final item in state.requests ?? const <PlayerCatchRequest>[])
            if (item.id == updated.id) updated else item,
        ],
      );
      _publishCount();
      // The list is read again after each withdrawal (#511 AC25).
      unawaited(read());
      return true;
    } on ApiFailure catch (failure) {
      if (!live()) {
        return false;
      }
      state = state._copy(clearWithdrawing: true);
      await _afterFailedWithdraw(scope, failure, live);
      return false;
    }
  }

  void _publishCount() => ref
      .read(sentPendingCountProvider.notifier)
      .take(state.requests ?? const []);

  Future<void> _afterFailedWithdraw(
    PlayerScope scope,
    ApiFailure failure,
    bool Function() live,
  ) async {
    void showAndRead(RequestsBanner banner) {
      state = state._copy(banner: banner);
      _keepBanner = true;
      unawaited(read());
    }

    switch (failure) {
      case ApiCancelledFailure():
        return;
      case ApiConflictFailure(code: "request_state_changed"):
        showAndRead(RequestsBanner.changed);
      case ApiConflictFailure(code: "review_window_closed") ||
          ApiNotFoundFailure(code: "request_not_found"):
        showAndRead(RequestsBanner.gone);
      // A 5xx can come from a proxy after the server committed the
      // withdrawal, so it is an unknown outcome too.
      case ApiConnectivityFailure() ||
          ApiTimeoutFailure() ||
          ApiServerFailure():
        showAndRead(RequestsBanner.withdrawUnknown);
      case ApiNotFoundFailure(code: null):
        state = state._copy(banner: RequestsBanner.serviceOff);
      case ApiPermissionFailure():
        state = state._copy(banner: RequestsBanner.ineligible);
      case ApiUnauthenticatedFailure():
        if (await _sessionStaysActive(scope) && live()) {
          state = state._copy(banner: RequestsBanner.apiAccess);
        }
      case ApiFailure():
        state = state._copy(
          banner: RequestsBanner.withdrawFailed,
          failure: failure,
        );
    }
  }

  Future<void> _afterFailedRead(
    PlayerScope scope,
    ApiFailure failure,
    bool Function() live,
  ) async {
    switch (failure) {
      case ApiCancelledFailure():
        return;
      case ApiNotFoundFailure(code: null):
        state = state._copy(
          reading: false,
          banner: RequestsBanner.serviceOff,
          clearReadFailure: true,
        );
      case ApiPermissionFailure():
        state = state._copy(
          reading: false,
          banner: RequestsBanner.ineligible,
          clearReadFailure: true,
        );
      case ApiUnauthenticatedFailure():
        if (await _sessionStaysActive(scope) && live()) {
          state = state._copy(
            reading: false,
            banner: RequestsBanner.apiAccess,
            clearReadFailure: true,
          );
        } else if (live()) {
          state = state._copy(reading: false);
        }
      case ApiFailure():
        state = state._copy(reading: false, readFailure: failure);
    }
  }

  /// Reads again at the earliest deadline on screen, when that window's
  /// requests leave the list.
  void _armDeadline(List<PlayerCatchRequest> requests) {
    _deadline?.cancel();
    if (ref.isPaused) {
      return;
    }
    final now = DateTime.now();
    DateTime? earliest;
    for (final request in requests) {
      final at = request.reviewDeadlineAt;
      if (at.isAfter(now) && (earliest == null || at.isBefore(earliest))) {
        earliest = at;
      }
    }
    if (earliest == null) {
      return;
    }
    // One extra second, so the server time is past the deadline too.
    _deadline = Timer(
      earliest.difference(now) + const Duration(seconds: 1),
      () {
        if (ref.mounted && !ref.isPaused) {
          unawaited(read());
        }
      },
    );
  }

  Future<bool> _sessionStaysActive(PlayerScope scope) async {
    final session = ref.read(authSessionProvider);
    await session.recheckSession();
    return scope.isActive && session.state is AuthSignedIn;
  }
}

/// The number of sent requests that wait for an owner, for the "Sent" tab.
///
/// The tab shows it while the list itself is off screen. A watch on
/// [requestsControllerProvider] would keep the list active there, so it would
/// read off screen (#572) and use up a banner that the player did not see
/// (#543). It is 0 until the first good read.
final class SentPendingCount extends Notifier<int> {
  @override
  int build() {
    ref
      ..watch(playerScopeProvider)
      ..watch(selectedConventionIdProvider);
    return 0;
  }

  /// Counts [requests], the list of the last good read or withdrawal.
  void take(List<PlayerCatchRequest> requests) =>
      state = requests.where((request) => request.isPending).length;
}

/// The count of [SentPendingCount].
final NotifierProvider<SentPendingCount, int> sentPendingCountProvider =
    NotifierProvider<SentPendingCount, int>(SentPendingCount.new);

/// The player's request list. It stays in memory for the signed-in session and
/// selected convention, and ends when the player scope or selected convention
/// changes (#572).
final NotifierProvider<RequestsController, RequestsState>
requestsControllerProvider =
    NotifierProvider.autoDispose<RequestsController, RequestsState>(
      RequestsController.new,
    );
