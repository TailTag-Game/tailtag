import "package:material_ui/material_ui.dart";
import "package:tailtag_mobile/core/ui/tokens.dart";
import "package:tailtag_mobile/core/ui/widgets/section_header.dart";

/// A card that holds a short group of list rows, with a divider between two
/// rows and an optional title inside the card.
///
/// It builds every row at once, so do not use it for a list that loads more
/// pages. Wrap each row that a player can press in a `FocusRing`.
class GroupedListCard extends StatelessWidget {
  /// Creates the card.
  const new({required this.children, this.title, super.key});

  /// The list rows, for example `ListTile` or `SwitchListTile`.
  final List<Widget> children;

  /// The title of the group, or null for none.
  final String? title;

  @override
  Widget build(BuildContext context) {
    final title = this.title;
    return Card(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (title != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(
                TokenSpacing.lg,
                TokenSpacing.lg,
                TokenSpacing.lg,
                TokenSpacing.xs,
              ),
              child: SectionHeader(title: title),
            ),
          for (final (index, row) in children.indexed) ...[
            if (index > 0)
              Divider(
                height: 1,
                indent: TokenSpacing.lg,
                endIndent: TokenSpacing.lg,
                color: Theme.of(context).colorScheme.outlineVariant,
              ),
            row,
          ],
        ],
      ),
    );
  }
}
