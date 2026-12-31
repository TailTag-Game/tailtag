import "dart:math" as math;

import "package:material_ui/material_ui.dart";
import "package:tailtag_mobile/core/ui/tokens.dart";
import "package:tailtag_mobile/core/ui/widgets/tailtag_avatar.dart";

/// The large square photo of the one suit that a screen is about.
///
/// It fills the width of its parent, but it is never taller than [maxHeight],
/// so it fits on a phone in landscape (#638).
class SuitPhoto extends StatelessWidget {
  /// Creates the photo of the suit [name].
  const new({
    required this.name,
    required this.imageUrl,
    required this.maxHeight,
    this.caption,
    super.key,
  });

  /// The suit name for the placeholder, or empty for the paw icon.
  final String name;

  /// The photo URL from the API, or null.
  final String? imageUrl;

  /// The height of the space that shows the photo.
  final double maxHeight;

  /// An optional [PhotoCaption] over the lower part of the photo.
  final Widget? caption;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => Center(
      child: SizedBox.square(
        dimension: math.min(constraints.maxWidth, maxHeight),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(TokenRadius.large),
          child: Stack(
            fit: StackFit.expand,
            children: [
              TailTagAvatar(
                name: name,
                kind: AvatarKind.fursuit,
                imageUrl: imageUrl,
                size: AvatarSize.tile,
              ),
              if (caption case final caption?)
                Positioned(left: 0, right: 0, bottom: 0, child: caption),
            ],
          ),
        ),
      ),
    ),
  );
}

/// Text in [textColor] on a dark layer over a photo.
///
/// The whole area of the text has the full layer, so the text meets 4.5:1 on
/// a white photo too. Above the text, the layer fades out.
class PhotoCaption extends StatelessWidget {
  /// Creates the caption around [children], from top to bottom.
  const new({required this.children, super.key});

  /// The texts, each in [textColor].
  final List<Widget> children;

  /// The photo has no theme, so its text has the same color in both themes.
  static const Color textColor = Colors.white;

  /// The smallest photo that has a caption. It has room for a usual name of 50
  /// characters at a text scale of 1.3. See [fits] for a name of wide letters.
  static const double minPhotoSide = 240;

  /// Whether a caption with [texts] fits on a photo of [side].
  static bool fits(
    BuildContext context, {
    required double side,
    required List<Text> texts,
  }) {
    if (side < minPhotoSide) {
      return false;
    }
    var height =
        _fadeHeight + TokenSpacing.lg + TokenSpacing.xs * (texts.length - 1);
    for (final text in texts) {
      var style = DefaultTextStyle.of(context).style.merge(text.style);
      if (MediaQuery.boldTextOf(context)) {
        style = style.copyWith(fontWeight: FontWeight.bold);
      }
      final painter = TextPainter(
        text: TextSpan(text: text.data, style: style),
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
        locale: Localizations.maybeLocaleOf(context),
      )..layout(maxWidth: side - TokenSpacing.lg * 2);
      height += painter.height;
      painter.dispose();
    }
    return height <= side;
  }

  /// Black at 60% on a white photo gives white text 5.74:1.
  static const double _layerOpacity = 0.6;

  static const double _fadeHeight = TokenSpacing.xxl;

  @override
  Widget build(BuildContext context) => CustomPaint(
    painter: _FadedLayerPainter(
      color: Theme.of(context).colorScheme.scrim
          .withValues(alpha: _layerOpacity),
      fadeHeight: _fadeHeight,
    ),
    child: Padding(
      padding: const EdgeInsets.fromLTRB(
        TokenSpacing.lg,
        _fadeHeight,
        TokenSpacing.lg,
        TokenSpacing.lg,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: TokenSpacing.xs,
        children: children,
      ),
    ),
  );
}

/// Fills its area with [color], which fades in over the first [fadeHeight].
class _FadedLayerPainter extends CustomPainter {
  const new({required this.color, required this.fadeHeight});

  final Color color;
  final double fadeHeight;

  @override
  void paint(Canvas canvas, Size size) {
    final area = Offset.zero & size;
    canvas.drawRect(
      area,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [color.withValues(alpha: 0), color],
          stops: [0, fadeHeight / size.height],
        ).createShader(area),
    );
  }

  @override
  bool shouldRepaint(_FadedLayerPainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.fadeHeight != fadeHeight;
}
