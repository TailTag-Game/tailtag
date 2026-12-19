import "package:tailtag_mobile/core/ui/generic_error.dart";
import "package:tailtag_mobile/features/terms/terms_acceptance_controller.dart";

/// The text of the terms of use acceptance screen (#567).
abstract final class TermsStrings {
  /// The screen title.
  static const title = "Terms of use";

  /// The explanation above the link.
  static const body =
      "Before you continue, read the TailTag terms of use and accept them.";

  /// The accept action.
  static const accept = "Accept";

  /// The sign-out action.
  static const signOut = "Sign out";

  /// The banner when the server has newer terms than this build.
  static const outdated = "Update TailTag to accept the latest terms of use.";

  /// The banner when the API refuses the token of an active session.
  static const apiAccess =
      "TailTag could not confirm your account. Try again, or sign out.";

  /// The text of [banner].
  static String bannerText(TermsBanner banner) => switch (banner) {
    TermsBanner.noConnection => GenericError.noConnection.message,
    TermsBanner.timeout => GenericError.timeout.message,
    TermsBanner.unknownError => GenericError.unknown.message,
    TermsBanner.outdated => outdated,
    TermsBanner.apiAccess => apiAccess,
  };
}
