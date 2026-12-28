import "package:material_ui/material_ui.dart";
import "package:tailtag_mobile/core/ui/tailtag_theme.dart";
import "package:tailtag_mobile/core/ui/tokens.dart";

/// Where a [FocusRing] draws its ring.
enum FocusRingPlacement {
  /// Inside the edge of the control. Use it for a control that reaches the
  /// edge of a card, a sheet, or the screen, which cuts off an outer ring.
  inside,

  /// `size.focusRing.gap` outside the edge, like the ring of a button. Use it
  /// for a card, which has space around it.
  outside,
}

/// Draws the focus ring of docs/design/components.md around [child] while the
/// control in [child] has keyboard or switch access focus.
///
/// Material shows focus on a list row, a tappable card, a switch row, and a
/// navigation destination only as a state layer that is hard to see, and a
/// theme cannot add a ring. So each of these controls sits in a [FocusRing]:
///
/// ```dart
/// FocusRing(child: ListTile(title: Text(name), onTap: open))
/// ```
///
/// Touch shows no ring. A control inside [child]'s own control, such as a menu
/// button in a tappable card, shows its own focus and not this ring.
class FocusRing extends StatefulWidget {
  /// Creates the ring around one focusable control.
  const new({
    required this.child,
    this.placement = FocusRingPlacement.inside,
    super.key,
  });

  /// One focusable control, for example a `ListTile`.
  final Widget child;

  /// Whether the ring is inside or outside the edge of [child].
  final FocusRingPlacement placement;

  @override
  State<FocusRing> createState() => _FocusRingState();
}

class _FocusRingState extends State<FocusRing> {
  /// The parent of the focus node of the control. It takes no focus itself.
  final _node = FocusNode(
    debugLabel: "FocusRing",
    canRequestFocus: false,
    skipTraversal: true,
  );
  bool _visible = false;

  @override
  void initState() {
    super.initState();
    FocusManager.instance
      ..addListener(_update)
      ..addHighlightModeListener(_onHighlightMode);
  }

  @override
  void dispose() {
    FocusManager.instance
      ..removeListener(_update)
      ..removeHighlightModeListener(_onHighlightMode);
    _node.dispose();
    super.dispose();
  }

  void _onHighlightMode(FocusHighlightMode mode) => _update();

  void _update() {
    final manager = FocusManager.instance;
    final visible =
        manager.highlightMode == FocusHighlightMode.traditional &&
        // A control nested in the child's own control has that control as its
        // parent, so it does not match.
        identical(manager.primaryFocus?.parent, _node);
    if (visible != _visible && mounted) {
      setState(() => _visible = visible);
    }
  }

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.primary;
    return Focus(
      focusNode: _node,
      includeSemantics: false,
      child: DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: _visible
            ? ShapeDecoration(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(TokenRadius.large),
                  side: switch (widget.placement) {
                    FocusRingPlacement.inside => BorderSide(
                      color: color,
                      width: focusRingWidth,
                    ),
                    FocusRingPlacement.outside => focusRingSide(color),
                  },
                ),
              )
            : const BoxDecoration(),
        child: widget.child,
      ),
    );
  }
}
