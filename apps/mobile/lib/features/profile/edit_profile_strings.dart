/// The English text of the Edit profile screen (#570).
abstract final class EditProfileStrings {
  /// The screen title, and what the screen reader reads for the pencil in the
  /// account sheet.
  static const editProfile = "Edit profile";

  /// The save button label.
  static const save = "Save changes";

  /// The snackbar after a saved profile change.
  static const profileSaved = "Profile updated.";

  /// The handle helper text while a handle cooldown is active.
  static String handleCooldownHelper(String date) =>
      "You can change your handle again on $date.";

  /// The banner when the server refused the change because the profile is
  /// disabled.
  static const profileDisabled =
      "Your profile is disabled, so you cannot edit your profile. Contact "
      "TailTag staff if this looks wrong.";

  /// The banner when the API refused the token while the native session
  /// stayed active.
  static const apiAccess =
      "TailTag could not confirm your account. Try again, or sign out and "
      "sign in again.";
}
