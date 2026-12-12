/// The English text of the shared photo picker. Suit photos and the player
/// avatar use it (#560).
abstract final class PhotoStrings {
  /// The library choice of the photo sheet.
  static const choosePhoto = "Choose photo";

  /// The camera choice of the photo sheet.
  static const takePhoto = "Take photo";

  /// The message when the device refused camera access.
  static const cameraDenied =
      "TailTag cannot use the camera. Allow camera access in Settings, "
      "or choose a photo instead.";

  /// The message when the device refused photo library access.
  static const libraryDenied =
      "TailTag cannot open your photos. Allow photo access in Settings, "
      "or take a photo instead.";

  /// The message when the picker failed for another reason.
  static const pickFailed = "The photo could not be opened. Try another one.";
}
