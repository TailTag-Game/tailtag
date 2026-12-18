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

  /// The app bar title of the photo crop screen (#569).
  static const cropTitle = "Crop photo";

  /// The Cancel control label on the photo crop screen.
  static const cropCancel = "Cancel";

  /// The primary confirm button label on the photo crop screen.
  static const usePhoto = "Use photo";

  /// The Reset control label on the photo crop screen.
  static const resetCrop = "Reset";

  /// The Zoom out control label on the photo crop screen.
  static const zoomOut = "Zoom out";

  /// The Zoom in control label on the photo crop screen.
  static const zoomIn = "Zoom in";

  /// The screen-reader label for the profile photo crop frame.
  static const cropFrameProfileLabel = "Profile photo crop frame";

  /// The screen-reader label for the suit photo crop frame.
  static const cropFrameSuitLabel = "Suit photo crop frame";

  /// The screen-reader zoom value on the crop frame.
  static String cropZoomLevel(int percent) => "Zoom $percent%";

  /// Accessible pan action moving the photo up.
  static const moveUp = "Move up";

  /// Accessible pan action moving the photo down.
  static const moveDown = "Move down";

  /// Accessible pan action moving the photo left.
  static const moveLeft = "Move left";

  /// Accessible pan action moving the photo right.
  static const moveRight = "Move right";
}
