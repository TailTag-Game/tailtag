import "package:material_ui/material_ui.dart";
import "package:tailtag_mobile/core/ui/tokens.dart";
import "package:tailtag_mobile/core/ui/widgets/focus_ring.dart";

/// One tab: a short label and an optional count.
typedef TailTagTab = ({String label, int? count});

/// Tabs that switch between two or three views inside one screen, for example
/// "Received" and "Sent".
///
/// The theme styles the Material `TabBar`. This widget adds what a theme
/// cannot: the focus ring, and a bar that scrolls sideways when the text is
/// too large for tabs of equal width.
class TailTagTabs extends StatelessWidget {
  /// Creates the tabs. [controller] has one entry for each of [tabs].
  const new({required this.tabs, this.controller, this.onTap, super.key});

  /// The largest text scale at which the tabs share the width equally. It is
  /// the largest standard Android font size setting.
  static const double maxEqualWidthTextScale = 1.3;

  /// Two tabs, or three tabs with no counts. Three tabs with counts do not fit
  /// a small phone at [maxEqualWidthTextScale].
  final List<TailTagTab> tabs;

  /// Holds the selected tab. When null, a `DefaultTabController` is needed.
  final TabController? controller;

  /// Called with the index of a tab that the player presses.
  final ValueChanged<int>? onTap;

  @override
  Widget build(BuildContext context) {
    final largeText =
        MediaQuery.textScalerOf(context).scale(1) > maxEqualWidthTextScale;
    return TabBar(
      controller: controller,
      onTap: onTap,
      isScrollable: largeText,
      tabAlignment: largeText ? TabAlignment.start : TabAlignment.fill,
      tabs: [
        for (final (:label, :count) in tabs)
          FocusRing.withinControl(
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                minWidth: TokenSize.minTarget,
                minHeight: TokenSize.minTarget,
              ),
              child: Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: largeText ? TokenSpacing.lg : TokenSpacing.sm,
                ),
                child: Center(
                  widthFactor: 1,
                  heightFactor: 1,
                  child: Text(
                    count == null ? label : "$label \u00b7 $count",
                    semanticsLabel: count == null ? null : "$label, $count",
                    maxLines: 1,
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
