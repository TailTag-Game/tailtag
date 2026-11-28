import "package:tailtag_mobile/core/api/api_transport.dart";

/// Reads the public feature flags from `GET /api/feature-flags/`.
///
/// The read needs no sign-in. Wire types stay inside this class.
final class FeatureFlagsRepository {
  /// Creates a repository over the shared [_transport].
  const new(this._transport);

  final ApiTransport _transport;

  /// Whether the server shows passkey options; throws an `ApiFailure` on any
  /// failure, including a body without `passkeys_enabled`.
  Future<bool> fetchPasskeysEnabled() async {
    final body = await _transport.execute(
      operationId: "featureFlagsRetrieve",
      requiredKeys: const ["passkeys_enabled"],
      call: (token) =>
          _transport.featureFlags.featureFlagsRetrieve(cancellation: token),
    );
    return body.passkeysEnabled;
  }
}
