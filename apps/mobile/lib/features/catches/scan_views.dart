import "dart:async";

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
import "package:tailtag_mobile/features/catches/catch_celebration.dart";
import "package:tailtag_mobile/features/catches/catch_slide.dart";
import "package:tailtag_mobile/features/catches/catch_strings.dart";
import "package:tailtag_mobile/features/catches/request_list.dart";
import "package:tailtag_mobile/features/catches/scan_controller.dart";
import "package:tailtag_mobile/features/catches/suit_photo.dart";

/// Whether the text is so large that the actions scroll with the content.
bool _actionsScroll(BuildContext context) =>
    MediaQuery.textScalerOf(context).scale(1) >
    StatusBadge.maxBesideTitleTextScale;

/// Content that scrolls, with the actions in a fixed place below it. So the
/// slide of the catch button stays apart from the scroll (#638 G5, #577).
///
/// In landscape the actions sit side by side, so the message of a result has
/// room above them. In large text the actions take most of a small screen, so
/// they scroll with the content.
class _ActionLayout extends StatefulWidget {
  const new({required this.content, required this.actions});

  /// Builds the content for the height of the space that shows it.
  final Widget Function(double height) content;
  final List<Widget> actions;

  @override
  State<_ActionLayout> createState() => _ActionLayoutState();
}

class _ActionLayoutState extends State<_ActionLayout> {
  /// Keeps the state of the content when the text size changes the layout, so
  /// the animation of a new catch does not play again.
  final GlobalKey _content = GlobalKey();

  Widget _buildContent(double height) =>
      KeyedSubtree(key: _content, child: widget.content(height));

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final landscape = constraints.maxWidth > constraints.maxHeight;
      final padding = EdgeInsets.symmetric(
        horizontal: TokenSpacing.xl,
        vertical: landscape ? TokenSpacing.md : TokenSpacing.xl,
      );
      if (_actionsScroll(context)) {
        return SingleChildScrollView(
          padding: padding,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: TokenSpacing.xl,
            children: [
              _buildContent(constraints.maxHeight - padding.vertical),
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: TokenSpacing.md,
                children: widget.actions,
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
                child: _buildContent(constraints.maxHeight - padding.vertical),
              ),
            ),
          ),
          Padding(
            padding: padding.copyWith(top: landscape ? 0 : TokenSpacing.md),
            child: landscape
                ? Row(
                    spacing: TokenSpacing.md,
                    // The catch button has a hint above it.
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      for (final action in widget.actions)
                        Expanded(child: action),
                    ],
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: TokenSpacing.md,
                    children: widget.actions,
                  ),
          ),
        ],
      );
    },
  );
}

/// The scanned suit with the button that sends the catch.
///
/// The player slides the button up (#577). A tap sends nothing and shows a
/// plain button in its place, so a player who cannot slide can send with a
/// second tap. In large text the plain button always shows, because a slide
/// there is the same gesture as a scroll.
class ScanPreviewView extends StatefulWidget {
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
  State<ScanPreviewView> createState() => _ScanPreviewViewState();
}

class _ScanPreviewViewState extends State<ScanPreviewView> {
  /// The plain button ignores a press for this time after it shows, so a
  /// double tap on the slide sends nothing.
  static const _tapWait = Duration(milliseconds: 500);

  /// Whether the plain button shows. A repeat of a failed submission opens
  /// this view while it runs, and it has no slide to show.
  late bool _plain = widget.submitting;

  /// Whether a full slide sent the catch. The button is at the top then.
  bool _slid = false;
  Timer? _wait;

  @override
  void dispose() {
    _wait?.cancel();
    super.dispose();
  }

  void _showPlain() {
    _wait = Timer(_tapWait, () {});
    setState(() => _plain = true);
  }

  void _confirmSlide() {
    _slid = true;
    widget.onConfirm();
  }

  void _confirmPlain() {
    if (_wait?.isActive ?? false) {
      return;
    }
    widget.onConfirm();
  }

  @override
  Widget build(BuildContext context) {
    final preview = widget.preview;
    final submitting = widget.submitting;
    final theme = Theme.of(context);
    // A scanned suit is always available.
    final name = preview.fursuit.name ?? "";
    final bio = preview.fursuit.bio ?? "";
    final reportSubject = widget.reportSubject;
    final label = CatchStrings.catchSuit(name);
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
            widget.conventionName,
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
        if (_plain || _actionsScroll(context))
          TailTagButton(
            key: const Key("scan-confirm"),
            label: label,
            loading: submitting,
            onPressed: _confirmPlain,
          )
        else
          CatchSlide(
            label: label,
            sending: submitting,
            startsAtTop: _slid,
            onSlide: _confirmSlide,
            onSend: widget.onConfirm,
            onTap: _showPlain,
          ),
        TailTagButton(
          key: const Key("scan-again"),
          label: CatchStrings.scanAnother,
          variant: TailTagButtonVariant.secondary,
          onPressed: submitting ? null : widget.onScanAnother,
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
                  else
                    _suit(result, badge, fursuit),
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

  /// The photo of the suit and the [badge] below it. Only a new request or
  /// catch has the animation (#577 AC17).
  Widget _suit(
    ScanResult result,
    CatchRequestState badge,
    CatchFursuit? fursuit,
  ) {
    final photo = TailTagAvatar(
      name: fursuit?.name ?? "",
      kind: AvatarKind.fursuit,
      imageUrl: fursuit?.photoUrl?.toString(),
      size: AvatarSize.large,
    );
    final status = KeyedSubtree(
      key: const Key("scan-result-badge"),
      child: requestBadge(badge, CatchStrings.stateLabel(badge)),
    );
    return switch (result) {
      ScanResult.pending || ScanResult.approved => CatchCelebration(
        photo: photo,
        badge: status,
        burst: result == ScanResult.approved,
      ),
      _ => Column(
        mainAxisSize: MainAxisSize.min,
        spacing: TokenSpacing.md,
        children: [photo, status],
      ),
    };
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
