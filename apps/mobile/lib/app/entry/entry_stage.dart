import "package:tailtag_mobile/core/api/api_failure.dart";
import "package:tailtag_mobile/core/auth/auth_failure.dart";
import "package:tailtag_mobile/core/conventions/convention.dart";
import "package:tailtag_mobile/core/session/player_profile.dart";

/// Where the player stands on the way into TailTag.
///
/// The entry coordinator derives the stage from the auth state, the
/// bootstrap, and sign-out. Each stage has its own route. Only
/// [EntryConventionPicker] and [EntryConventionHome] show participation
/// content.
sealed class EntryStage {
  /// Creates a stage.
  const new();
}

/// The native SDK is loading the session.
final class EntryRestoring extends EntryStage {
  /// Creates the stage.
  const new() : super();

  @override
  String toString() => "EntryRestoring";
}

/// The native SDK failed to start or lost its state stream.
final class EntryAuthRecovery extends EntryStage {
  /// Creates the stage for [failure].
  const new(this.failure) : super();

  /// Why authentication failed.
  final AuthFailure failure;

  /// Whether a retry can help. An unsupported platform cannot recover.
  bool get canRetry => failure is! AuthUnsupportedFailure;

  @override
  String toString() => "EntryAuthRecovery(${failure.name})";
}

/// No session is active.
final class EntrySignedOut extends EntryStage {
  /// Creates the stage.
  const new({this.accountDeleted = false}) : super();

  /// Whether the app signed the player out because the server says that the
  /// account was deleted (#559).
  final bool accountDeleted;

  @override
  String toString() => "EntrySignedOut";
}

/// Sign-out is running. Protected content is already hidden.
final class EntrySigningOut extends EntryStage {
  /// Creates the stage.
  const new() : super();

  @override
  String toString() => "EntrySigningOut";
}

/// Sign-out failed, and the native session is still active.
final class EntrySignOutFailed extends EntryStage {
  /// Creates the stage.
  const new() : super();

  @override
  String toString() => "EntrySignOutFailed";
}

/// A session is active, and the app is reading the TailTag identity and
/// profile.
final class EntryIdentityLoading extends EntryStage {
  /// Creates the stage.
  const new() : super();

  @override
  String toString() => "EntryIdentityLoading";
}

/// The identity read or the profile read failed.
final class EntryIdentityFailed extends EntryStage {
  /// Creates the stage. A null [failure] means that the API refused the
  /// token while the native session stayed active.
  const new({this.failure}) : super();

  /// The read failure, or null for an API-access failure.
  final ApiFailure? failure;

  /// Whether the API refused the token of an active native session.
  bool get isApiAccess => failure == null;

  @override
  String toString() =>
      "EntryIdentityFailed(${failure?.category.name ?? "apiAccess"})";
}

/// The signed-in player is on the sign-in methods screen (#571).
///
/// It needs an active session but no profile and no convention. It shows no
/// protected product content, and no bootstrap result changes it. Only
/// closing it, the passkey screen, sign-out, or a session end leaves it.
final class EntrySignInMethods extends EntryStage {
  /// Creates the stage.
  const new() : super();

  @override
  String toString() => "EntrySignInMethods";
}

/// The signed-in player is on the passkey screen.
///
/// It opens from [EntrySignInMethods], has the same rules, and closes to it.
final class EntryPasskeys extends EntryStage {
  /// Creates the stage.
  const new() : super();

  @override
  String toString() => "EntryPasskeys";
}

/// The signed-in player is on the account deletion screen (#555).
///
/// Like [EntrySignInMethods], it needs an active session but no profile and no
/// convention, and no bootstrap result changes it. Only closing it, a
/// finished deletion, sign-out, or a session end leaves it.
final class EntryAccountDeletion extends EntryStage {
  /// Creates the stage.
  const new() : super();

  @override
  String toString() => "EntryAccountDeletion";
}

/// The profile of an enabled player is incomplete.
final class EntryOnboarding extends EntryStage {
  /// Creates the stage.
  const new() : super();

  @override
  String toString() => "EntryOnboarding";
}

/// The onboarded player has not accepted the current terms of use (#567).
///
/// It blocks every other signed-in screen until the player accepts, signs
/// out, or opens the sign-in methods or account deletion screen.
final class EntryTermsAcceptance extends EntryStage {
  /// Creates the stage.
  const new() : super();

  @override
  String toString() => "EntryTermsAcceptance";
}

/// The server reports that the profile is disabled. It offers no onboarding
/// or participation write.
final class EntryAccountUnavailable extends EntryStage {
  /// Creates the stage.
  const new({this.apiAccess = false}) : super();

  /// Whether the API refused the token during a foreground reload while the
  /// native session stayed active.
  final bool apiAccess;

  @override
  String toString() => "EntryAccountUnavailable";
}

/// An eligible player chooses a convention. It opens only from the home.
final class EntryConventionPicker extends EntryStage {
  /// Creates the stage. [current] is the confirmed selection that the home
  /// showed, or null when the player has no selection.
  const new({this.current, this.profile}) : super();

  /// The confirmed selection, which stays until the server accepts another.
  final ConventionEnrollment? current;

  /// The player's profile from the last bootstrap read, or null.
  final PlayerProfile? profile;

  @override
  String toString() => "EntryConventionPicker";
}

/// The home with its sections, at the selected convention or with none (#653).
final class EntryConventionHome extends EntryStage {
  /// Creates the stage for [enrollment], or for no selection when it is null.
  const new(
    this.enrollment, {
    this.profile,
    this.refreshing = false,
    this.refreshFailure,
    this.apiAccess = false,
  }) : super();

  /// The selected enrollment, as the server last confirmed it, or null when
  /// the player has no selection.
  final ConventionEnrollment? enrollment;

  /// The player's profile from the last bootstrap or reload read, or null.
  final PlayerProfile? profile;

  /// Whether a silent reload is running.
  final bool refreshing;

  /// The failure of the last silent reload, or null.
  final ApiFailure? refreshFailure;

  /// Whether the API refused the token during the last silent reload while
  /// the native session stayed active.
  final bool apiAccess;

  @override
  String toString() => "EntryConventionHome";
}
