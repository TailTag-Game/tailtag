import "dart:math" as math;

import "package:material_ui/material_ui.dart";
import "package:tailtag_mobile/core/fursuits/photo_source.dart";

/// The visual mask shown over the 1:1 crop frame (#569 G2).
enum PhotoCropShape {
  /// A circular mask for the player profile photo.
  circle,

  /// A rounded-square mask matching `AvatarSize.photo` for suit photos.
  roundedSquare,
}

/// The smallest cropped side, in source pixels, allowed when zooming in on a
/// source image that is at least this large (#569 G7).
const int minCroppedPhotoSide = 160;

/// The maximum zoom relative to cover fit (#569 G7).
const double maxCropZoomFactor = 4;

/// The zoom multiplier applied by the Zoom in and Zoom out buttons.
const double cropZoomStep = 1.25;

/// The fraction of the crop frame moved by each accessible pan action.
const double cropPanStepFraction = 0.15;

/// The pixel crop region and final square output size for a photo crop.
@immutable
final class PhotoCropTarget {
  /// Creates a crop target.
  const new({required this.sourceRect, required this.outputSide});

  /// The 1:1 crop rectangle in source image pixels.
  final Rect sourceRect;

  /// The square output side in pixels, never larger than [maxPhotoSide] and
  /// never upscaled beyond the cropped source pixels.
  final int outputSide;
}

/// Pure coordinate math mapping an `InteractiveViewer` matrix over a square
/// viewport of [frameSize] to source pixels of an [imageWidth] by
/// [imageHeight] photo (#569).
@immutable
final class CropGeometry {
  /// Creates geometry for an image of [imageWidth] by [imageHeight] inside a
  /// square frame of [frameSize] logical pixels.
  const new({
    required this.imageWidth,
    required this.imageHeight,
    required this.frameSize,
  }) : assert(imageWidth > 0, "imageWidth must be positive"),
       assert(imageHeight > 0, "imageHeight must be positive"),
       assert(frameSize > 0, "frameSize must be positive");

  /// Source image width in pixels.
  final int imageWidth;

  /// Source image height in pixels.
  final int imageHeight;

  /// Square viewport side length in logical pixels.
  final double frameSize;

  /// Shorter side of the source image in pixels.
  int get shorterSide => math.min(imageWidth, imageHeight);

  /// Scale factor that fits [shorterSide] to [frameSize] (cover fit).
  double get coverScale => frameSize / shorterSide;

  /// Unzoomed image width inside the viewport at cover fit (scale 1.0).
  double get baseWidth => imageWidth * coverScale;

  /// Unzoomed image height inside the viewport at cover fit (scale 1.0).
  double get baseHeight => imageHeight * coverScale;

  /// Maximum zoom relative to cover fit (#569 G7).
  ///
  /// Capped at [maxCropZoomFactor], and further capped so the cropped side
  /// stays at least [minCroppedPhotoSide] when the source image is at least
  /// [minCroppedPhotoSide] pixels on its shorter side.
  double get maxZoom {
    if (shorterSide >= minCroppedPhotoSide) {
      return (shorterSide / minCroppedPhotoSide).clamp(1.0, maxCropZoomFactor);
    }
    return maxCropZoomFactor;
  }

  /// Centered cover-fit transform (scale 1.0).
  Matrix4 initialMatrix() => _matrix(
    scale: 1,
    tx: (frameSize - baseWidth) / 2,
    ty: (frameSize - baseHeight) / 2,
  );

  /// Returns [matrix] clamped to `[1.0, maxZoom]` and image edges.
  Matrix4 clampMatrix(Matrix4 matrix) {
    final scale = matrix.getMaxScaleOnAxis();
    return _matrix(
      scale: scale,
      tx: matrix.storage[12],
      ty: matrix.storage[13],
    );
  }

  /// Scales [current] by [factor] around the center of the crop frame and
  /// clamps the result to valid zoom and pan bounds.
  Matrix4 zoomBy(Matrix4 current, double factor) {
    final clamped = clampMatrix(current);
    final currentScale = clamped.getMaxScaleOnAxis();
    final nextScale = (currentScale * factor).clamp(1.0, maxZoom);
    final centerX = (frameSize / 2 - clamped.storage[12]) / currentScale;
    final centerY = (frameSize / 2 - clamped.storage[13]) / currentScale;
    return _matrix(
      scale: nextScale,
      tx: frameSize / 2 - nextScale * centerX,
      ty: frameSize / 2 - nextScale * centerY,
    );
  }

  /// Shifts [current] by ([dx], [dy]) logical pixels and clamps to image edges.
  Matrix4 panBy(Matrix4 current, {required double dx, required double dy}) {
    final clamped = clampMatrix(current);
    return _matrix(
      scale: clamped.getMaxScaleOnAxis(),
      tx: clamped.storage[12] + dx,
      ty: clamped.storage[13] + dy,
    );
  }

  /// Preserves the source center and zoom from [previous] when [frameSize]
  /// changes (for example on device rotation).
  Matrix4 remapFrom(CropGeometry previous, Matrix4 previousMatrix) {
    final clamped = previous.clampMatrix(previousMatrix);
    final scale = clamped.getMaxScaleOnAxis().clamp(1.0, maxZoom);
    final srcCenterX =
        ((previous.frameSize / 2 - clamped.storage[12]) / scale) /
        previous.coverScale;
    final srcCenterY =
        ((previous.frameSize / 2 - clamped.storage[13]) / scale) /
        previous.coverScale;
    return _matrix(
      scale: scale,
      tx: frameSize / 2 - scale * (srcCenterX * coverScale),
      ty: frameSize / 2 - scale * (srcCenterY * coverScale),
    );
  }

  /// Whether [matrix] matches the centered cover-fit initial state.
  bool isInitial(Matrix4 matrix) {
    final init = initialMatrix();
    final scale = matrix.getMaxScaleOnAxis();
    return (scale - 1.0).abs() <= 1e-3 &&
        (matrix.storage[12] - init.storage[12]).abs() <= 0.5 &&
        (matrix.storage[13] - init.storage[13]).abs() <= 0.5;
  }

  /// Whether [matrix] can zoom in further.
  bool canZoomIn(Matrix4 matrix) => matrix.getMaxScaleOnAxis() < maxZoom - 1e-3;

  /// Whether [matrix] can zoom out further.
  bool canZoomOut(Matrix4 matrix) => matrix.getMaxScaleOnAxis() > 1.0 + 1e-3;

  /// Computes the source crop rectangle and final square output size for
  /// [matrix], capping the side at [maxOutputSide] without upscaling.
  PhotoCropTarget cropTarget(Matrix4 matrix, {int? maxOutputSide}) {
    final cap = maxOutputSide ?? maxPhotoSide.round();
    final clamped = clampMatrix(matrix);
    final scale = clamped.getMaxScaleOnAxis();
    final tx = clamped.storage[12];
    final ty = clamped.storage[13];
    final rawSide = (shorterSide / scale).clamp(1.0, shorterSide.toDouble());
    final maxLeft = math.max(0, imageWidth - rawSide);
    final maxTop = math.max(0, imageHeight - rawSide);
    final left = ((-tx / scale) / coverScale).clamp(0, maxLeft).toDouble();
    final top = ((-ty / scale) / coverScale).clamp(0, maxTop).toDouble();
    // Floor with a tiny epsilon for IEEE-754 division noise so exact integers
    // like 200 / 1.25 stay 160 while fractional sides like 800.8 never upscale.
    final outputSide = math.min(cap, (rawSide + 1e-9).floor()).clamp(1, cap);
    return PhotoCropTarget(
      sourceRect: Rect.fromLTWH(left, top, rawSide, rawSide),
      outputSide: outputSide,
    );
  }

  Matrix4 _matrix({
    required double scale,
    required double tx,
    required double ty,
  }) {
    final clampedScale = scale.clamp(1.0, maxZoom);
    final minTx = math.min<double>(0, frameSize - clampedScale * baseWidth);
    final minTy = math.min<double>(0, frameSize - clampedScale * baseHeight);
    final clampedTx = tx.clamp(minTx, 0).toDouble();
    final clampedTy = ty.clamp(minTy, 0).toDouble();
    return Matrix4.diagonal3Values(clampedScale, clampedScale, 1)
      ..setTranslationRaw(clampedTx, clampedTy, 0);
  }
}

/// Normalizes [originalName] to a `.jpg` filename for a JPEG-encoded crop.
String croppedPhotoName(String originalName) {
  final trimmed = originalName.trim();
  if (trimmed.isEmpty) {
    return "photo.jpg";
  }
  final dot = trimmed.lastIndexOf(".");
  if (dot <= 0) {
    return "$trimmed.jpg";
  }
  return "${trimmed.substring(0, dot)}.jpg";
}
