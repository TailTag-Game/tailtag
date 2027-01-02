import "dart:async";

import "package:flutter_riverpod/flutter_riverpod.dart";
import "package:material_ui/material_ui.dart";
import "package:tailtag_mobile/core/conventions/convention.dart";
import "package:tailtag_mobile/core/fursuits/fursuit.dart";
import "package:tailtag_mobile/core/ui/tokens.dart";
import "package:tailtag_mobile/core/ui/widgets/banner_scroll_top.dart";
import "package:tailtag_mobile/core/ui/widgets/focus_ring.dart";
import "package:tailtag_mobile/core/ui/widgets/grouped_list_card.dart";
import "package:tailtag_mobile/core/ui/widgets/row_icon.dart";
import "package:tailtag_mobile/core/ui/widgets/status_badge.dart";
import "package:tailtag_mobile/core/ui/widgets/tailtag_avatar.dart";
import "package:tailtag_mobile/core/ui/widgets/tailtag_button.dart";
import "package:tailtag_mobile/features/fursuits/fursuit_strings.dart";
import "package:tailtag_mobile/features/fursuits/suit_stats_controller.dart";
import "package:tailtag_mobile/features/fursuits/suit_status.dart";
import "package:tailtag_mobile/features/fursuits/suit_widgets.dart";
import "package:tailtag_mobile/features/fursuits/suits_controller.dart";
import "package:tailtag_mobile/features/reviews/pending_summary_controller.dart";
import "package:tailtag_mobile/features/reviews/review_entries.dart";
import "package:tailtag_mobile/features/reviews/review_strings.dart";

/// One suit: its photo, name, bio, badge, and counts with the button that
/// shows its tag, then its participation and catch session at the selected
/// convention, then its catch approval parts (#512). The pencil opens the
/// edit form.
class SuitDetailScreen extends ConsumerStatefulWidget {
  /// Creates the screen for suit [fursuitId] at [convention].
  const new({
    required this.convention,
    required this.fursuitId,
    required this.onEdit,
    required this.onOpenTag,
    required this.onOpenReview,
    super.key,
  });

  /// The selected convention, or null when none is selected. Then the screen
  /// shows no participation part (#653).
  final Convention? convention;

  /// The suit's server ID.
  final int fursuitId;

  /// Opens the edit form of the suit.
  final VoidCallback onEdit;

  /// Opens the tag screen of the suit.
  final VoidCallback onOpenTag;

  /// Opens the review screen of the suit (#512 AC5).
  final VoidCallback onOpenReview;

  @override
  ConsumerState<SuitDetailScreen> createState() => _SuitDetailScreenState();
}

class _SuitDetailScreenState extends ConsumerState<SuitDetailScreen> {
  @override
  void initState() {
    super.initState();
    _readSoon();
  }

  @override
  void didUpdateWidget(SuitDetailScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.convention?.id != widget.convention?.id) {
      _readSoon();
    }
  }

  /// A provider cannot change while a widget builds, so the read waits.
  void _readSoon() {
    scheduleMicrotask(() {
      if (mounted) {
        unawaited(_controller.read());
        unawaited(_readStats());
        // The counts decide whether the approval parts show, so this screen
        // reads them even while they are hidden (#512 AC30).
        unawaited(ref.read(pendingSummaryProvider.notifier).read());
      }
    });
  }

  SuitsController get _controller =>
      ref.read(suitsControllerProvider(widget.convention?.id).notifier);

  Future<void> _readStats() => ref.read(suitStatsProvider.notifier).read();

  void _snack(String text) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _toggleParticipation(bool next) async {
    if (!next) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => const _DeactivateDialog(),
      );
      if (confirmed != true || !mounted) {
        return;
      }
    }
    await _controller.setParticipation(widget.fursuitId, active: next);
  }

  Future<void> _toggleSession(bool next) async {
    // The owner can go back before the answer. The list shows the counts too,
    // so they must not depend on this screen.
    final stats = ref.read(suitStatsProvider.notifier);
    final done = await _controller.setCatchSession(
      widget.fursuitId,
      active: next,
    );
    if (done) {
      // A confirmed change can add a session.
      unawaited(stats.read());
    }
    if (done && !next && mounted) {
      _snack(FursuitStrings.sessionStopped);
    }
  }

  Future<void> _setApproval(bool automatic) async {
    final controller = _controller;
    await controller.setApprovalMode(
      widget.fursuitId,
      automatic ? CatchApprovalMode.automatic : CatchApprovalMode.manual,
    );
    // The selected convention can change during the save. The screen then shows
    // other suit data, which the result did not reach, so it reads again.
    if (mounted && _controller != controller) {
      unawaited(_controller.read());
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(suitsControllerProvider(widget.convention?.id));
    final stats = ref.watch(suitStatsProvider);
    final fursuit = state.fursuit(widget.fursuitId);
    final banner = suitsBanner(state, _controller.read);
    return Scaffold(
      appBar: AppBar(
        title: Text(
          fursuit?.name ?? FursuitStrings.mySuits,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        actions: [
          if (fursuit != null)
            IconButton(
              key: const Key("suit-edit"),
              icon: const Icon(Icons.edit_outlined),
              tooltip: FursuitStrings.editSuit,
              onPressed: widget.onEdit,
            ),
        ],
      ),
      body: SafeArea(
        // A write fails lower on the screen, so the banner scrolls into view
        // (#542).
        child: BannerScrollTop(
          banner: banner,
          child: RefreshIndicator(
            // The counts decide whether the approval parts show, so a pull
            // to refresh reads them too (#512 AC30).
            onRefresh: () => Future.wait([
              _controller.read(),
              _readStats(),
              ref.read(pendingSummaryProvider.notifier).read(),
            ]),
            child: ListView(
              key: const Key("suit-detail"),
              primary: true,
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.symmetric(vertical: TokenSpacing.lg),
              children: [
                if (banner != null) _inset(banner),
                // A suit that is not in the list yet can arrive with the read
                // that runs. The screen says "not found" only after the read.
                if (fursuit == null && state.reading)
                  const SuitsLoading()
                else if (fursuit == null && state.fursuits != null)
                  _inset(
                    Text(
                      FursuitStrings.suitMissing,
                      key: const Key("suit-missing"),
                      style: Theme.of(context).textTheme.bodyLarge,
                    ),
                  )
                else if (fursuit != null)
                  ..._content(context, state, stats, fursuit),
              ],
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _content(
    BuildContext context,
    SuitsState state,
    SuitStatsState stats,
    Fursuit fursuit,
  ) {
    final textTheme = Theme.of(context).textTheme;
    final convention = widget.convention;
    final write = state.writes[fursuit.id];
    final busy = write != null;
    return [
      _inset(
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: TokenSpacing.md,
          children: [
            Center(
              child: TailTagAvatar(
                name: fursuit.name,
                kind: AvatarKind.fursuit,
                imageUrl: fursuit.photoUrl.toString(),
                size: AvatarSize.large,
              ),
            ),
            Text(
              fursuit.name,
              key: const Key("suit-name"),
              textAlign: TextAlign.center,
              style: textTheme.titleLarge,
            ),
            if (fursuit.bio.isNotEmpty)
              Text(
                fursuit.bio,
                key: const Key("suit-bio"),
                textAlign: TextAlign.center,
                style: textTheme.bodyMedium,
              ),
            if (convention != null)
              Align(
                child: suitBadge(
                  badgeFor(state.activations[fursuit.id]),
                  key: const Key("suit-badge"),
                ),
              ),
            SuitStats(state: stats, fursuitId: fursuit.id),
            const SizedBox(height: TokenSpacing.xs),
            // The tag read creates the first tag, so this screen never reads
            // it.
            TailTagButton(
              key: const Key("suit-show-tag"),
              label: FursuitStrings.showTailTag,
              icon: Icons.qr_code_2,
              onPressed: fursuit.isEnabled ? widget.onOpenTag : null,
            ),
            if (!fursuit.isEnabled)
              Text(
                FursuitStrings.suitDisabled,
                key: const Key("suit-show-tag-disabled"),
                textAlign: TextAlign.center,
                style: textTheme.bodyMedium,
              ),
          ],
        ),
      ),
      if (convention != null)
        _inset(_atConvention(context, state, fursuit, convention)),
      // The approval parts hide while the server has no catch review
      // (#512 AC27).
      if (reviewAvailable(ref))
        _inset(
          GroupedListCard(
            title: ReviewStrings.approvalSection,
            children: [
              // The server accepts a mode change for a disabled suit too,
              // so the switch stays enabled (#512 AC7).
              FocusRing(
                child: SwitchListTile(
                  key: const Key("suit-approval"),
                  value: fursuit.approvalMode == CatchApprovalMode.automatic,
                  onChanged: busy
                      ? null
                      : (next) => unawaited(_setApproval(next)),
                  title: const Text(ReviewStrings.automatic),
                  subtitle: switchSubtitle(
                    pending: write == SuitWrite.approval,
                    text: fursuit.approvalMode == CatchApprovalMode.automatic
                        ? ReviewStrings.automaticHelp
                        : ReviewStrings.manualHelp,
                  ),
                ),
              ),
              ReviewEntry.suit(
                fursuitId: fursuit.id,
                onOpen: widget.onOpenReview,
              ),
            ],
          ),
        ),
    ];
  }

  /// The participation and the catch session of [fursuit] at [convention].
  Widget _atConvention(
    BuildContext context,
    SuitsState state,
    Fursuit fursuit,
    Convention convention,
  ) {
    final activation = state.activations[fursuit.id];
    final write = state.writes[fursuit.id];
    final busy = write != null;
    final now = DateTime.now();
    final participationReason = participationBlock(
      fursuit,
      convention,
      activation,
    );
    final sessionReason = sessionBlock(fursuit, convention, activation);
    final participating = activation?.isActive ?? false;
    final catchable = activation?.isCatchable ?? false;
    final session = activation?.session;
    final note = sessionNoteFor(activation);
    return GroupedListCard(
      title: FursuitStrings.atConvention(convention.name),
      children: [
        FocusRing(
          child: SwitchListTile(
            key: const Key("suit-participation"),
            secondary: _rowIcon(context, Icons.pets_outlined),
            value: participating,
            onChanged: busy || participationReason != null
                ? null
                : (next) => unawaited(_toggleParticipation(next)),
            title: const Text(FursuitStrings.participating),
            subtitle: switchSubtitle(
              pending: write == SuitWrite.participation,
              text: participationReason == null
                  ? FursuitStrings.participationHelp
                  : disabledReasonText(participationReason),
            ),
          ),
        ),
        // The session note belongs to its switch, so no divider sits
        // between them.
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            FocusRing(
              child: SwitchListTile(
                key: const Key("suit-session"),
                secondary: _rowIcon(context, Icons.qr_code_2),
                value: catchable,
                onChanged: busy || sessionReason != null
                    ? null
                    : (next) => unawaited(_toggleSession(next)),
                title: const Text(FursuitStrings.outForCatching),
                subtitle: switchSubtitle(
                  pending: write == SuitWrite.session,
                  text: switch ((sessionReason, catchable, session)) {
                    (final DisabledReason reason, _, _) => disabledReasonText(
                      reason,
                    ),
                    (null, true, final CatchSession live) =>
                      FursuitStrings.outUntil(
                        FursuitStrings.time(context, live.expiresAt, now),
                      ),
                    _ => FursuitStrings.sessionHelp,
                  },
                ),
              ),
            ),
            if (note != null)
              _SessionNote(
                text: switch (note.kind) {
                  SessionNoteKind.timedOut => FursuitStrings.sessionTimedOut(
                    FursuitStrings.time(context, note.at, now),
                  ),
                  SessionNoteKind.staffEnded =>
                    FursuitStrings.sessionStaffEnded(
                      FursuitStrings.time(context, note.at, now),
                    ),
                },
              ),
          ],
        ),
      ],
    );
  }

  /// The round icon of a switch row. At a large text scale the row has no
  /// icon, so that no word of its text breaks in the middle.
  static Widget? _rowIcon(BuildContext context, IconData icon) =>
      MediaQuery.textScalerOf(context).scale(1) >
          StatusBadge.maxBesideTitleTextScale
      ? null
      : RowIcon(icon);

  static Widget _inset(Widget child) => Padding(
    padding: const EdgeInsets.fromLTRB(
      TokenSpacing.xl,
      0,
      TokenSpacing.xl,
      TokenSpacing.lg,
    ),
    child: child,
  );
}

/// Why the newest catch session ended without the owner, in a box with a clock
/// icon.
class _SessionNote extends StatelessWidget {
  const new({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = theme.colorScheme.onSurfaceVariant;
    final style = theme.textTheme.bodyMedium?.copyWith(color: color);
    // The icon is centered on the first line of text at any text scale.
    final lineHeight =
        MediaQuery.textScalerOf(context).scale(style?.fontSize ?? 14) *
        (style?.height ?? 1);
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        TokenSpacing.lg,
        TokenSpacing.xs,
        TokenSpacing.lg,
        TokenSpacing.lg,
      ),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: theme.colorScheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(TokenRadius.medium),
        ),
        child: Padding(
          padding: const EdgeInsets.all(TokenSpacing.md),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: TokenSpacing.sm,
            children: [
              SizedBox(
                height: lineHeight,
                child: Icon(
                  Icons.schedule_outlined,
                  size: TokenSize.iconSmall,
                  color: color,
                ),
              ),
              // Its own node, so it reads after its switch.
              Expanded(
                child: Semantics(
                  container: true,
                  child: Text(
                    text,
                    key: const Key("suit-session-note"),
                    style: style,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DeactivateDialog extends StatelessWidget {
  const new();

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text(FursuitStrings.deactivateTitle),
      content: const Text(FursuitStrings.deactivateBody),
      actions: [
        TailTagButton(
          key: const Key("deactivate-cancel"),
          label: FursuitStrings.cancel,
          variant: TailTagButtonVariant.secondaryText,
          onPressed: () => Navigator.of(context).pop(false),
        ),
        TailTagButton(
          key: const Key("deactivate-confirm"),
          label: FursuitStrings.deactivateConfirm,
          variant: TailTagButtonVariant.destructive,
          onPressed: () => Navigator.of(context).pop(true),
        ),
      ],
    );
  }
}
