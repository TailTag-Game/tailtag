import "dart:async";

import "package:flutter/foundation.dart";
import "package:flutter_riverpod/flutter_riverpod.dart";
import "package:tailtag_mobile/core/api/api_failure.dart";
import "package:tailtag_mobile/core/auth/auth_providers.dart";
import "package:tailtag_mobile/core/auth/auth_state.dart";
import "package:tailtag_mobile/core/privacy/terms_of_use.dart";
import "package:tailtag_mobile/core/session/player_profile.dart";
import "package:tailtag_mobile/core/session/player_profile_providers.dart";
import "package:tailtag_mobile/core/session/player_scope.dart";
import "package:tailtag_mobile/core/ui/generic_error.dart";

/// The message at the top of the terms screen.
enum TermsBanner {
  /// The device has no connection.
  noConnection,

  /// The server took too long to answer.
  timeout,

  /// Any other failure.
  unknownError,

  /// The server has newer terms than this build.
  outdated,

  /// The API refused the token while the native session stayed active.
  apiAccess,
}

/// A server profile that decides the next stage, and the scope it belongs
/// to.
@immutable
final class TermsResolution {
  /// Creates a resolution.
  const new(this.scope, this.profile);

  /// The player scope that read the profile.
  final PlayerScope scope;

  /// The server profile.
  final PlayerProfile profile;
}

/// What the terms screen shows. It lives in memory only.
@immutable
final class TermsAcceptanceState {
  /// Creates a state.
  const new({this.pending = false, this.banner, this.resolution});

  /// Whether an accept request runs.
  final bool pending;

  /// The banner, or null.
  final TermsBanner? banner;

  /// The profile that decides the next stage, or null.
  final TermsResolution? resolution;

  /// Whether the player can leave for another signed-in screen.
  bool get canLeave => !pending;
}

/// Accepts the current terms of use for the signed-in player (#567 AC9).
///
/// Acceptance is safe to repeat, so the player retries with Accept.
final class TermsAcceptanceController extends Notifier<TermsAcceptanceState> {
  @override
  TermsAcceptanceState build() {
    // A new player scope rebuilds this provider and clears the screen state.
    ref.watch(playerScopeProvider);
    return const TermsAcceptanceState();
  }

  /// Sends the acceptance of [termsOfUseVersion].
  Future<void> accept() async {
    if (state.pending || state.resolution != null) {
      return;
    }
    final scope = ref.read(playerScopeProvider);
    state = const TermsAcceptanceState(pending: true);
    final PlayerProfile profile;
    try {
      profile = await ref
          .read(playerProfileRepositoryProvider)
          .acceptTerms(
            termsVersion: termsOfUseVersion,
            cancellation: scope.cancellation,
          );
    } on ApiFailure catch (failure) {
      if (ref.mounted && scope.isActive) {
        await _afterFailure(scope, failure);
      }
      return;
    }
    if (ref.mounted && scope.isActive) {
      state = TermsAcceptanceState(
        pending: true,
        resolution: TermsResolution(scope, profile),
      );
    }
  }

  Future<void> _afterFailure(PlayerScope scope, ApiFailure failure) async {
    switch (failure) {
      case ApiCancelledFailure():
        state = const TermsAcceptanceState();
      case ApiValidationFailure():
        state = const TermsAcceptanceState(banner: TermsBanner.outdated);
      case ApiUnauthenticatedFailure():
        final session = ref.read(authSessionProvider);
        await session.recheckSession();
        // If the session ended, the state events move the stage.
        if (ref.mounted && scope.isActive && session.state is AuthSignedIn) {
          state = const TermsAcceptanceState(banner: TermsBanner.apiAccess);
        }
      case ApiPermissionFailure():
        // The profile is disabled now. A fresh read lets the app route.
        await _resolveFromRead(scope);
      case ApiFailure():
        state = TermsAcceptanceState(banner: _bannerFor(failure));
    }
  }

  Future<void> _resolveFromRead(PlayerScope scope) async {
    try {
      final profile = await ref
          .read(playerProfileRepositoryProvider)
          .fetch(cancellation: scope.cancellation);
      if (!ref.mounted || !scope.isActive) {
        return;
      }
      if (profile.isEnabled &&
          profile.onboardingComplete &&
          profile.termsAcceptanceRequired) {
        // The stage would not change, so the screen stays and can retry.
        state = const TermsAcceptanceState(banner: TermsBanner.unknownError);
        return;
      }
      state = TermsAcceptanceState(
        pending: true,
        resolution: TermsResolution(scope, profile),
      );
    } on ApiFailure catch (failure) {
      if (ref.mounted && scope.isActive) {
        state = TermsAcceptanceState(banner: _bannerFor(failure));
      }
    }
  }

  static TermsBanner _bannerFor(ApiFailure failure) =>
      switch (genericErrorFor(failure)) {
        GenericError.noConnection => TermsBanner.noConnection,
        GenericError.timeout => TermsBanner.timeout,
        _ => TermsBanner.unknownError,
      };
}

/// The terms screen state. It ends when the screen leaves or the player
/// scope changes.
final NotifierProvider<TermsAcceptanceController, TermsAcceptanceState>
termsAcceptanceControllerProvider =
    NotifierProvider.autoDispose<
      TermsAcceptanceController,
      TermsAcceptanceState
    >(TermsAcceptanceController.new);
