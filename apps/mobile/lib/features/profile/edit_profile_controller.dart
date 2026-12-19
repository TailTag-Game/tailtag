import "package:flutter/foundation.dart";
import "package:flutter_riverpod/flutter_riverpod.dart";
import "package:tailtag_mobile/core/api/api_failure.dart";
import "package:tailtag_mobile/core/auth/auth_providers.dart";
import "package:tailtag_mobile/core/auth/auth_state.dart";
import "package:tailtag_mobile/core/session/player_profile.dart";
import "package:tailtag_mobile/core/session/player_profile_providers.dart";
import "package:tailtag_mobile/core/session/player_scope.dart";

/// The message at the top of the Edit profile form (#570 G7).
enum EditProfileBanner {
  /// The write failed for a reason that a retry can fix, in
  /// [EditProfileState.failure]. The banner offers Try again.
  retry,

  /// The server refused the write because the profile is disabled.
  profileDisabled,

  /// The API refused the token while the native session stayed active.
  apiAccess,

  /// The server refused the write with HTTP 400 and no field message.
  unknownError,
}

/// A field of the Edit profile form.
enum EditProfileField {
  /// The handle.
  handle,

  /// The display name.
  displayName,
}

/// A server profile that a `PATCH /api/profile/` returned, and its scope.
@immutable
final class EditProfileUpdate {
  /// Creates an update.
  const new(this.scope, this.profile);

  /// The player scope that sent the write.
  final PlayerScope scope;

  /// The profile after the write.
  final PlayerProfile profile;
}

/// What the Edit profile screen shows. It lives in memory only.
@immutable
final class EditProfileState {
  /// Creates a state.
  const new({
    this.saving = false,
    this.banner,
    this.failure,
    this.handleError,
    this.displayNameError,
    this.update,
  });

  /// Whether a save request is running.
  final bool saving;

  /// The banner at the top of the form, or null.
  final EditProfileBanner? banner;

  /// The failure for [EditProfileBanner.retry].
  final ApiFailure? failure;

  /// The server message for the handle field, or null.
  final String? handleError;

  /// The server message for the display name field, or null.
  final String? displayNameError;

  /// The result of a successful save, or null. The view reports it once.
  final EditProfileUpdate? update;
}

/// Owns `PATCH /api/profile/` writes for the Edit profile screen (#570).
/// A new player scope rebuilds it and clears its state.
final class EditProfileController extends Notifier<EditProfileState> {
  /// Repeats the write that failed with [EditProfileBanner.retry].
  void Function()? _retry;

  @override
  EditProfileState build() {
    ref.watch(playerScopeProvider);
    _retry = null;
    return const EditProfileState();
  }

  /// Sends a partial profile update with only the supplied fields.
  Future<void> submit({String? handle, String? displayName}) async {
    if (state.saving || (handle == null && displayName == null)) {
      return;
    }
    final scope = ref.read(playerScopeProvider);
    _retry = null;
    state = const EditProfileState(saving: true);
    try {
      final profile = await ref
          .read(playerProfileRepositoryProvider)
          .patch(
            handle: handle,
            displayName: displayName,
            cancellation: scope.cancellation,
          );
      if (ref.mounted && scope.isActive) {
        state = EditProfileState(update: EditProfileUpdate(scope, profile));
      }
    } on ApiFailure catch (failure) {
      await _fail(
        scope,
        failure,
        retry: () => submit(handle: handle, displayName: displayName),
      );
    }
  }

  /// Resends the failed write.
  void retry() {
    final retry = _retry;
    if (!state.saving && retry != null) {
      retry();
    }
  }

  /// Clears the server message for [field] and invalidates any captured retry
  /// after the player edits the form, so Try again cannot replay stale values.
  void onFieldEdited(EditProfileField field) {
    final hadRetry = _retry != null;
    _retry = null;
    final current = state;
    final clearField = switch (field) {
      EditProfileField.handle => current.handleError != null,
      EditProfileField.displayName => current.displayNameError != null,
    };
    final clearRetryBanner = current.banner == EditProfileBanner.retry;
    if (!clearField && !clearRetryBanner && !hadRetry) {
      return;
    }
    state = EditProfileState(
      saving: current.saving,
      banner: clearRetryBanner ? null : current.banner,
      failure: clearRetryBanner ? null : current.failure,
      handleError: field == EditProfileField.handle
          ? null
          : current.handleError,
      displayNameError: field == EditProfileField.displayName
          ? null
          : current.displayNameError,
      update: current.update,
    );
  }

  Future<void> _fail(
    PlayerScope scope,
    ApiFailure failure, {
    required void Function() retry,
  }) async {
    if (!ref.mounted || !scope.isActive) {
      return;
    }
    final EditProfileState next;
    switch (failure) {
      case ApiCancelledFailure():
        next = const EditProfileState();
      case ApiValidationFailure(:final fieldErrors):
        final handle = _first(fieldErrors["handle"]);
        final displayName = _first(fieldErrors["display_name"]);
        next = EditProfileState(
          handleError: handle,
          displayNameError: displayName,
          banner: handle == null && displayName == null
              ? EditProfileBanner.unknownError
              : null,
        );
      case ApiPermissionFailure():
        next = const EditProfileState(
          banner: EditProfileBanner.profileDisabled,
        );
      case ApiUnauthenticatedFailure():
        final session = ref.read(authSessionProvider);
        await session.recheckSession();
        // The session check can end the session, which closes the scope.
        if (!ref.mounted || !scope.isActive) {
          return;
        }
        next = EditProfileState(
          banner: session.state is AuthSignedIn
              ? EditProfileBanner.apiAccess
              : null,
        );
      case ApiFailure():
        _retry = retry;
        next = EditProfileState(
          banner: EditProfileBanner.retry,
          failure: failure,
        );
    }
    state = next;
  }

  static String? _first(List<String>? messages) =>
      messages == null || messages.isEmpty ? null : messages.first;
}

/// The form state. It ends when the screen leaves or the player scope changes.
final NotifierProvider<EditProfileController, EditProfileState>
editProfileControllerProvider =
    NotifierProvider.autoDispose<EditProfileController, EditProfileState>(
      EditProfileController.new,
    );
