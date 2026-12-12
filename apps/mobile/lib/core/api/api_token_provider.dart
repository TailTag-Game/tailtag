/// Supplies the bearer token for authenticated requests.
///
/// This is TailTag's own seam so the transport never imports an auth SDK.
abstract interface class ApiTokenProvider {
  /// The current token, or null when there is no session.
  ///
  /// With null, the transport sends the request with no `Authorization`
  /// header, as a public read needs. When a session exists but no token can
  /// be had, this throws an `ApiFailure` instead. The transport then sends
  /// nothing and the call fails with that failure (#540).
  Future<String?> token();
}
