import "package:material_ui/material_ui.dart";
import "package:tailtag_mobile/core/ui/tokens.dart";
import "package:tailtag_mobile/core/ui/widgets/status_badge.dart";

/// The look of a [Stat].
enum StatVariant {
  /// The value above the label, both in the center of a box of their own on
  /// the screen surface.
  boxed,

  /// The label above the value, both at the start, with no box. Use it inside
  /// a card.
  plain,
}

/// A number, or another short value, with its label, for example "2 Catches".
///
/// A value that the app does not have shows a dash. The screen reader then
/// reads [missingLabel], which says why the value is missing.
class Stat extends StatelessWidget {
  /// Creates a stat.
  const new({
    required this.label,
    required this.value,
    this.missingLabel,
    this.variant = StatVariant.boxed,
    super.key,
  }) : assert(
         value != null || missingLabel != null,
         "A missing value needs text that says why it is missing.",
       );

  /// What shows in place of a missing value.
  static const dash = "\u2013";

  /// What the value counts, in one or two words, for example "Catches".
  final String label;

  /// The value, for example "0", or null when the app does not have it.
  final String? value;

  /// What the screen reader reads for a missing value, for example
  /// "Loading".
  final String? missingLabel;

  /// The look.
  final StatVariant variant;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final boxed = variant == StatVariant.boxed;
    final textAlign = boxed ? TextAlign.center : TextAlign.start;
    final valueText = Text(
      value ?? dash,
      textAlign: textAlign,
      style: boxed ? theme.textTheme.titleLarge : theme.textTheme.titleMedium,
    );
    final labelText = Text(
      label,
      textAlign: textAlign,
      style: theme.textTheme.labelMedium?.copyWith(
        color: theme.colorScheme.onSurfaceVariant,
      ),
    );
    final content = Semantics(
      label: "$label, ${value ?? missingLabel}",
      child: ExcludeSemantics(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: boxed
              ? MainAxisAlignment.center
              : MainAxisAlignment.start,
          crossAxisAlignment: boxed
              ? CrossAxisAlignment.center
              : CrossAxisAlignment.start,
          spacing: TokenSpacing.xs,
          children: boxed ? [valueText, labelText] : [labelText, valueText],
        ),
      ),
    );
    if (!boxed) {
      return content;
    }
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(TokenSpacing.md),
        child: content,
      ),
    );
  }
}

/// Two or three [Stat]s side by side with equal widths.
///
/// Above a text scale of [StatusBadge.maxBesideTitleTextScale], and when a
/// label does not fit on one line, they stack, so no word breaks in the middle.
class StatRow extends StatelessWidget {
  /// Creates the row.
  const new({required this.children, super.key});

  /// The stats, all of the same variant.
  final List<Stat> children;

  static const double _gap = TokenSpacing.sm;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final largeText =
          MediaQuery.textScalerOf(context).scale(1) >
          StatusBadge.maxBesideTitleTextScale;
      if (largeText || !_labelsFit(context, constraints.maxWidth)) {
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: _gap,
          children: children,
        );
      }
      // Boxes in one row have the height of the tallest one.
      return IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: _gap,
          children: [for (final stat in children) Expanded(child: stat)],
        ),
      );
    },
  );

  /// Whether each label fits on one line of its share of [width].
  bool _labelsFit(BuildContext context, double width) {
    final share = (width - _gap * (children.length - 1)) / children.length;
    return children.every((stat) {
      final painter = TextPainter(
        text: TextSpan(
          text: stat.label,
          style: DefaultTextStyle.of(context).style
              .merge(Theme.of(context).textTheme.labelMedium),
        ),
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
        maxLines: 1,
      )..layout();
      final labelWidth = painter.width;
      painter.dispose();
      return labelWidth <=
          share - (stat.variant == StatVariant.boxed ? TokenSpacing.md * 2 : 0);
    });
  }
}
