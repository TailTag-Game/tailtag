import "package:flutter/foundation.dart";
import "package:flutter_riverpod/flutter_riverpod.dart";
import "package:tailtag_mobile/core/api/api_failure.dart";
import "package:tailtag_mobile/core/auth/auth_providers.dart";
import "package:tailtag_mobile/core/auth/auth_state.dart";
import "package:tailtag_mobile/core/fursuits/fursuit.dart";
import "package:tailtag_mobile/core/session/player_profile.dart";
import "package:tailtag_mobile/core/session/player_profile_providers.dart";
import "package:tailtag_mobile/core/session/player_scope.dart";
import "package:tailtag_mobile/features/avatar/avatar_strings.dart";

/// The avatar write that runs.
enum AvatarAction {
  /// `PUT /api/profile/avatar/` with a picked photo.
  upload,

  /// `DELETE /api/profile/avatar/`.
  remove,
}

/// The message at the top of the avatar control or screen.
enum AvatarBanner {
  /// The write failed for a reason that a retry can fix, in
  /// [AvatarState.failure]. The banner offers Try again.
  retry,

  /// The server refused the write because the profile is disabled.
  profileDisabled,

  /// The API refused the token while the native session stayed active.
  apiAccess,
}

/// A server profile that an avatar write returned, and the scope it belongs
/// to.
@immutable
final class AvatarUpdate {
  /// Creates an update.
  const new(this.scope, this.profile, this.action);

  /// The player scope that sent the write.
  final PlayerScope scope;

  /// The profile after the write.
  final PlayerProfile profile;

  /// The write that produced [profile].
  final AvatarAction action;
}

/// What the avatar control and the avatar screen show. It lives in memory
/// only.
@immutable
final class AvatarState {
  /// Creates a state.
  const new({
    this.photo,
    this.pending,
    this.banner,
    this.failure,
    this.photoError,
    this.saved,
    this.update,
  });

  /// The photo of the running upload, or of the failed one that Try again
  /// sends again.
  final PickedPhoto? photo;

  /// The running write, or null.
  final AvatarAction? pending;

  /// The banner, or null.
  final AvatarBanner? banner;

  /// The failure for [AvatarBanner.retry].
  final ApiFailure? failure;

  /// The message under the photo button: the picker problem or the server's
  /// reason for refusing the photo.
  final String? photoError;

  /// The last photo that this controller saved, or null.
  final PickedPhoto? saved;

  /// The result of the last successful write, or null. The view reports it
  /// once.
  final AvatarUpdate? update;

  /// Whether a write runs.
  bool get busy => pending != null;
}

/// Owns the avatar writes for the onboarding control and the avatar screen.
/// A new player scope rebuilds it and clears its state.
final class AvatarController extends Notifier<AvatarState> {
  /// Repeats the write that failed with [AvatarBanner.retry].
  void Function()? _retry;

  @override
  AvatarState build() {
    ref.watch(playerScopeProvider);
    _retry = null;
    return const AvatarState();
  }

  /// Shows [message] from the photo picker. It changes nothing while a
  /// write runs.
  void showPickProblem(String message) {
    if (!state.busy) {
      state = AvatarState(photoError: message, saved: state.saved);
    }
  }

  /// Uploads [photo] as the avatar. It sends nothing while a write runs.
  Future<void> upload(PickedPhoto photo) async {
    if (state.busy) {
      return;
    }
    final scope = ref.read(playerScopeProvider);
    final saved = state.saved;
    _retry = null;
    state = AvatarState(
      photo: photo,
      pending: AvatarAction.upload,
      saved: saved,
    );
    try {
      final profile = await ref
          .read(playerProfileRepositoryProvider)
          .replaceAvatar(photo: photo, cancellation: scope.cancellation);
      if (ref.mounted && scope.isActive) {
        state = AvatarState(
          saved: photo,
          update: AvatarUpdate(scope, profile, AvatarAction.upload),
        );
      }
    } on ApiFailure catch (failure) {
      await _fail(
        scope,
        failure,
        saved: saved,
        photo: photo,
        retry: () => upload(photo),
      );
    }
  }

  /// Removes the avatar of [current], the last known profile. It sends
  /// nothing while a write runs.
  Future<void> remove(PlayerProfile current) async {
    if (state.busy) {
      return;
    }
    final scope = ref.read(playerScopeProvider);
    _retry = null;
    state = const AvatarState(pending: AvatarAction.remove);
    try {
      await ref
          .read(playerProfileRepositoryProvider)
          .removeAvatar(cancellation: scope.cancellation);
      if (ref.mounted && scope.isActive) {
        // The server answers 204 with no body, so the app clears the
        // address of the last known profile.
        final cleared = PlayerProfile(
          handle: current.handle,
          displayName: current.displayName,
          onboardingComplete: current.onboardingComplete,
          isEnabled: current.isEnabled,
          handleChangeAvailableAt: current.handleChangeAvailableAt,
        );
        state = AvatarState(
          update: AvatarUpdate(scope, cleared, AvatarAction.remove),
        );
      }
    } on ApiFailure catch (failure) {
      await _fail(scope, failure, retry: () => remove(current));
    }
  }

  /// Sends the failed write again.
  void retry() {
    final retry = _retry;
    if (!state.busy && retry != null) {
      retry();
    }
  }

  Future<void> _fail(
    PlayerScope scope,
    ApiFailure failure, {
    required void Function() retry,
    PickedPhoto? saved,
    PickedPhoto? photo,
  }) async {
    if (!ref.mounted || !scope.isActive) {
      return;
    }
    final AvatarState next;
    switch (failure) {
      case ApiCancelledFailure():
        next = AvatarState(saved: saved);
      case ApiValidationFailure(:final fieldErrors):
        final messages = fieldErrors["avatar"];
        next = AvatarState(
          saved: saved,
          photoError: messages == null || messages.isEmpty
              ? AvatarStrings.photoRejected
              : "${messages.first} ${AvatarStrings.chooseAnother}",
        );
      case ApiPermissionFailure():
        next = AvatarState(saved: saved, banner: AvatarBanner.profileDisabled);
      case ApiUnauthenticatedFailure():
        final session = ref.read(authSessionProvider);
        await session.recheckSession();
        // The session check can end the session, which closes the scope.
        if (!ref.mounted || !scope.isActive) {
          return;
        }
        next = AvatarState(
          saved: saved,
          banner: session.state is AuthSignedIn ? AvatarBanner.apiAccess : null,
        );
      case ApiFailure():
        _retry = retry;
        next = AvatarState(
          photo: photo,
          saved: saved,
          banner: AvatarBanner.retry,
          failure: failure,
        );
    }
    state = next;
  }
}

/// The avatar state. It ends when the onboarding form or the avatar screen
/// leaves.
final NotifierProvider<AvatarController, AvatarState> avatarControllerProvider =
    NotifierProvider.autoDispose(AvatarController.new);
