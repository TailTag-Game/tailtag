import "package:tailtag_mobile/core/reports/report_models.dart";

/// The English text of the report menu and the report sheet (#567).
abstract final class ReportStrings {
  /// The menu item and the sheet title for a suit.
  static const reportSuit = "Report suit";

  /// The menu item and the sheet title for a player.
  static const reportPlayer = "Report player";

  /// The menu item and the sheet title for [target].
  static String reportTarget(ReportTarget target) => switch (target) {
    ReportTarget.suit => reportSuit,
    ReportTarget.player => reportPlayer,
  };

  /// The screen reader label of the menu item. [name] is the suit name or
  /// the player handle, as the row shows it.
  static String reportNamed(String name) => "Report $name";

  /// The screen reader label of the menu button.
  static String moreFor(String name) => "More actions for $name";

  /// The line above the reasons.
  static const prompt = "Pick the reason that fits best.";

  /// The label of [reason].
  static String reason(ReportReason reason) => switch (reason) {
    ReportReason.inappropriatePhoto => "Inappropriate photo",
    ReportReason.inappropriateName => "Inappropriate name",
    ReportReason.inappropriateBio => "Inappropriate bio",
    ReportReason.harassment => "Harassment",
    ReportReason.impersonation => "Impersonation",
    ReportReason.under18 => "May be under 18",
    ReportReason.other => "Other",
  };

  /// The label of the note field.
  static const noteLabel = "Add details (optional)";

  /// The send button.
  static const send = "Send report";

  /// The snackbar after a report arrived.
  static const thanks = "Thanks. We'll review this report.";

  /// The sheet text after a 429.
  static const limited = "You've sent a lot of reports. Try again later.";

  /// The sheet text after a 404.
  static const gone = "This is no longer available to report.";

  /// The sheet text after a 409.
  static const ownContent = "You can't report your own content.";
}
