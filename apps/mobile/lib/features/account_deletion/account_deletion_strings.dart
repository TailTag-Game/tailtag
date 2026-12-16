/// The English text of the account deletion screen (#555). The owner
/// approves the final copy in the pull request review (AC34).
abstract final class AccountDeletionStrings {
  /// The screen title.
  static const title = "Delete account";

  /// The close action.
  static const close = "Close";

  /// The screen text.
  static const intro =
      "TailTag deletes your game data at once. Your sign-in account and "
      "photos can take about a day longer. You cannot undo this.";

  /// The list heading.
  static const deletesHeading = "TailTag deletes:";

  static const _deletesSignIn =
      "Your sign-in account, with your email address and your Google, Apple, "
      "and passkey sign-in.";

  static const _deletesOthers =
      "Catches, catch requests, and blocks that other players made of your "
      "suits.";

  /// What TailTag deletes, one item per row.
  static const List<String> deletes = [
    _deletesSignIn,
    "Your handle, display name, and profile picture.",
    "Your suits, their names and photos, and their tags.",
    "Your catches, catch requests, and blocks.",
    _deletesOthers,
  ];

  /// The note for players who use Sign in with Apple.
  static const appleNote =
      "If you signed in with Apple, you can also remove TailTag from your "
      "Apple Account afterwards. Apple explains how at:";

  /// Apple's page for removing an app from Sign in with Apple.
  static const appleUrl = "https://support.apple.com/en-us/102571";

  /// The delete action on the screen.
  static const delete = "Delete my account";

  /// The confirmation dialog title.
  static const confirmTitle = "Delete your account?";

  /// The confirmation dialog text.
  static const confirmBody =
      "TailTag deletes your account and all of the data above. You cannot "
      "undo this.";

  /// The dialog action that deletes the account.
  static const confirm = "Delete";

  /// The dialog action that keeps the account.
  static const cancel = "Cancel";

  /// The banner after a failure. A retry is safe and finishes the job.
  static const retry =
      "TailTag could not finish deleting your account. Try again.";

  /// The banner when operator records protect the account.
  static const blocked =
      "This account cannot be deleted in the app. Contact the TailTag owner "
      "to delete it.";
}
