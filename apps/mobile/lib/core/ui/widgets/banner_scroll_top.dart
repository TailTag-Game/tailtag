import "package:material_ui/material_ui.dart";
import "package:tailtag_mobile/core/ui/reduced_motion.dart";
import "package:tailtag_mobile/core/ui/widgets/status_banner.dart";

/// Scrolls a list to its top when a new [StatusBanner] shows, so that the
/// player sees the banner after an action lower in the list (#542).
///
/// Put it around a list that shows [banner] as its first item and uses the
/// route's primary scroll controller (`primary: true`). The list builds its
/// items lazily, so a banner far above the view is not built. This widget
/// watches the banner from outside the list for that reason.
///
/// A banner is new when it replaces no banner, or when its tone or message
/// changes. A banner that goes away, stays the same, or only shows its
/// action loading does not move the list. The scroll uses the Material
/// default motion, or jumps when the platform asks for reduced motion. It
/// does not move focus.
class BannerScrollTop extends StatefulWidget {
  /// Creates the watcher of [banner] around the list [child].
  const new({required this.banner, required this.child, super.key});

  /// The banner that the list shows first, or null for none.
  final StatusBanner? banner;

  /// The list.
  final Widget child;

  @override
  State<BannerScrollTop> createState() => _BannerScrollTopState();
}

class _BannerScrollTopState extends State<BannerScrollTop> {
  @override
  void didUpdateWidget(BannerScrollTop oldWidget) {
    super.didUpdateWidget(oldWidget);
    final banner = widget.banner;
    final old = oldWidget.banner;
    if (banner == null ||
        (old != null &&
            old.tone == banner.tone &&
            old.message == banner.message)) {
      return;
    }
    // The list lays out the new banner first.
    WidgetsBinding.instance.addPostFrameCallback((_) => _scrollToTop());
  }

  void _scrollToTop() {
    if (!mounted) {
      return;
    }
    final controller = PrimaryScrollController.maybeOf(context);
    if (controller == null ||
        controller.positions.every(
          (position) => position.pixels <= position.minScrollExtent,
        )) {
      return;
    }
    if (reducedMotionOf(context)) {
      controller.jumpTo(0);
    } else {
      controller.animateTo(
        0,
        duration: kThemeAnimationDuration,
        curve: Easing.standard,
      );
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
