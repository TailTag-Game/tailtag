import "package:material_ui/material_ui.dart";
import "package:tailtag_mobile/core/ui/delayed_visibility.dart";
import "package:tailtag_mobile/core/ui/generic_error.dart";
import "package:tailtag_mobile/core/ui/tailtag_theme.dart";
import "package:tailtag_mobile/core/ui/tokens.dart";
import "package:tailtag_mobile/core/ui/ui_strings.dart";
import "package:tailtag_mobile/core/ui/widgets/focus_ring.dart";
import "package:tailtag_mobile/core/ui/widgets/row_icon.dart";
import "package:tailtag_mobile/core/ui/widgets/stat.dart";
import "package:tailtag_mobile/core/ui/widgets/status_badge.dart";
import "package:tailtag_mobile/core/ui/widgets/status_banner.dart";
import "package:tailtag_mobile/features/fursuits/fursuit_strings.dart";
import "package:tailtag_mobile/features/fursuits/suit_stats_controller.dart";
import "package:tailtag_mobile/features/fursuits/suit_status.dart";
import "package:tailtag_mobile/features/fursuits/suits_controller.dart";

/// The badge of [badge].
StatusBadge suitBadge(SuitBadge badge, {Key? key}) => switch (badge) {
  SuitBadge.notParticipating => StatusBadge(
    key: key,
    tone: StatusTone.neutral,
    label: FursuitStrings.badgeNotParticipating,
  ),
  SuitBadge.cantParticipate => StatusBadge(
    key: key,
    tone: StatusTone.warning,
    label: FursuitStrings.badgeCantParticipate,
  ),
  SuitBadge.participating => StatusBadge(
    key: key,
    tone: StatusTone.neutral,
    label: FursuitStrings.badgeParticipating,
  ),
  SuitBadge.catchable => StatusBadge(
    key: key,
    tone: StatusTone.success,
    label: FursuitStrings.badgeCatchable,
  ),
};

/// The text of [reason].
String disabledReasonText(DisabledReason reason) => switch (reason) {
  DisabledReason.suitDisabled => FursuitStrings.suitDisabled,
  DisabledReason.conventionClosed => FursuitStrings.conventionClosed,
  DisabledReason.participateFirst => FursuitStrings.participateFirst,
  DisabledReason.cannotParticipate => FursuitStrings.cannotParticipate,
};

/// The tone and text of the last write that did not land, or null.
(StatusTone, String)? suitWriteMessage(SuitsState state) =>
    switch (state.banner) {
      null => null,
      SuitsBanner.unknownOutcome => (
        StatusTone.warning,
        FursuitStrings.writeUnknownOutcome,
      ),
      SuitsBanner.apiAccess => (StatusTone.error, FursuitStrings.apiAccess),
      SuitsBanner.notEligible => (StatusTone.error, FursuitStrings.notEligible),
      SuitsBanner.refused => (
        StatusTone.error,
        state.serverMessage ?? GenericError.unknown.message,
      ),
      SuitsBanner.writeFailed => (
        StatusTone.error,
        (switch (state.writeFailure) {
                  null => null,
                  final failure => genericErrorFor(failure),
                } ??
                GenericError.unknown)
            .message,
      ),
    };

/// The one banner of a suit screen, or null. A read failure replaces any
/// other banner.
StatusBanner? suitsBanner(SuitsState state, VoidCallback onTryAgain) {
  final failure = state.readFailure;
  final message = failure == null
      ? suitWriteMessage(state)
      : (
          StatusTone.error,
          (genericErrorFor(failure) ?? GenericError.unknown).message,
        );
  if (message == null) {
    return null;
  }
  return StatusBanner(
    key: const Key("suits-banner"),
    tone: message.$1,
    message: message.$2,
    actionLabel: UiStrings.tryAgain,
    actionLoading: state.reading,
    onAction: onTryAgain,
  );
}

/// The counts of suit [fursuitId]: boxes on the suit screen, or two plain
/// values [onCard] of the suit list.
///
/// A count that the app does not have shows a dash. The screen reader says
/// whether it loads, failed, or does not exist (#640 G3).
class SuitStats extends StatelessWidget {
  /// Creates the counts.
  const new({
    required this.state,
    required this.fursuitId,
    this.onCard = false,
    super.key,
  });

  /// The counts of every suit. The screen watches them, and not this widget,
  /// because the counts end when nothing watches them, and a screen that
  /// still loads its suits shows no counts.
  final SuitStatsState state;

  /// The suit's server ID.
  final int fursuitId;

  /// Whether the counts sit on a suit card.
  final bool onCard;

  @override
  Widget build(BuildContext context) {
    final stats = state.stats[fursuitId];
    final now = DateTime.now();
    final last = stats?.lastSessionStartedAt;
    final missing = state.reading
        ? UiStrings.loading
        : FursuitStrings.countUnavailable;
    final variant = onCard ? StatVariant.plain : StatVariant.boxed;
    return StatRow(
      children: [
        Stat(
          label: FursuitStrings.catches,
          value: stats?.catchCount.toString(),
          missingLabel: missing,
          variant: variant,
        ),
        if (!onCard)
          Stat(
            label: FursuitStrings.sessions,
            value: stats?.sessionCount.toString(),
            missingLabel: missing,
            variant: variant,
          ),
        Stat(
          label: onCard ? FursuitStrings.lastSession : FursuitStrings.lastOut,
          value: last == null
              ? null
              : onCard
              ? FursuitStrings.dayAndTime(context, last, now)
              : FursuitStrings.day(context, last, now),
          missingLabel: stats == null ? missing : FursuitStrings.neverOut,
          variant: variant,
        ),
      ],
    );
  }
}

/// A tall card that adds something: an icon in a circle in the center, with
/// [label] below it. The whole card is one button.
class SuitAddBox extends StatelessWidget {
  /// Creates the card.
  const new({
    required this.boxKey,
    required this.icon,
    required this.label,
    required this.onTap,
    super.key,
  });

  /// The key of the press target.
  final Key boxKey;

  /// One Outlined icon.
  final IconData icon;

  /// What the card adds, for example "Add a suit".
  final String label;

  /// Called on tap. When null, the card takes no press.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return FocusRing(
      placement: FocusRingPlacement.outside,
      child: Card(
        child: Semantics(
          container: true,
          button: true,
          child: InkWell(
            key: boxKey,
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: TokenSpacing.lg,
                vertical: TokenSpacing.xxxl,
              ),
              child: Column(
                spacing: TokenSpacing.sm,
                children: [
                  RowIcon(icon),
                  Text(
                    label,
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.labelLarge,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The screen loading indicator, after the loading delay.
class SuitsLoading extends StatelessWidget {
  /// Creates the indicator.
  const new({super.key});

  @override
  Widget build(BuildContext context) {
    return const DelayedVisibility(
      child: Padding(
        padding: EdgeInsets.all(TokenSpacing.xl),
        child: Center(
          child: CircularProgressIndicator(semanticsLabel: UiStrings.loading),
        ),
      ),
    );
  }
}

/// The subtitle of a switch row: "Updating" with a spinner after the
/// loading delay while [pending], else [text].
Widget switchSubtitle({required bool pending, required String text}) {
  final subtitle = Text(text);
  if (!pending) {
    return subtitle;
  }
  return DelayedVisibility(
    replacement: subtitle,
    child: const Row(
      children: [
        SizedBox.square(
          dimension: TokenSize.iconSmall,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
        SizedBox(width: TokenSpacing.sm),
        Flexible(child: Text(UiStrings.updating)),
      ],
    ),
  );
}
