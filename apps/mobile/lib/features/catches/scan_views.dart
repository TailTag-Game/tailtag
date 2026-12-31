import "package:material_ui/material_ui.dart";
import "package:tailtag_mobile/core/catches/catch_models.dart";
import "package:tailtag_mobile/core/conventions/convention.dart";
import "package:tailtag_mobile/core/reports/report_menu_button.dart";
import "package:tailtag_mobile/core/reports/report_models.dart";
import "package:tailtag_mobile/core/ui/generic_error.dart";
import "package:tailtag_mobile/core/ui/tailtag_theme.dart";
import "package:tailtag_mobile/core/ui/tokens.dart";
import "package:tailtag_mobile/core/ui/ui_strings.dart";
import "package:tailtag_mobile/core/ui/widgets/status_badge.dart";
import "package:tailtag_mobile/core/ui/widgets/tailtag_avatar.dart";
import "package:tailtag_mobile/core/ui/widgets/tailtag_button.dart";
import "package:tailtag_mobile/features/catches/catch_strings.dart";
import "package:tailtag_mobile/features/catches/request_list.dart";
import "package:tailtag_mobile/features/catches/scan_controller.dart";
import "package:tailtag_mobile/features/catches/suit_photo.dart";

/// Content that scrolls, with the actions in a fixed place below it. The
/// slide control of #577 takes the place of the first action, so its gesture
/// must stay apart from the scroll (#638 G5).
///
/// In landscape the actions sit side by side, so the message of a result has
/// room above them. In large text the actions take most of a small screen, so
/// they scroll with the content.
class _ActionLayout extends StatelessWidget {
  const new({required this.content, required this.actions});

  /// Builds the content for the height of the space that shows it.
  final Widget Function(double height) content;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final landscape = constraints.maxWidth > constraints.maxHeight;
      final padding = EdgeInsets.symmetric(
        horizontal: TokenSpacing.xl,
        vertical: landscape ? TokenSpacing.md : TokenSpacing.xl,
      );
      final largeText =
          MediaQuery.textScalerOf(context).scale(1) >
          StatusBadge.maxBesideTitleTextScale;
      if (largeText) {
        return SingleChildScrollView(
          padding: padding,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: TokenSpacing.xl,
            children: [
              content(constraints.maxHeight - padding.vertical),
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: TokenSpacing.md,
                children: actions,
              ),
            ],
          ),
        );
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) => SingleChildScrollView(
                padding: padding,
                child: content(constraints.maxHeight - padding.vertical),
              ),
            ),
          ),
          Padding(
            padding: padding.copyWith(top: landscape ? 0 : TokenSpacing.md),
            child: landscape
                ? Row(
                    spacing: TokenSpacing.md,
                    children: [
                      for (final action in actions) Expanded(child: action),
                    ],
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: TokenSpacing.md,
                    children: actions,
                  ),
          ),
        ],
      );
    },
  );
}

/// The scanned suit with the confirm button.
class ScanPreviewView extends StatelessWidget {
  /// Creates the view of [preview].
  const new({
    required this.preview,
    required this.submitting,
    required this.conventionName,
    required this.reportSubject,
    required this.onConfirm,
    required this.onScanAnother,
    super.key,
  });

  /// The suit that the tag resolved to.
  final CatchPreview preview;

  /// Whether the submission runs.
  final bool submitting;

  /// The convention of the scan.
  final String conventionName;

  /// What a report names, or null when the tag is gone.
  final ReportSubject? reportSubject;

  /// Sends the catch.
  final VoidCallback onConfirm;

  /// Drops the preview and scans again.
  final VoidCallback onScanAnother;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // A scanned suit is always available.
    final name = preview.fursuit.name ?? "";
    final bio = preview.fursuit.bio ?? "";
    final reportSubject = this.reportSubject;
    return _ActionLayout(
      content: (height) => Column(
        key: const Key("scan-preview"),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: TokenSpacing.md,
        children: [
          SuitPhoto(
            name: name,
            imageUrl: preview.fursuit.photoUrl?.toString(),
            maxHeight: height,
          ),
          Row(
            children: [
              Expanded(
                child: Semantics(
                  header: true,
                  child: Text(name, style: theme.textTheme.titleLarge),
                ),
              ),
              if (reportSubject != null)
                ReportMenuButton(
                  key: const Key("report-menu-scan"),
                  subject: reportSubject,
                  targetName: name,
                ),
            ],
          ),
          Text(
            conventionName,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          if (bio.isNotEmpty)
            Text(
              bio,
              key: const Key("scan-preview-bio"),
              style: theme.textTheme.bodyLarge,
            ),
        ],
      ),
      actions: [
        TailTagButton(
          key: const Key("scan-confirm"),
          label: CatchStrings.catchSuit(name),
          loading: submitting,
          onPressed: onConfirm,
        ),
        TailTagButton(
          key: const Key("scan-again"),
          label: CatchStrings.scanAnother,
          variant: TailTagButtonVariant.secondary,
          onPressed: submitting ? null : onScanAnother,
        ),
      ],
    );
  }
}

/// The picture of a result that is not about a caught suit: the icon of
/// [tone] in a circle.
class ResultIcon extends StatelessWidget {
  /// Creates the icon.
  const new({required this.tone, super.key});

  /// Warning for a refusal, and error only for a failure.
  final StatusTone tone;

  @override
  Widget build(BuildContext context) {
    final style = context.statusStyle(tone);
    return ExcludeSemantics(
      child: Container(
        width: TokenSize.iconLarge,
        height: TokenSize.iconLarge,
        decoration: ShapeDecoration(
          color: style.container,
          shape: const CircleBorder(),
        ),
        child: Icon(
          style.icon,
          size: TokenSize.iconMedium,
          color: style.onContainer,
        ),
      ),
    );
  }
}

/// One outcome of a scan as a large centered message, and its buttons
/// (#511 AC15 to AC19, #638 G4).
class ScanResultView extends StatelessWidget {
  /// Creates the view of the result in [state].
  const new({
    required this.state,
    required this.convention,
    required this.onRetry,
    required this.onScanAnother,
    required this.onOpenRequests,
    required this.onOpenCatches,
    required this.onClose,
    super.key,
  });

  /// The scan, with its result.
  final ScanState state;

  /// The convention of the scan.
  final Convention convention;

  /// Repeats the call that failed.
  final VoidCallback onRetry;

  /// Drops the result and scans again.
  final VoidCallback onScanAnother;

  /// Opens the sent requests.
  final VoidCallback onOpenRequests;

  /// Opens the collection.
  final VoidCallback onOpenCatches;

  /// Closes the scanner.
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final result = state.result ?? ScanResult.failed;
    final fursuit = state.preview?.fursuit;
    final text = _text(context, result, fursuit?.name ?? "");
    final badge = switch (result) {
      ScanResult.pending ||
      ScanResult.alreadyPending => CatchRequestState.pending,
      ScanResult.approved ||
      ScanResult.alreadyCaught => CatchRequestState.approved,
      _ => null,
    };
    return _ActionLayout(
      content: (height) => ConstrainedBox(
        constraints: BoxConstraints(minHeight: height < 0 ? 0 : height),
        child: Center(
          // One live region, so a screen reader reads each new outcome and
          // each countdown step.
          child: MergeSemantics(
            key: const Key("scan-result"),
            child: Semantics(
              liveRegion: true,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                spacing: TokenSpacing.md,
                children: [
                  if (badge == null)
                    ResultIcon(
                      tone: result == ScanResult.failed
                          ? StatusTone.error
                          : StatusTone.warning,
                    )
                  else ...[
                    TailTagAvatar(
                      name: fursuit?.name ?? "",
                      kind: AvatarKind.fursuit,
                      imageUrl: fursuit?.photoUrl?.toString(),
                      size: AvatarSize.large,
                    ),
                    KeyedSubtree(
                      key: const Key("scan-result-badge"),
                      child: requestBadge(
                        badge,
                        CatchStrings.stateLabel(badge),
                      ),
                    ),
                  ],
                  Text(
                    text.title,
                    key: const Key("scan-result-title"),
                    textAlign: TextAlign.center,
                    style: theme.textTheme.headlineSmall,
                  ),
                  Text(
                    text.body,
                    key: const Key("scan-result-body"),
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyLarge?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
      actions: _actions(result),
    );
  }

  ResultText _text(BuildContext context, ScanResult result, String name) =>
      switch (result) {
        ScanResult.pending => CatchStrings.sent(name, _deadline(context)),
        ScanResult.approved => CatchStrings.caught(name),
        ScanResult.alreadyPending => CatchStrings.alreadyPending(name),
        ScanResult.alreadyCaught => CatchStrings.alreadyCaught(name),
        ScanResult.unavailable => CatchStrings.unavailable,
        ScanResult.ownSuit => CatchStrings.ownSuit,
        ScanResult.ineligible => CatchStrings.ineligibleResult,
        ScanResult.closed => CatchStrings.closed(convention.name),
        ScanResult.wait => CatchStrings.wait(state.waitSeconds),
        ScanResult.unknown => CatchStrings.unknown,
        ScanResult.serviceOff => CatchStrings.serviceOff,
        ScanResult.conventionChanged => CatchStrings.conventionChanged,
        ScanResult.failed => CatchStrings.failed(
          (switch (state.failure) {
                    null => null,
                    final failure => genericErrorFor(failure),
                  } ??
                  GenericError.unknown)
              .message,
        ),
      };

  List<Widget> _actions(ScanResult result) {
    TailTagButton scanAnother({bool primary = true}) => TailTagButton(
      key: const Key("scan-again"),
      label: CatchStrings.scanAnother,
      variant: primary
          ? TailTagButtonVariant.primary
          : TailTagButtonVariant.secondary,
      onPressed: onScanAnother,
    );
    return switch (result) {
      ScanResult.pending || ScanResult.alreadyPending => [
        scanAnother(),
        TailTagButton(
          key: const Key("scan-see-requests"),
          label: CatchStrings.viewRequests,
          variant: TailTagButtonVariant.secondary,
          onPressed: onOpenRequests,
        ),
      ],
      ScanResult.approved || ScanResult.alreadyCaught => [
        scanAnother(),
        TailTagButton(
          key: const Key("scan-see-catches"),
          label: CatchStrings.viewCatches,
          variant: TailTagButtonVariant.secondary,
          onPressed: onOpenCatches,
        ),
      ],
      ScanResult.unknown => [
        TailTagButton(
          key: const Key("scan-retry"),
          label: CatchStrings.checkAgain,
          onPressed: onRetry,
        ),
        scanAnother(primary: false),
      ],
      ScanResult.wait || ScanResult.failed => [
        TailTagButton(
          key: const Key("scan-retry"),
          label: UiStrings.tryAgain,
          onPressed: state.waitSeconds > 0 ? null : onRetry,
        ),
        scanAnother(primary: false),
      ],
      // After a convention change the scan belongs to the old convention, so
      // the only way on is the updated home.
      ScanResult.conventionChanged => [
        TailTagButton(
          key: const Key("scan-close"),
          label: CatchStrings.backToHome,
          onPressed: onClose,
        ),
      ],
      ScanResult.unavailable ||
      ScanResult.ownSuit ||
      ScanResult.ineligible ||
      ScanResult.closed ||
      ScanResult.serviceOff => [scanAnother()],
    };
  }

  /// The last review day, or null when it is not known.
  String? _deadline(BuildContext context) {
    final request = state.request;
    final deadline = request?.reviewDeadlineAt ?? convention.reviewDeadlineAt;
    if (deadline == null) {
      return null;
    }
    return CatchStrings.reviewEnd(
      context,
      convention: request == null || request.conventionId == convention.id
          ? convention
          : null,
      deadlineAt: deadline,
    );
  }
}
