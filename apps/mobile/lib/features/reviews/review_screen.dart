import "dart:async";

import "package:flutter_riverpod/flutter_riverpod.dart";
import "package:material_ui/material_ui.dart";
import "package:tailtag_mobile/core/catches/catch_models.dart";
import "package:tailtag_mobile/core/conventions/convention.dart";
import "package:tailtag_mobile/core/reports/report_models.dart";
import "package:tailtag_mobile/core/reports/report_sheet.dart";
import "package:tailtag_mobile/core/reports/report_strings.dart";
import "package:tailtag_mobile/core/session/player_scope.dart";
import "package:tailtag_mobile/core/session/section_open_signal.dart";
import "package:tailtag_mobile/core/ui/delayed_visibility.dart";
import "package:tailtag_mobile/core/ui/generic_error.dart";
import "package:tailtag_mobile/core/ui/tailtag_theme.dart";
import "package:tailtag_mobile/core/ui/tokens.dart";
import "package:tailtag_mobile/core/ui/ui_strings.dart";
import "package:tailtag_mobile/core/ui/widgets/banner_scroll_top.dart";
import "package:tailtag_mobile/core/ui/widgets/empty_state.dart";
import "package:tailtag_mobile/core/ui/widgets/status_badge.dart";
import "package:tailtag_mobile/core/ui/widgets/status_banner.dart";
import "package:tailtag_mobile/core/ui/widgets/tailtag_button.dart";
import "package:tailtag_mobile/features/catches/catch_strings.dart";
import "package:tailtag_mobile/features/catches/request_list.dart";
import "package:tailtag_mobile/features/reviews/review_controller.dart";
import "package:tailtag_mobile/features/reviews/review_strings.dart";

/// The requests on the owner's suits in every open review window: the ones
/// that wait first, then the reviewed ones (#512, #639).
class ReviewScreen extends StatelessWidget {
  /// Creates the screen for the selected [convention]. A non-null
  /// [fursuitId] shows only that suit's requests.
  const new({
    required this.convention,
    required this.onReloadHome,
    this.fursuitId,
    super.key,
  });

  /// The selected convention of the home, or null when none is selected.
  final Convention? convention;

  /// The suit filter, or null for every suit.
  final int? fursuitId;

  /// Reads the home state again.
  final VoidCallback onReloadHome;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text(ReviewStrings.suitRequests)),
      body: SafeArea(
        child: ReviewListView(
          convention: convention,
          fursuitId: fursuitId,
          onReloadHome: onReloadHome,
        ),
      ),
    );
  }
}

/// The scrollable incoming review list, reused by both [ReviewScreen] and the
/// consolidated Requests hub.
class ReviewListView extends ConsumerStatefulWidget {
  /// Creates the list for [convention] and optional [fursuitId].
  const new({
    required this.convention,
    required this.onReloadHome,
    this.fursuitId,
    super.key,
  });

  /// The selected convention of the home, or null when none is selected.
  final Convention? convention;

  /// The suit filter, or null for every suit.
  final int? fursuitId;

  /// Reads the home state again.
  final VoidCallback onReloadHome;

  @override
  ConsumerState<ReviewListView> createState() => _ReviewListViewState();
}

class _ReviewListViewState extends ConsumerState<ReviewListView> {
  int _seenIneligibleEvents = 0;

  ReviewController get _controller =>
      ref.read(reviewControllerProvider(widget.fursuitId).notifier);

  @override
  void initState() {
    super.initState();
    final provider = reviewControllerProvider(widget.fursuitId);
    _seenIneligibleEvents = ref.read(provider.exists)
        ? ref.read(provider).ineligibleEvents
        : 0;
    _readSoon();
  }

  @override
  void didUpdateWidget(ReviewListView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.convention?.id != widget.convention?.id ||
        oldWidget.fursuitId != widget.fursuitId) {
      _readSoon();
    }
  }

  /// A provider cannot change while a widget builds, so the read waits.
  void _readSoon() {
    scheduleMicrotask(() {
      if (mounted) {
        unawaited(_controller.read());
      }
    });
  }

  void _snack(String text) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _approve(OwnerCatchRequest request) async {
    if (await _controller.approve(request) && mounted) {
      _snack(ReviewStrings.approved);
    }
  }

  /// Declines [request] at once. With [block], it also blocks the player,
  /// and a request that is already declined stays declined (#639 G2, G9).
  Future<void> _decline(
    OwnerCatchRequest request, {
    required bool block,
  }) async {
    final controller = _controller;
    final messenger = ScaffoldMessenger.of(context);
    // Undo belongs to this player. After sign-out or an account change it
    // does nothing (#512 AC34).
    final scope = ref.read(playerScopeProvider);
    // The undo time starts when the app sends the decline. The server's
    // `declined_at` is later, so undo never shows after the server's limit,
    // whatever the device clock says (#512 G4).
    final window = block ? null : UndoWindow.start();
    final done = await controller.decline(request, block: block);
    if (!done) {
      window?.cancel();
      return;
    }
    if (window == null) {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(content: Text(ReviewStrings.blockedDone)),
        );
      return;
    }
    window.show(
      messenger,
      onUndo: () {
        if (scope.isActive) {
          unawaited(controller.undo(request.id));
        }
      },
    );
  }

  Future<void> _restore(OwnerCatchRequest request) async {
    if (await _controller.restore(request) && mounted) {
      _snack(ReviewStrings.restored);
    }
  }

  Future<void> _unblock(OwnerCatchRequest request) async {
    if (await _controller.unblock(request) && mounted) {
      _snack(ReviewStrings.unblocked);
    }
  }

  @override
  Widget build(BuildContext context) {
    final provider = reviewControllerProvider(widget.fursuitId);
    // Only `ref.watch` subscribes to `reviewControllerProvider` so
    // `TickerMode(enabled: false)` on an inactive shell tab pauses it (#572).
    if (widget.fursuitId == null) {
      ref
        ..listen(
          sectionOpenSignalProvider(OpenSection.requests),
          (_, _) => _readSoon(),
        )
        ..listen(
          sectionOpenSignalProvider(OpenSection.requestsReceived),
          (_, _) => _readSoon(),
        );
    }
    final state = ref.watch(provider);
    if (state.ineligibleEvents > _seenIneligibleEvents) {
      scheduleMicrotask(widget.onReloadHome);
    }
    _seenIneligibleEvents = state.ineligibleEvents;
    final controller = _controller;
    final requests = state.requests;
    final newest = requests == null ? const <int>{} : _newestOfTrio(requests);
    final banner = _banner(state, controller.read);
    // An action fails lower in the list, so the banner scrolls into view
    // (#542).
    return BannerScrollTop(
      banner: banner,
      child: RefreshIndicator(
        onRefresh: controller.read,
        child: ListView(
          key: const Key("review-list"),
          primary: true,
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.symmetric(vertical: TokenSpacing.lg),
          children: [
            if (banner != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  TokenSpacing.xl,
                  0,
                  TokenSpacing.xl,
                  TokenSpacing.lg,
                ),
                child: banner,
              ),
            if (requests == null && state.reading)
              const DelayedVisibility(
                child: Padding(
                  padding: EdgeInsets.all(TokenSpacing.xl),
                  child: Center(
                    child: CircularProgressIndicator(
                      semanticsLabel: UiStrings.loading,
                    ),
                  ),
                ),
              )
            else if (requests != null && requests.isEmpty)
              const Padding(
                padding: EdgeInsets.all(TokenSpacing.xl),
                child: EmptyState(
                  key: Key("review-empty"),
                  icon: Icons.inbox_outlined,
                  title: ReviewStrings.empty,
                  body: ReviewStrings.emptyBody,
                ),
              )
            else if (requests != null)
              ...requestGroups(
                requests: requests,
                selectedConventionId: widget.convention?.id,
                conventions: state.conventions,
                texts: (
                  keyPrefix: "review",
                  waiting: ReviewStrings.waitingGroup,
                  until: ReviewStrings.reviewUntil,
                  untilInstant: ReviewStrings.reviewUntilInstant,
                ),
                card: (request) => _ReviewCard(
                  key: Key("review-row-${request.id}"),
                  request: request,
                  conventionName:
                      state.conventions[request.conventionId]?.name ??
                      CatchStrings.otherConvention,
                  newest: newest.contains(request.id),
                  acting: state.acting,
                  onApprove: () => unawaited(_approve(request)),
                  onDecline: ({required block}) =>
                      unawaited(_decline(request, block: block)),
                  onRestore: () => unawaited(_restore(request)),
                  onUnblock: () => unawaited(_unblock(request)),
                ),
              ),
          ],
        ),
      ),
    );
  }

  /// The IDs of the newest row of each player, suit, and convention. The
  /// server order is newest first, so a trio's first row is its newest.
  static Set<int> _newestOfTrio(List<OwnerCatchRequest> requests) {
    final seen = <({String handle, int fursuitId, int conventionId})>{};
    return {
      for (final request in requests)
        if (seen.add(request.trio)) request.id,
    };
  }

  StatusBanner? _banner(ReviewState state, Future<void> Function() onTryAgain) {
    final failure = state.readFailure;
    if (failure != null) {
      return StatusBanner(
        key: const Key("review-banner"),
        tone: StatusTone.error,
        message: (genericErrorFor(failure) ?? GenericError.unknown).message,
        actionLabel: UiStrings.tryAgain,
        actionLoading: state.reading,
        onAction: () => unawaited(onTryAgain()),
      );
    }
    final banner = state.banner;
    if (banner == null) {
      return null;
    }
    final (tone, message) = switch (banner) {
      ReviewBanner.serviceOff => (StatusTone.warning, ReviewStrings.serviceOff),
      ReviewBanner.ineligible || ReviewBanner.apiAccess => (
        StatusTone.error,
        GenericError.unknown.message,
      ),
      ReviewBanner.changed => (StatusTone.warning, ReviewStrings.changed),
      ReviewBanner.paused => (StatusTone.warning, ReviewStrings.paused),
      ReviewBanner.alreadyCaught => (
        StatusTone.warning,
        ReviewStrings.alreadyCaught,
      ),
      ReviewBanner.cannotRestore => (
        StatusTone.warning,
        ReviewStrings.cannotRestore,
      ),
      ReviewBanner.tooLateToUndo => (
        StatusTone.warning,
        ReviewStrings.tooLateToUndo,
      ),
      ReviewBanner.gone => (StatusTone.warning, ReviewStrings.gone),
      ReviewBanner.unknown => (StatusTone.warning, ReviewStrings.unknown),
      ReviewBanner.failed => (
        StatusTone.error,
        (switch (state.failure) {
                  null => null,
                  final failure => genericErrorFor(failure),
                } ??
                GenericError.unknown)
            .message,
      ),
    };
    return StatusBanner(
      key: const Key("review-banner"),
      tone: tone,
      message: message,
      actionLabel: UiStrings.tryAgain,
      actionLoading: state.reading,
      onAction: () => unawaited(onTryAgain()),
    );
  }
}

/// The undo time of one ordinary decline, and its snackbar (#512 AC19).
///
/// It starts when the app sends the decline and ends [undoLimit] later.
/// The snackbar sets `persist: false`, because Flutter keeps a snackbar
/// with an action open by default. At the end of the time, the window
/// closes its own snackbar, unless a newer snackbar already replaced it.
final class UndoWindow {
  /// Starts the time now.
  new start() {
    _timer = Timer(undoLimit, _end);
  }

  late final Timer _timer;
  bool _ended = false;
  ScaffoldFeatureController<SnackBar, SnackBarClosedReason>? _snack;
  bool _snackClosed = false;

  /// Stops the time without a snackbar.
  void cancel() => _timer.cancel();

  /// Shows the decline snackbar on [messenger]. While the time runs, it
  /// has an "Undo" action that calls [onUndo].
  ///
  /// It removes the current snackbar at once, with no exit animation, so
  /// the undo snackbar shows first and never waits in the queue while its
  /// time runs.
  void show(ScaffoldMessengerState messenger, {required VoidCallback onUndo}) {
    messenger.removeCurrentSnackBar();
    if (_ended) {
      messenger.showSnackBar(
        const SnackBar(content: Text(ReviewStrings.declined)),
      );
      return;
    }
    final snack = messenger.showSnackBar(
      SnackBar(
        key: const Key("review-undo-snackbar"),
        content: const Text(ReviewStrings.declined),
        persist: false,
        duration: undoLimit,
        action: SnackBarAction(
          key: const Key("review-undo"),
          label: ReviewStrings.undo,
          onPressed: () {
            if (!_ended) {
              onUndo();
            }
          },
        ),
      ),
    );
    _snack = snack;
    unawaited(snack.closed.then((_) => _snackClosed = true));
  }

  void _end() {
    _ended = true;
    final snack = _snack;
    if (snack != null && !_snackClosed) {
      snack.close();
    }
  }
}

class _ReviewCard extends StatelessWidget {
  const new({
    required this.request,
    required this.conventionName,
    required this.newest,
    required this.acting,
    required this.onApprove,
    required this.onDecline,
    required this.onRestore,
    required this.onUnblock,
    super.key,
  });

  final OwnerCatchRequest request;
  final String conventionName;

  /// Whether this is the newest row of its player, suit, and convention.
  final bool newest;
  final ({int id, ReviewAction action})? acting;
  final VoidCallback onApprove;
  final void Function({required bool block}) onDecline;
  final VoidCallback onRestore;
  final VoidCallback onUnblock;

  @override
  Widget build(BuildContext context) {
    final player = request.player;
    final playerHandle = player.available ? player.handle : null;
    final playerName = player.displayName;
    final name = playerName ?? ReviewStrings.unavailablePlayer;
    final handle = playerHandle == null
        ? null
        : ReviewStrings.handle(playerHandle);
    // The owner's own suit is always available.
    final suitName = request.fursuit.name ?? "";
    final time = CatchStrings.instant(context, request.requestedAt);
    final stateLabel = ReviewStrings.stateLabel(request.state);
    final pending = request.isPending;
    final declines = request.priorDeclineCount > 0
        ? ReviewStrings.priorDeclines(request.priorDeclineCount)
        : null;
    final paused = pending && request.approvalPaused;
    // Actions that the server would refuse do not show (#512 AC22, AC23).
    final declined = newest && request.state == CatchRequestState.declined;
    final canUnblock = newest && request.playerBlocked;
    final busy = acting != null;
    bool running(ReviewAction action) =>
        acting?.id == request.id && acting?.action == action;

    final secondary = [
      if (declined)
        TailTagButton(
          key: Key("review-restore-${request.id}"),
          label: ReviewStrings.restore,
          semanticsLabel: ReviewStrings.restoreFor(playerName, suitName),
          variant: TailTagButtonVariant.secondary,
          loading: running(ReviewAction.restore),
          onPressed: busy ? null : onRestore,
        ),
      if (canUnblock)
        TailTagButton(
          key: Key("review-unblock-${request.id}"),
          label: ReviewStrings.removeBlock,
          semanticsLabel: ReviewStrings.removeBlockFor(playerName, suitName),
          variant: TailTagButtonVariant.secondary,
          loading: running(ReviewAction.unblock),
          onPressed: busy ? null : onUnblock,
        ),
    ];

    final blockHelp = ReviewStrings.blockHelp(suitName, conventionName);
    final block = pending
        ? (
            key: Key("review-decline-block-${request.id}"),
            label: ReviewStrings.declineAndBlock,
            semanticsLabel: ReviewStrings.declineAndBlockFor(
              playerName,
              suitName,
            ),
          )
        : declined && !request.playerBlocked
        ? (
            key: Key("review-block-${request.id}"),
            label: ReviewStrings.blockPlayer,
            semanticsLabel: ReviewStrings.blockPlayerFor(playerName, suitName),
          )
        : null;

    return RequestCard(
      suitName: suitName,
      photoUrl: request.fursuit.photoUrl?.toString(),
      title: name,
      details: [
        if (handle == null) suitName else "$handle · $suitName",
        time,
        ?declines,
      ],
      badges: [
        requestBadge(request.state, stateLabel),
        if (request.playerBlocked)
          StatusBadge(
            key: Key("review-blocked-${request.id}"),
            tone: StatusTone.warning,
            icon: Icons.block_outlined,
            label: ReviewStrings.blocked,
          ),
      ],
      // One semantics node joins every fact about the request (#512 AC32).
      semanticsLabel: [
        name,
        ?handle,
        suitName,
        conventionName,
        time,
        stateLabel,
        ?declines,
        if (request.playerBlocked) ReviewStrings.blocked,
        if (paused) ReviewStrings.paused,
      ].join(", "),
      note: paused
          ? Text(
              ReviewStrings.paused,
              key: Key("review-paused-${request.id}"),
              style: Theme.of(context).textTheme.bodyMedium,
            )
          : null,
      menu: block == null && handle == null
          ? null
          : _CardMenu(
              // A player that is not available has no report action.
              key: Key(
                handle == null
                    ? "review-menu-${request.id}"
                    : "report-menu-review-${request.id}",
              ),
              tooltip: ReportStrings.moreFor(handle ?? name),
              items: [
                if (block != null)
                  PopupMenuItem(
                    key: block.key,
                    value: () => onDecline(block: true),
                    enabled: !busy,
                    child: Semantics(
                      label: "${block.semanticsLabel}. $blockHelp",
                      excludeSemantics: true,
                      child: _MenuText(
                        title: block.label,
                        help: blockHelp,
                        enabled: !busy,
                      ),
                    ),
                  ),
                if (handle != null)
                  PopupMenuItem(
                    value: () => unawaited(
                      showReportSheet(
                        context,
                        ReportSubject.playerFromRequest(request.id),
                      ),
                    ),
                    child: Semantics(
                      label: ReportStrings.reportNamed(handle),
                      excludeSemantics: true,
                      child: const Text(ReportStrings.reportPlayer),
                    ),
                  ),
              ],
            ),
      actions: [
        if (pending)
          RequestActionPair(
            start: TailTagButton(
              key: Key("review-decline-${request.id}"),
              label: ReviewStrings.decline,
              semanticsLabel: ReviewStrings.declineFor(playerName, suitName),
              variant: TailTagButtonVariant.secondary,
              loading: running(ReviewAction.decline),
              onPressed: busy ? null : () => onDecline(block: false),
            ),
            end: TailTagButton(
              key: Key("review-approve-${request.id}"),
              label: ReviewStrings.approve,
              semanticsLabel: ReviewStrings.approveFor(playerName, suitName),
              loading: running(ReviewAction.approve),
              onPressed: busy || paused ? null : onApprove,
            ),
          ),
        if (secondary.isNotEmpty)
          Wrap(
            alignment: WrapAlignment.end,
            spacing: TokenSpacing.lg,
            runSpacing: TokenSpacing.lg,
            children: secondary,
          ),
      ],
    );
  }
}

/// The three-dot menu of a card. A double press on the dots only closes it.
///
/// The menu opens below the dots. Near the bottom of the screen, it has no
/// room there and covers them, so the second press lands on an item. Each
/// item ignores a press for [doublePressTime] after the menu opens (#639).
class _CardMenu extends StatefulWidget {
  const new({required this.tooltip, required this.items, super.key});

  /// How long after the opening a press can still be a second press.
  static const Duration doublePressTime = Duration(milliseconds: 500);

  final String tooltip;

  /// The items. The value of each one runs its action.
  final List<PopupMenuEntry<VoidCallback>> items;

  @override
  State<_CardMenu> createState() => _CardMenuState();
}

class _CardMenuState extends State<_CardMenu> {
  Timer? _doublePress;

  @override
  void dispose() {
    _doublePress?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => PopupMenuButton<VoidCallback>(
    icon: Icon(Icons.adaptive.more),
    position: PopupMenuPosition.under,
    tooltip: widget.tooltip,
    onOpened: () {
      _doublePress?.cancel();
      _doublePress = Timer(_CardMenu.doublePressTime, () {});
    },
    onSelected: (run) {
      if (!(_doublePress?.isActive ?? false)) {
        run();
      }
    },
    itemBuilder: (_) => widget.items,
  );
}

/// A menu item with a help text below its title.
class _MenuText extends StatelessWidget {
  const new({required this.title, required this.help, required this.enabled});

  final String title;
  final String help;

  /// Whether the item can run. When not, the help text takes the disabled
  /// color of the item too.
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: TokenSpacing.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        spacing: TokenSpacing.xs,
        children: [
          Text(title),
          Text(
            help,
            style: theme.textTheme.bodySmall?.copyWith(
              color: enabled
                  ? theme.colorScheme.onSurfaceVariant
                  : DefaultTextStyle.of(context).style.color,
            ),
          ),
        ],
      ),
    );
  }
}
