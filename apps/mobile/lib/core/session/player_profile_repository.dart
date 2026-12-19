import "package:tailtag_api/tailtag_api.dart";
import "package:tailtag_mobile/core/api/api_cancellation.dart";
import "package:tailtag_mobile/core/api/api_failure.dart";
import "package:tailtag_mobile/core/api/api_transport.dart";
import "package:tailtag_mobile/core/fursuits/fursuit.dart";
import "package:tailtag_mobile/core/session/player_profile.dart";
import "package:tonik_util/tonik_util.dart";

/// Reads and saves the signed-in player's profile at `/api/profile/`, and
/// replaces or removes the avatar at `/api/profile/avatar/`.
///
/// Wire types stay inside this class: callers get a [PlayerProfile] or an
/// [ApiFailure].
final class PlayerProfileRepository {
  /// Creates a repository over the shared [_transport].
  const new(this._transport);

  final ApiTransport _transport;

  /// Fetches the profile; throws an [ApiFailure] on any failure.
  Future<PlayerProfile> fetch({ApiCancellation? cancellation}) async {
    final response = await _transport.execute(
      operationId: "profileRetrieve",
      cancellation: cancellation,
      call: (token) => _transport.profile.profileRetrieve(cancellation: token),
    );
    return switch (response) {
      ProfileRetrieveResponse200(:final body) => _profile(
        handle: body.handle,
        displayName: body.displayName,
        avatarUrl: body.avatarUrl,
        onboardingComplete: body.onboardingComplete,
        isEnabled: body.isEnabled,
        handleChangeAvailableAt: body.handleChangeAvailableAt,
        termsAcceptanceRequired: body.termsAcceptanceRequired,
      ),
      // The transport throws for every non-2xx status before this point.
      ProfileRetrieveResponse() => throw const ApiUnexpectedFailure(),
    };
  }

  /// Sends both text fields exactly as given; throws an [ApiFailure] on any
  /// failure. The server owns normalization and every rule.
  ///
  /// A [termsVersion] accepts that terms of use version in the same save
  /// (#567).
  Future<PlayerProfile> save({
    required String handle,
    required String displayName,
    int? termsVersion,
    ApiCancellation? cancellation,
  }) async {
    final response = await _transport.execute(
      operationId: "profileUpdate",
      cancellation: cancellation,
      call: (token) => _transport.profile.profileUpdate(
        body: ApiProfilePutBodyRequestBodyJson(
          ProfilePut(
            handle: handle,
            displayName: displayName,
            termsVersion: termsVersion,
          ),
        ),
        cancellation: token,
      ),
    );
    return switch (response) {
      ProfileUpdateResponse200(:final body) => _profile(
        handle: body.handle,
        displayName: body.displayName,
        avatarUrl: body.avatarUrl,
        onboardingComplete: body.onboardingComplete,
        isEnabled: body.isEnabled,
        handleChangeAvailableAt: body.handleChangeAvailableAt,
        termsAcceptanceRequired: body.termsAcceptanceRequired,
      ),
      // The transport throws for every non-2xx status before this point.
      ProfileUpdateResponse() => throw const ApiUnexpectedFailure(),
    };
  }

  /// Partially updates an onboarded profile with only the supplied text
  /// fields; throws an [ApiFailure] on any failure (#570).
  Future<PlayerProfile> patch({
    String? handle,
    String? displayName,
    ApiCancellation? cancellation,
  }) async {
    final response = await _transport.execute(
      operationId: "profilePartialUpdate",
      cancellation: cancellation,
      call: (token) => _transport.profile.profilePartialUpdate(
        body: ApiProfilePatchBodyRequestBodyJson(
          PatchedProfilePatch(handle: handle, displayName: displayName),
        ),
        cancellation: token,
      ),
    );
    return switch (response) {
      ProfilePartialUpdateResponse200(:final body) => _profile(
        handle: body.handle,
        displayName: body.displayName,
        avatarUrl: body.avatarUrl,
        onboardingComplete: body.onboardingComplete,
        isEnabled: body.isEnabled,
        handleChangeAvailableAt: body.handleChangeAvailableAt,
        termsAcceptanceRequired: body.termsAcceptanceRequired,
      ),
      // The transport throws for every non-2xx status before this point.
      ProfilePartialUpdateResponse() => throw const ApiUnexpectedFailure(),
    };
  }

  /// Replaces the avatar with [photo] and returns the new profile; throws an
  /// [ApiFailure] on any failure. The server checks and normalizes the image.
  Future<PlayerProfile> replaceAvatar({
    required PickedPhoto photo,
    ApiCancellation? cancellation,
  }) async {
    final response = await _transport.execute(
      operationId: "profileAvatarUpdate",
      cancellation: cancellation,
      multipart: true,
      call: (token) => _transport.profile.profileAvatarUpdate(
        body: AvatarPut(
          avatar: TonikFileBytes(photo.bytes, fileName: photo.name),
        ),
        cancellation: token,
      ),
    );
    return switch (response) {
      ProfileAvatarUpdateResponse200(:final body) => _profile(
        handle: body.handle,
        displayName: body.displayName,
        avatarUrl: body.avatarUrl,
        onboardingComplete: body.onboardingComplete,
        isEnabled: body.isEnabled,
        handleChangeAvailableAt: body.handleChangeAvailableAt,
        termsAcceptanceRequired: body.termsAcceptanceRequired,
      ),
      // The transport throws for every non-2xx status before this point.
      ProfileAvatarUpdateResponse() => throw const ApiUnexpectedFailure(),
    };
  }

  /// Accepts terms of use [termsVersion] and returns the new profile; throws
  /// an [ApiFailure] on any failure (#567). A repeat changes nothing.
  Future<PlayerProfile> acceptTerms({
    required int termsVersion,
    ApiCancellation? cancellation,
  }) async {
    final response = await _transport.execute(
      operationId: "profileTermsCreate",
      cancellation: cancellation,
      call: (token) => _transport.profile.profileTermsCreate(
        body: ApiProfileTermsPostBodyRequestBodyJson(
          ProfileTerms(termsVersion: termsVersion),
        ),
        cancellation: token,
      ),
    );
    return switch (response) {
      ProfileTermsCreateResponse200(:final body) => _profile(
        handle: body.handle,
        displayName: body.displayName,
        avatarUrl: body.avatarUrl,
        onboardingComplete: body.onboardingComplete,
        isEnabled: body.isEnabled,
        handleChangeAvailableAt: body.handleChangeAvailableAt,
        termsAcceptanceRequired: body.termsAcceptanceRequired,
      ),
      // The transport throws for every non-2xx status before this point.
      ProfileTermsCreateResponse() => throw const ApiUnexpectedFailure(),
    };
  }

  /// Removes the avatar; throws an [ApiFailure] on any failure. The server
  /// answers 204 with no body.
  Future<void> removeAvatar({ApiCancellation? cancellation}) async {
    final response = await _transport.execute(
      operationId: "profileAvatarDestroy",
      cancellation: cancellation,
      call: (token) =>
          _transport.profile.profileAvatarDestroy(cancellation: token),
    );
    switch (response) {
      case ProfileAvatarDestroyResponse204():
        return;
      // The transport throws for every non-2xx status before this point.
      case ProfileAvatarDestroyResponse():
        throw const ApiUnexpectedFailure();
    }
  }

  /// The generated model makes the state flags optional. A response without
  /// them cannot select a route, so it fails closed.
  static PlayerProfile _profile({
    required String? handle,
    required String? displayName,
    required Uri? avatarUrl,
    required bool? onboardingComplete,
    required bool? isEnabled,
    required DateTime? handleChangeAvailableAt,
    required bool? termsAcceptanceRequired,
  }) {
    if (onboardingComplete == null ||
        isEnabled == null ||
        termsAcceptanceRequired == null) {
      throw const ApiUnexpectedFailure(statusCode: 200);
    }
    return PlayerProfile(
      handle: handle,
      displayName: displayName,
      avatarUrl: avatarUrl,
      onboardingComplete: onboardingComplete,
      isEnabled: isEnabled,
      handleChangeAvailableAt: handleChangeAvailableAt,
      termsAcceptanceRequired: termsAcceptanceRequired,
    );
  }
}
