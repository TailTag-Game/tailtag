/// The English text of the avatar control and the avatar screen (#560).
/// V0 is English only. The owner approves this copy in the pull request.
abstract final class AvatarStrings {
  /// The account sheet item and the avatar screen title.
  static const profilePhoto = "Profile photo";

  /// The onboarding button when the player has no photo yet.
  static const addPhoto = "Add photo";

  /// The onboarding button after a saved photo, and the Edit profile button
  /// that opens the avatar screen.
  static const changePhoto = "Change photo";

  /// The helper text under the onboarding control.
  static const onboardingHelper =
      "Optional. You can change it later from the account menu.";

  /// The avatar screen button that opens the photo sheet.
  static const choosePhoto = "Choose photo";

  /// The avatar screen button that removes the photo.
  static const removePhoto = "Remove photo";

  /// The title of the removal confirmation.
  static const removeTitle = "Remove your profile photo?";

  /// The body of the removal confirmation.
  static const removeBody =
      "TailTag deletes the photo. You can add a new one at any time.";

  /// The confirm button of the removal confirmation.
  static const removeConfirm = "Remove";

  /// The cancel button of the removal confirmation.
  static const cancel = "Cancel";

  /// The spoken label of the upload spinner.
  static const uploading = "Uploading photo";

  /// The snackbar after a saved photo.
  static const photoSaved = "Photo saved.";

  /// The snackbar after a removed photo.
  static const photoRemoved = "Photo removed.";

  /// The message after the server refused the photo with no message.
  static const photoRejected =
      "TailTag could not use this photo. Choose another one.";

  /// The text after the server's own message about a refused photo.
  static const chooseAnother = "Choose another photo.";

  /// The banner when the server refused the change because the profile is
  /// disabled.
  static const profileDisabled =
      "Your profile is disabled, so you cannot change your photo. Contact "
      "TailTag staff if this looks wrong.";

  /// The banner when the API refused the token while the native session
  /// stayed active.
  static const apiAccess =
      "TailTag could not confirm your account. Try again, or sign out and "
      "sign in again.";
}
