import "dart:async";

import "package:flutter_riverpod/flutter_riverpod.dart";
import "package:material_ui/material_ui.dart";
import "package:tailtag_mobile/core/conventions/convention.dart";
import "package:tailtag_mobile/core/conventions/convention_day.dart";
import "package:tailtag_mobile/core/session/foreground_signal.dart";
import "package:tailtag_mobile/core/ui/tokens.dart";
import "package:tailtag_mobile/core/ui/widgets/stat.dart";
import "package:tailtag_mobile/core/ui/widgets/status_badge.dart";
import "package:tailtag_mobile/core/ui/widgets/tailtag_button.dart";
import "package:tailtag_mobile/features/conventions/convention_strings.dart";

/// The selected convention on the home: its status, dates, current day, and
/// counts.
class HomeConventionCard extends StatelessWidget {
  /// Creates the card.
  const new({
    required this.convention,
    required this.stats,
    required this.onChangeConvention,
    super.key,
  });

  /// The selected convention.
  final Convention convention;

  /// The plain counts at this convention.
  final List<Stat> stats;

  /// Opens the picker.
  final VoidCallback onChangeConvention;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Card(
      key: const Key("convention-home"),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          TokenSpacing.lg,
          TokenSpacing.lg,
          TokenSpacing.lg,
          TokenSpacing.sm,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: TokenSpacing.md,
          children: [
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: StatusBadge(
                tone: ConventionStrings.statusTone(convention.status),
                label: ConventionStrings.statusLabel(convention.status),
              ),
            ),
            Text(
              convention.name,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: textTheme.titleLarge,
            ),
            Text(
              ConventionStrings.dates(context, convention),
              style: textTheme.bodyMedium,
            ),
            ConventionDayBar(convention: convention),
            StatRow(children: stats),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TailTagButton(
                key: const Key("convention-change"),
                label: ConventionStrings.changeConvention,
                variant: TailTagButtonVariant.secondaryText,
                onPressed: onChangeConvention,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The current day of a convention with a progress bar, for example "Day 2 of
/// 4" with a bar that is half full. It shows nothing when the convention has
/// no current day (#637 G10).
///
/// It changes by itself at midnight in the time zone of the convention.
class ConventionDayBar extends ConsumerStatefulWidget {
  /// Creates the bar of [convention].
  const new({required this.convention, this.now = DateTime.now, super.key});

  /// The convention.
  final Convention convention;

  /// The clock of the phone.
  final DateTime Function() now;

  @override
  ConsumerState<ConventionDayBar> createState() => _ConventionDayBarState();
}

class _ConventionDayBarState extends ConsumerState<ConventionDayBar> {
  Timer? _midnight;

  @override
  void initState() {
    super.initState();
    _schedule();
  }

  @override
  void didUpdateWidget(ConventionDayBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    _schedule();
  }

  @override
  void dispose() {
    _midnight?.cancel();
    super.dispose();
  }

  void _schedule() {
    _midnight?.cancel();
    final now = widget.now();
    final change = nextConventionDayChange(widget.convention, now);
    _midnight = change == null ? null : Timer(change.difference(now), _update);
  }

  void _update() {
    setState(() {});
    _schedule();
  }

  @override
  Widget build(BuildContext context) {
    // A timer does not run while the phone sleeps.
    ref.listen(foregroundSignalProvider, (_, _) => _update());
    final day = conventionDayAt(widget.convention, widget.now());
    if (day == null) {
      return const SizedBox.shrink();
    }
    return Column(
      key: const Key("convention-day"),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: TokenSpacing.sm,
      children: [
        Text(
          ConventionStrings.day(day),
          style: Theme.of(context).textTheme.labelLarge,
        ),
        // The text says the same.
        ExcludeSemantics(
          child: LinearProgressIndicator(
            value: day.number / day.total,
            minHeight: TokenSpacing.sm,
            borderRadius: BorderRadius.circular(TokenRadius.small),
            backgroundColor: Theme.of(context).colorScheme.outlineVariant,
          ),
        ),
      ],
    );
  }
}
