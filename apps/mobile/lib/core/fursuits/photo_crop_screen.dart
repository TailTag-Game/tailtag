import "dart:async";
import "dart:math" as math;
import "dart:typed_data";
import "dart:ui" as ui;

import "package:flutter/semantics.dart";
import "package:material_ui/material_ui.dart";
import "package:tailtag_mobile/core/fursuits/fursuit.dart";
import "package:tailtag_mobile/core/fursuits/photo_crop_math.dart";
import "package:tailtag_mobile/core/fursuits/photo_cropper.dart";
import "package:tailtag_mobile/core/fursuits/photo_strings.dart";
import "package:tailtag_mobile/core/ui/tokens.dart";
import "package:tailtag_mobile/core/ui/ui_strings.dart";
import "package:tailtag_mobile/core/ui/widgets/tailtag_button.dart";

/// In-app Flutter crop screen for profile and suit photos (#569).
///
/// Lets the player pan and zoom the photo inside a 1:1 frame with a circular
/// or rounded-square mask, or adjust framing through accessible controls.
class PhotoCropScreen extends StatefulWidget {
  /// Creates the crop screen for [photo] and [shape].
  const new({required this.photo, required this.shape, super.key});

  /// The picked photo to crop.
  final PickedPhoto photo;

  /// The visual mask matching where the app renders the photo.
  final PhotoCropShape shape;

  @override
  State<PhotoCropScreen> createState() => _PhotoCropScreenState();
}

class _PhotoCropScreenState extends State<PhotoCropScreen> {
  TransformationController _controller = TransformationController();
  ui.Image? _image;
  CropGeometry? _geometry;
  int _viewerEpoch = 0;
  bool _cropping = false;
  bool _closed = false;

  @override
  void initState() {
    super.initState();
    // Defer decoding until after the first frame so synchronous failures (such
    // as empty bytes) never call Navigator.pop during mount/build (#569 AC9).
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        unawaited(_decodePhoto());
      }
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    _image?.dispose();
    super.dispose();
  }

  Future<void> _decodePhoto() async {
    ui.Codec? codec;
    try {
      final bytes = switch (widget.photo.bytes) {
        final Uint8List list => list,
        final list => Uint8List.fromList(list),
      };
      if (bytes.isEmpty) {
        _popOutcome(const PhotoCropFailed());
        return;
      }
      codec = await ui.instantiateImageCodec(bytes);
      final frame = await codec.getNextFrame();
      if (!mounted || _closed) {
        frame.image.dispose();
        return;
      }
      setState(() => _image = frame.image);
    } on Object {
      _popOutcome(const PhotoCropFailed());
    } finally {
      codec?.dispose();
    }
  }

  void _popOutcome(PhotoCropOutcome outcome) {
    if (_closed || !mounted) {
      return;
    }
    _closed = true;
    Navigator.of(context).pop(outcome);
  }

  void _cancel() {
    if (_cropping) {
      return;
    }
    _popOutcome(const PhotoCropCancelled());
  }

  void _syncGeometry(ui.Image image, double frameSize) {
    final previous = _geometry;
    if (previous != null &&
        previous.imageWidth == image.width &&
        previous.imageHeight == image.height &&
        (previous.frameSize - frameSize).abs() <= 0.5) {
      return;
    }
    final next = CropGeometry(
      imageWidth: image.width,
      imageHeight: image.height,
      frameSize: frameSize,
    );
    final nextMatrix = previous == null
        ? next.initialMatrix()
        : next.remapFrom(previous, _controller.value);
    _geometry = next;
    if (previous != null) {
      // Recreate InteractiveViewer state so any active fling inertia stops.
      _viewerEpoch++;
    }
    // Update the matrix in place so the first frame paints centered without
    // notifying ValueListenableBuilder during layout, then refresh the toolbar.
    _controller.value.setFrom(nextMatrix);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        setState(() {});
      }
    });
  }

  void _applyTransform(Matrix4 next) {
    // Swap to a fresh TransformationController and recreate InteractiveViewer
    // state so any outgoing pan/scale inertia tick writes only to the retired
    // controller before dispose() stops it.
    final previousController = _controller;
    final nextController = TransformationController(next);
    setState(() {
      _viewerEpoch++;
      _controller = nextController;
    });
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => previousController.dispose(),
    );
  }

  void _zoomBy(double factor) {
    final geometry = _geometry;
    if (geometry == null || _cropping) {
      return;
    }
    _applyTransform(geometry.zoomBy(_controller.value, factor));
  }

  void _reset() {
    final geometry = _geometry;
    if (geometry == null || _cropping) {
      return;
    }
    _applyTransform(geometry.initialMatrix());
  }

  void _nudge(int stepX, int stepY) {
    final geometry = _geometry;
    if (geometry == null || _cropping) {
      return;
    }
    final step = geometry.frameSize * cropPanStepFraction;
    _applyTransform(
      geometry.panBy(_controller.value, dx: stepX * step, dy: stepY * step),
    );
  }

  Future<void> _confirm() async {
    final image = _image;
    final geometry = _geometry;
    if (image == null || geometry == null || _cropping) {
      return;
    }
    setState(() => _cropping = true);
    try {
      final target = geometry.cropTarget(_controller.value);
      final cropped = await renderCroppedJpeg(
        image: image,
        target: target,
        originalName: widget.photo.name,
      );
      _popOutcome(PhotoCropped(cropped));
    } on Object {
      _popOutcome(const PhotoCropFailed());
    }
  }

  @override
  Widget build(BuildContext context) {
    final image = _image;
    final scheme = Theme.of(context).colorScheme;
    return PopScope(
      canPop: !_cropping,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) {
          _closed = true;
        }
      },
      child: Scaffold(
        appBar: AppBar(
          leading: IconButton(
            key: const Key("crop-cancel"),
            icon: const Icon(Icons.close),
            tooltip: PhotoStrings.cropCancel,
            onPressed: _cropping ? null : _cancel,
          ),
          title: const Text(
            PhotoStrings.cropTitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        body: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: ColoredBox(
                  color: scheme.surfaceDim,
                  child: image == null
                      ? const Center(
                          child: CircularProgressIndicator(
                            key: Key("crop-loading"),
                            semanticsLabel: UiStrings.loading,
                          ),
                        )
                      : _buildStage(context, image, scheme),
                ),
              ),
              _buildControls(context, image != null),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildStage(BuildContext context, ui.Image image, ColorScheme scheme) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final shortest = math.min(constraints.maxWidth, constraints.maxHeight);
        final padded = shortest - TokenSpacing.lg * 2;
        final frameSize = padded >= 80 ? padded : math.max<double>(1, shortest);
        _syncGeometry(image, frameSize);
        final geometry = _geometry!;
        return ClipRect(
          child: Stack(
            alignment: Alignment.center,
            children: [
              ValueListenableBuilder<Matrix4>(
                valueListenable: _controller,
                builder: (context, matrix, child) {
                  final zoomPercent = (matrix.getMaxScaleOnAxis() * 100)
                      .round();
                  return Semantics(
                    key: const Key("crop-frame"),
                    container: true,
                    label: switch (widget.shape) {
                      PhotoCropShape.circle =>
                        PhotoStrings.cropFrameProfileLabel,
                      PhotoCropShape.roundedSquare =>
                        PhotoStrings.cropFrameSuitLabel,
                    },
                    value: PhotoStrings.cropZoomLevel(zoomPercent),
                    customSemanticsActions: _cropping
                        ? null
                        : {
                            const CustomSemanticsAction(
                              label: PhotoStrings.moveUp,
                            ): () =>
                                _nudge(0, -1),
                            const CustomSemanticsAction(
                              label: PhotoStrings.moveDown,
                            ): () =>
                                _nudge(0, 1),
                            const CustomSemanticsAction(
                              label: PhotoStrings.moveLeft,
                            ): () =>
                                _nudge(-1, 0),
                            const CustomSemanticsAction(
                              label: PhotoStrings.moveRight,
                            ): () =>
                                _nudge(1, 0),
                          },
                    child: child,
                  );
                },
                child: SizedBox.square(
                  key: const Key("crop-viewer"),
                  dimension: frameSize,
                  child: InteractiveViewer(
                    key: ValueKey<int>(_viewerEpoch),
                    transformationController: _controller,
                    constrained: false,
                    clipBehavior: Clip.none,
                    minScale: 1,
                    maxScale: geometry.maxZoom,
                    panEnabled: !_cropping,
                    scaleEnabled: !_cropping,
                    child: SizedBox(
                      width: geometry.baseWidth,
                      height: geometry.baseHeight,
                      child: ExcludeSemantics(
                        child: RawImage(image: image, fit: BoxFit.fill),
                      ),
                    ),
                  ),
                ),
              ),
              Positioned.fill(
                child: IgnorePointer(
                  child: CustomPaint(
                    key: const Key("crop-mask"),
                    painter: _CropMaskPainter(
                      frameSize: frameSize,
                      shape: widget.shape,
                      scrimColor: scheme.scrim.withValues(alpha: 0.6),
                      borderColor: TokenColors.onPrimary,
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildControls(BuildContext context, bool ready) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        TokenSpacing.lg,
        TokenSpacing.md,
        TokenSpacing.lg,
        TokenSpacing.lg,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: TokenSpacing.md,
        children: [
          ValueListenableBuilder<Matrix4>(
            valueListenable: _controller,
            builder: (context, matrix, _) {
              final geometry = _geometry;
              final active = ready && geometry != null && !_cropping;
              return Row(
                mainAxisAlignment: MainAxisAlignment.center,
                spacing: TokenSpacing.md,
                children: [
                  IconButton(
                    key: const Key("crop-zoom-out"),
                    icon: const Icon(Icons.zoom_out),
                    tooltip: PhotoStrings.zoomOut,
                    constraints: const BoxConstraints(
                      minWidth: TokenSize.minTarget,
                      minHeight: TokenSize.minTarget,
                    ),
                    onPressed: active && geometry.canZoomOut(matrix)
                        ? () => _zoomBy(1 / cropZoomStep)
                        : null,
                  ),
                  IconButton(
                    key: const Key("crop-reset"),
                    icon: const Icon(Icons.refresh),
                    tooltip: PhotoStrings.resetCrop,
                    constraints: const BoxConstraints(
                      minWidth: TokenSize.minTarget,
                      minHeight: TokenSize.minTarget,
                    ),
                    onPressed: active && !geometry.isInitial(matrix)
                        ? _reset
                        : null,
                  ),
                  IconButton(
                    key: const Key("crop-zoom-in"),
                    icon: const Icon(Icons.zoom_in),
                    tooltip: PhotoStrings.zoomIn,
                    constraints: const BoxConstraints(
                      minWidth: TokenSize.minTarget,
                      minHeight: TokenSize.minTarget,
                    ),
                    onPressed: active && geometry.canZoomIn(matrix)
                        ? () => _zoomBy(cropZoomStep)
                        : null,
                  ),
                ],
              );
            },
          ),
          TailTagButton(
            key: const Key("crop-confirm"),
            label: PhotoStrings.usePhoto,
            loading: _cropping,
            onPressed: ready && !_cropping ? () => unawaited(_confirm()) : null,
          ),
        ],
      ),
    );
  }
}

class _CropMaskPainter extends CustomPainter {
  const new({
    required this.frameSize,
    required this.shape,
    required this.scrimColor,
    required this.borderColor,
  });

  final double frameSize;
  final PhotoCropShape shape;
  final Color scrimColor;
  final Color borderColor;

  @override
  void paint(Canvas canvas, Size size) {
    final frameRect = Rect.fromCenter(
      center: size.center(Offset.zero),
      width: frameSize,
      height: frameSize,
    );
    final hole = Path();
    switch (shape) {
      case PhotoCropShape.circle:
        hole.addOval(frameRect);
      case PhotoCropShape.roundedSquare:
        hole.addRRect(
          RRect.fromRectAndRadius(
            frameRect,
            const Radius.circular(TokenRadius.small),
          ),
        );
    }
    final overlay = Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(Offset.zero & size)
      ..addPath(hole, Offset.zero);
    canvas
      ..drawPath(overlay, Paint()..color = scrimColor)
      ..drawPath(
        hole,
        Paint()
          ..color = borderColor
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2,
      );
  }

  @override
  bool shouldRepaint(_CropMaskPainter oldDelegate) =>
      oldDelegate.frameSize != frameSize ||
      oldDelegate.shape != shape ||
      oldDelegate.scrimColor != scrimColor ||
      oldDelegate.borderColor != borderColor;
}
