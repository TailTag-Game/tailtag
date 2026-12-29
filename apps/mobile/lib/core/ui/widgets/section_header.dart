import "package:material_ui/material_ui.dart";
import "package:tailtag_mobile/core/ui/widgets/tailtag_button.dart";

/// The title of a group of content on a screen, with an optional count and an
/// optional text action, for example "Recent catches" with "See all".
///
/// The parent sets the space around it.
class SectionHeader extends StatelessWidget {
  /// Creates a section header.
  const new({
    required this.title,
    this.count,
    this.actionLabel,
    this.actionSemanticsLabel,
    this.onAction,
    super.key,
  }) : assert(
         actionLabel == null || actionSemanticsLabel != null,
         "The action needs a label that names its section.",
       );

  /// What the section holds, for example "Waiting for you".
  final String title;

  /// How many items the section holds, or null to show no count.
  final int? count;

  /// The text of the action, for example "See all", or null for no action.
  final String? actionLabel;

  /// What the screen reader reads for the action, for example "See all
  /// catches". An action needs it, because several sections can have the same
  /// text.
  final String? actionSemanticsLabel;

  /// Runs the action.
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final count = this.count;
    final actionLabel = this.actionLabel;
    return Row(
      children: [
        Expanded(
          child: Semantics(
            header: true,
            child: Text(
              count == null ? title : "$title \u00b7 $count",
              semanticsLabel: count == null ? null : "$title, $count",
              style: Theme.of(context).textTheme.titleMedium,
            ),
          ),
        ),
        if (actionLabel != null)
          TailTagButton(
            label: actionLabel,
            semanticsLabel: actionSemanticsLabel,
            variant: TailTagButtonVariant.secondaryText,
            onPressed: onAction,
          ),
      ],
    );
  }
}
