import "package:material_ui/material_ui.dart";
import "package:tailtag_mobile/core/ui/tokens.dart";

/// The view of a list that loaded with no items.
///
/// It shows an icon, a title that says what is empty, one line that says how
/// to fill the list, and an optional action. Features write the text.
///
/// The content sits in a filled card, with the icon in a circle.
class EmptyState extends StatelessWidget {
  /// Creates an empty state.
  const new({
    required this.icon,
    required this.title,
    required this.body,
    this.action,
    super.key,
  });

  /// One Outlined icon. It is excluded from semantics.
  final IconData icon;

  /// What is empty, for example "No fursuits yet".
  final String title;

  /// How to fill the list, for example "Add a fursuit to start playing."
  final String body;

  /// An optional primary or secondary `TailTagButton`.
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    // At a large text scale in a short space, the card scrolls.
    return SingleChildScrollView(
      child: Card(
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.all(TokenSpacing.xl),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ExcludeSemantics(
                child: Container(
                  width: TokenSize.iconLarge,
                  height: TokenSize.iconLarge,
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
              ),
              const SizedBox(height: TokenSpacing.md),
              Semantics(
                header: true,
                child: Text(
                  title,
                  textAlign: TextAlign.center,
                  style: textTheme.titleMedium?.copyWith(
                    color: scheme.onSurface,
                  ),
                ),
              ),
              const SizedBox(height: TokenSpacing.xs),
              Text(
                body,
                textAlign: TextAlign.center,
                style: textTheme.bodyMedium?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
              if (action != null) ...[
                const SizedBox(height: TokenSpacing.lg),
                action!,
              ],
            ],
          ),
        ),
      ),
    );
  }
}
