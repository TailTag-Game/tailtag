import "dart:math" as math;

import "package:material_ui/material_ui.dart";
import "package:tailtag_mobile/core/ui/reduced_motion.dart";
import "package:tailtag_mobile/core/ui/tokens.dart";

/// The suit photo and the badge of a new catch, with the animation of #577.
///
/// The photo rises into place, a ring draws around it, and the badge pops in.
/// With [burst], paw prints fly out from the photo. The layout and the
/// semantics are complete in the first frame, so the animation delays
/// nothing. With reduced motion, only the end state shows.
class CatchCelebration extends StatefulWidget {
  /// Creates the animated [photo] and [badge].
  const new({
    required this.photo,
    required this.badge,
    required this.burst,
    super.key,
  });

  /// The round photo of the suit.
  final Widget photo;

  /// The status badge below the photo.
  final Widget badge;

  /// Whether paw prints show, for a catch that needs no approval.
  final bool burst;

  @override
  State<CatchCelebration> createState() => _CatchCelebrationState();
}

class _CatchCelebrationState extends State<CatchCelebration>
    with SingleTickerProviderStateMixin {
  static const _mainTime = 600;
  static const _burstTime = 900;

  /// How far the photo rises.
  static const double _rise = TokenSpacing.xxxl;

  /// How far a paw print flies from the edge of the photo.
  static const double _pawDistance = TokenSpacing.xxxl;
  static const _pawCount = 8;

  late final int _total = widget.burst ? _burstTime : _mainTime;
  late final AnimationController _time = AnimationController(
    vsync: this,
    duration: Duration(milliseconds: _total),
  );
  bool _started = false;

  /// How far the part of the animation between two times in milliseconds is.
  double _part(int from, int to, Curve curve) =>
      Interval(from / _total, to / _total, curve: curve).transform(_time.value);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (reducedMotionOf(context)) {
      _time.value = 1;
    } else if (!_started) {
      _time.forward();
    }
    _started = true;
  }

  @override
  void dispose() {
    _time.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.primary;
    return AnimatedBuilder(
      animation: _time,
      builder: (context, _) {
        final photo = _part(0, 300, Easing.standard);
        final ring = _part(150, 500, Easing.standard);
        final badge = _part(350, 600, Curves.easeOutBack);
        return Column(
          mainAxisSize: MainAxisSize.min,
          spacing: TokenSpacing.md,
          children: [
            Stack(
              alignment: Alignment.center,
              clipBehavior: Clip.none,
              children: [
                if (widget.burst && _time.isAnimating)
                  Positioned.fill(
                    key: const Key("catch-paws"),
                    child: ExcludeSemantics(child: _burst(color)),
                  ),
                Transform.translate(
                  offset: Offset(0, _rise * (1 - photo)),
                  child: CustomPaint(
                    key: const Key("catch-ring"),
                    foregroundPainter: _RingPainter(
                      color: color,
                      progress: ring,
                    ),
                    child: widget.photo,
                  ),
                ),
              ],
            ),
            // The badge stays in the semantics from the first frame.
            Opacity(
              opacity: badge.clamp(0, 1),
              alwaysIncludeSemantics: true,
              child: Transform.scale(
                scale: 0.5 + 0.5 * badge,
                child: widget.badge,
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _burst(Color color) {
    final paws = _part(300, _burstTime, Easing.standard);
    return Stack(
      alignment: Alignment.center,
      clipBehavior: Clip.none,
      children: [
        for (var i = 0; i < _pawCount; i++)
          Transform.translate(
            offset: Offset.fromDirection(
              2 * math.pi * (i + 0.5) / _pawCount,
              TokenSize.avatarLarge / 2 + _pawDistance * paws,
            ),
            child: Opacity(
              // Hidden until they fly out, and then clear for the first half.
              opacity: paws == 0 ? 0 : math.min(1, 2 - 2 * paws),
              child: Icon(Icons.pets, size: TokenSize.iconSmall, color: color),
            ),
          ),
      ],
    );
  }
}

/// Draws a ring around a round photo, from its top and clockwise.
class _RingPainter extends CustomPainter {
  const new({required this.color, required this.progress});

  static const double _width = 3;
  static const double _gap = 3;

  final Color color;
  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    if (progress == 0) {
      return;
    }
    canvas.drawArc(
      (Offset.zero & size).inflate(_gap + _width / 2),
      -math.pi / 2,
      2 * math.pi * progress,
      false,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = _width
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(_RingPainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.progress != progress;
}
