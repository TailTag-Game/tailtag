import "package:material_ui/material_ui.dart";
import "package:tailtag_mobile/core/fursuits/fursuit.dart";
import "package:tailtag_mobile/core/fursuits/photo_crop_math.dart";
import "package:tailtag_mobile/core/fursuits/photo_cropper.dart";
import "package:tailtag_mobile/core/fursuits/photo_source.dart";
import "package:tailtag_mobile/core/fursuits/photo_strings.dart";
import "package:tailtag_mobile/core/ui/tokens.dart";
import "package:tailtag_mobile/core/ui/widgets/focus_ring.dart";

/// What the photo choice produced.
sealed class PhotoPickOutcome {
  const new();
}

/// The player picked [photo].
final class PhotoPicked extends PhotoPickOutcome {
  /// Creates the outcome.
  const new(this.photo);

  /// The picked photo.
  final PickedPhoto photo;
}

/// The player closed the sheet or the picker.
final class PhotoPickCancelled extends PhotoPickOutcome {
  /// Creates the outcome.
  const new();
}

/// The device refused access, or the picker failed. [message] says why.
final class PhotoPickProblem extends PhotoPickOutcome {
  /// Creates the outcome.
  const new(this.message);

  /// The text to show.
  final String message;
}

/// Shows the photo choice sheet, the device picker, and the in-app crop step.
///
/// Suit photos and the player avatar share it (#560, #569). The device picker
/// caps large photos at 4096 px and quality 95 so iPhone HEIC photos arrive as
/// JPEG with bounded RAM. The crop step crops to [shape], caps the cropped
/// side at 2048 px, and encodes JPEG quality 85 with no metadata.
Future<PhotoPickOutcome> pickPhoto(
  BuildContext context,
  PhotoSource source, {
  required PhotoCropper cropper,
  required PhotoCropShape shape,
}) async {
  final origin = await showModalBottomSheet<PhotoOrigin>(
    context: context,
    showDragHandle: true,
    useSafeArea: true,
    builder: (context) => const _PhotoChoiceSheet(),
  );
  if (origin == null) {
    return const PhotoPickCancelled();
  }
  final PickedPhoto? picked;
  try {
    picked = await source.pick(origin);
  } on PhotoAccessDenied catch (denied) {
    return PhotoPickProblem(switch (denied.origin) {
      PhotoOrigin.camera => PhotoStrings.cameraDenied,
      PhotoOrigin.library => PhotoStrings.libraryDenied,
    });
  } on PhotoPickFailed {
    return const PhotoPickProblem(PhotoStrings.pickFailed);
  }
  if (picked == null || !context.mounted) {
    return const PhotoPickCancelled();
  }
  final cropped = await cropper.crop(context, picked, shape: shape);
  return switch (cropped) {
    PhotoCropped(:final photo) => PhotoPicked(photo),
    PhotoCropCancelled() => const PhotoPickCancelled(),
    PhotoCropFailed() => const PhotoPickProblem(PhotoStrings.pickFailed),
  };
}

class _PhotoChoiceSheet extends StatelessWidget {
  const new();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        TokenSpacing.sm,
        0,
        TokenSpacing.sm,
        TokenSpacing.lg,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          FocusRing(
            child: ListTile(
              key: const Key("photo-choose"),
              leading: const Icon(Icons.photo_library_outlined),
              title: const Text(PhotoStrings.choosePhoto),
              onTap: () => Navigator.of(context).pop(PhotoOrigin.library),
            ),
          ),
          FocusRing(
            child: ListTile(
              key: const Key("photo-take"),
              leading: const Icon(Icons.photo_camera_outlined),
              title: const Text(PhotoStrings.takePhoto),
              onTap: () => Navigator.of(context).pop(PhotoOrigin.camera),
            ),
          ),
        ],
      ),
    );
  }
}
