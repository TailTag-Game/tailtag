import "dart:isolate";
import "dart:typed_data";
import "dart:ui" as ui;

import "package:image/image.dart" as img;
import "package:material_ui/material_ui.dart";
import "package:tailtag_mobile/core/fursuits/fursuit.dart";
import "package:tailtag_mobile/core/fursuits/photo_crop_math.dart";
import "package:tailtag_mobile/core/fursuits/photo_crop_screen.dart";
import "package:tailtag_mobile/core/fursuits/photo_source.dart";

/// What the crop step produced (#569).
sealed class PhotoCropOutcome {
  const new();
}

/// The player confirmed the crop and produced [photo].
final class PhotoCropped extends PhotoCropOutcome {
  /// Creates the outcome.
  const new(this.photo);

  /// The cropped JPEG photo.
  final PickedPhoto photo;
}

/// The player canceled the crop.
final class PhotoCropCancelled extends PhotoCropOutcome {
  /// Creates the outcome.
  const new();
}

/// Decoding, cropping, or JPEG encoding failed.
final class PhotoCropFailed extends PhotoCropOutcome {
  /// Creates the outcome.
  const new();
}

/// The seam between `pickPhoto` and the crop screen.
abstract interface class PhotoCropper {
  /// Lets the player crop [photo] inside a frame of [shape].
  Future<PhotoCropOutcome> crop(
    BuildContext context,
    PickedPhoto photo, {
    required PhotoCropShape shape,
  });
}

/// [PhotoCropper] that pushes the in-app [PhotoCropScreen] (#569 G1).
final class InAppPhotoCropper implements PhotoCropper {
  /// Creates the cropper.
  const new();

  @override
  Future<PhotoCropOutcome> crop(
    BuildContext context,
    PickedPhoto photo, {
    required PhotoCropShape shape,
  }) async {
    final result = await Navigator.of(context, rootNavigator: true)
        .push<PhotoCropOutcome>(
          MaterialPageRoute<PhotoCropOutcome>(
            fullscreenDialog: true,
            builder: (context) => PhotoCropScreen(photo: photo, shape: shape),
          ),
        );
    return result ?? const PhotoCropCancelled();
  }
}

/// Crops [image] to [target] on a `dart:ui` canvas and encodes the RGBA pixels
/// as JPEG at [quality] in a background isolate (#569 G1, G3).
Future<PickedPhoto> renderCroppedJpeg({
  required ui.Image image,
  required PhotoCropTarget target,
  required String originalName,
  int quality = photoQuality,
}) async {
  final side = target.outputSide;
  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(recorder);
  final dstRect = Rect.fromLTWH(0, 0, side.toDouble(), side.toDouble());
  // Flatten transparent PNGs onto white before JPEG encoding.
  canvas
    ..drawRect(dstRect, ui.Paint()..color = const Color(0xFFFFFFFF))
    ..drawImageRect(
      image,
      target.sourceRect,
      dstRect,
      ui.Paint()..filterQuality = FilterQuality.high,
    );
  final picture = recorder.endRecording();
  ui.Image? cropped;
  ByteData? byteData;
  try {
    cropped = await picture.toImage(side, side);
    byteData = await cropped.toByteData();
  } finally {
    cropped?.dispose();
    picture.dispose();
  }
  if (byteData == null) {
    throw StateError("Failed to read cropped image pixels.");
  }
  final rgba = byteData.buffer.asUint8List(
    byteData.offsetInBytes,
    byteData.lengthInBytes,
  );
  // Transfer the raw RGBA buffer across isolates without copying up to 16 MiB
  // on the UI thread (#569 performance).
  final transferable = TransferableTypedData.fromList([rgba]);
  final jpeg = await Isolate.run(
    () => _encodeRgbaToJpeg(transferable, side, side, quality),
  );
  return PickedPhoto(bytes: jpeg, name: croppedPhotoName(originalName));
}

Uint8List _encodeRgbaToJpeg(
  TransferableTypedData transferable,
  int width,
  int height,
  int quality,
) {
  final rgba = transferable.materialize().asUint8List();
  final decoded = img.Image.fromBytes(
    width: width,
    height: height,
    bytes: rgba.buffer,
    bytesOffset: rgba.offsetInBytes,
    numChannels: 4,
    order: img.ChannelOrder.rgba,
  );
  return img.encodeJpg(decoded, quality: quality);
}
