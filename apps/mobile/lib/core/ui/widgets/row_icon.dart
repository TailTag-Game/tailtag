import "package:material_ui/material_ui.dart";
import "package:tailtag_mobile/core/ui/tokens.dart";

/// The round icon at the start of a list row: one icon in a circle with the
/// size of a small avatar.
///
/// It is part of the list row in docs/design/components.md. The row title
/// says what the icon shows, so the icon is excluded from semantics.
class RowIcon extends StatelessWidget {
  /// Creates the icon.
  const new(this.icon, {super.key});

  /// One Outlined icon.
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ExcludeSemantics(
      child: Container(
        width: TokenSize.avatarSmall,
        height: TokenSize.avatarSmall,
        decoration: ShapeDecoration(
          color: scheme.secondaryContainer,
          shape: const CircleBorder(),
        ),
        child: Icon(
          icon,
          size: TokenSize.iconMedium,
          color: scheme.onSurfaceVariant,
        ),
      ),
    );
  }
}
