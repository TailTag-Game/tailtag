/// The outcome of asking Apple to confirm an account deletion (#561).
///
/// Failures are thrown as `AuthFailure`.
sealed class AppleAuthorizationResult {
  /// Creates a result.
  const new();
}

/// Apple confirmed, and [code] lets the server revoke the Apple grant.
///
/// The code works once and for about five minutes. Send it only to the
/// TailTag API, and never log or store it.
final class AppleAuthorizationGranted extends AppleAuthorizationResult {
  /// Creates the result.
  const new(this.code) : super();

  /// The single-use authorization code.
  final String code;

  @override
  String toString() => "AppleAuthorizationGranted";
}

/// The player dismissed the Apple sheet.
final class AppleAuthorizationCancelled extends AppleAuthorizationResult {
  /// Creates the result.
  const new() : super();

  @override
  String toString() => "AppleAuthorizationCancelled";
}

/// The account has no verified Apple account, so no sheet appeared.
final class AppleAuthorizationNotLinked extends AppleAuthorizationResult {
  /// Creates the result.
  const new() : super();

  @override
  String toString() => "AppleAuthorizationNotLinked";
}
