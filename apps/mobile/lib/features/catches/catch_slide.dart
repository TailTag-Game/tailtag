import "dart:async";

import "package:flutter/gestures.dart";
import "package:flutter/services.dart";
import "package:material_ui/material_ui.dart";
import "package:tailtag_mobile/core/ui/reduced_motion.dart";
import "package:tailtag_mobile/core/ui/tokens.dart";
import "package:tailtag_mobile/core/ui/widgets/tailtag_button.dart";
import "package:tailtag_mobile/features/catches/catch_strings.dart";

/// The button that the player slides up to send a catch (#577).
///
/// The button moves over the content above it, so it needs no space of its
/// own for the slide. A release at [releasePoint] or higher calls [onSlide]. A
/// lower release and an interrupted slide send nothing.
///
/// Touch reaches only the slide. A screen reader, a switch, and a keyboard
/// reach the button below it, and one activation calls [onSend].
class CatchSlide extends StatefulWidget {
  /// Creates the control with the button text [label].
  const new({
    required this.label,
    required this.sending,
    required this.startsAtTop,
    required this.onSlide,
    required this.onSend,
    required this.onTap,
    super.key,
  });

  /// How far the button moves, in logical pixels.
  static const double travel = 96;

  /// The part of [travel] at which a release sends the catch.
  static const double releasePoint = 0.8;

  /// How long the button takes to return.
  static const Duration returnTime = Duration(milliseconds: 200);

  /// The button text, which the screen reader also reads.
  final String label;

  /// Whether the submission runs. The control takes no input then.
  final bool sending;

  /// Whether the button is at the top from the start, for a control that the
  /// layout builds again after a full slide.
  final bool startsAtTop;

  /// Sends the catch after a full slide.
  final VoidCallback onSlide;

  /// Sends the catch after one activation with no touch.
  final VoidCallback onSend;

  /// Called on a touch with no slide, which sends nothing.
  final VoidCallback onTap;

  @override
  State<CatchSlide> createState() => _CatchSlideState();
}

class _CatchSlideState extends State<CatchSlide>
    with SingleTickerProviderStateMixin {
  /// The position of the button, as a part of the travel.
  late final AnimationController _position = AnimationController(
    vsync: this,
    duration: CatchSlide.returnTime,
    value: widget.startsAtTop ? 1 : 0,
  );
  late final AppLifecycleListener _lifecycle;

  /// How far the finger moved, as a part of the travel. It can be past both
  /// ends, where the button stops, so the button stays with the finger on its
  /// way back.
  double _finger = 0;

  /// Whether a slide runs that can still send the catch.
  bool _sliding = false;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onInactive: _interrupt);
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _position.dispose();
    super.dispose();
  }

  void _start(DragStartDetails details) {
    _position.stop();
    _finger = _position.value;
    _sliding = true;
  }

  void _move(DragUpdateDetails details) {
    if (!_sliding) {
      return;
    }
    final before = _position.value;
    _finger -= details.delta.dy / CatchSlide.travel;
    _position.value = _finger;
    if (before < CatchSlide.releasePoint &&
        _position.value >= CatchSlide.releasePoint) {
      unawaited(HapticFeedback.selectionClick());
    }
  }

  void _end(DragEndDetails details) {
    if (!_sliding) {
      return;
    }
    _sliding = false;
    if (_position.value >= CatchSlide.releasePoint) {
      _position.value = 1;
      widget.onSlide();
    } else {
      _return();
    }
  }

  /// Ends a slide that the player did not end. Flutter reports a touch that
  /// the system took, for example for a phone call, as a normal end of the
  /// drag. So this runs first and [_end] does nothing.
  void _interrupt() {
    if (_sliding) {
      _sliding = false;
      _return();
    }
  }

  void _return() {
    if (reducedMotionOf(context)) {
      _position.value = 0;
    } else {
      // The time is the same for each distance.
      _position.animateTo(
        0,
        duration: CatchSlide.returnTime,
        curve: Easing.standard,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final touch = !widget.sending;
    return AnimatedBuilder(
      animation: _position,
      builder: (context, child) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: TokenSpacing.xs,
        children: [
          ExcludeSemantics(
            // The button covers the hint when it moves up.
            child: Opacity(
              opacity: _position.value == 0 && !widget.sending ? 1 : 0,
              child: Text(
                CatchStrings.slideUp,
                textAlign: TextAlign.center,
                style: theme.textTheme.labelMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          ),
          Transform.translate(
            offset: Offset(0, -CatchSlide.travel * _position.value),
            child: child,
          ),
        ],
      ),
      child: Stack(
        fit: StackFit.passthrough,
        children: [
          TailTagButton(
            key: const Key("scan-confirm"),
            label: widget.label,
            icon: Icons.arrow_upward,
            loading: widget.sending,
            onPressed: widget.onSend,
          ),
          Positioned.fill(
            child: Listener(
              onPointerCancel: (_) => _interrupt(),
              child: GestureDetector(
                key: const Key("scan-slide"),
                behavior: HitTestBehavior.opaque,
                excludeFromSemantics: true,
                // The button follows the finger from the first touch.
                dragStartBehavior: DragStartBehavior.down,
                onTap: touch ? widget.onTap : null,
                onVerticalDragStart: touch ? _start : null,
                onVerticalDragUpdate: touch ? _move : null,
                onVerticalDragEnd: touch ? _end : null,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
