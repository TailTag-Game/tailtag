import "dart:async";

import "package:flutter_riverpod/flutter_riverpod.dart";
import "package:material_ui/material_ui.dart";
import "package:tailtag_mobile/core/catches/catch_models.dart";
import "package:tailtag_mobile/core/conventions/convention.dart";
import "package:tailtag_mobile/core/reports/report_menu_button.dart";
import "package:tailtag_mobile/core/reports/report_models.dart";
import "package:tailtag_mobile/core/session/section_open_signal.dart";
import "package:tailtag_mobile/core/ui/delayed_visibility.dart";
import "package:tailtag_mobile/core/ui/generic_error.dart";
import "package:tailtag_mobile/core/ui/tailtag_theme.dart";
import "package:tailtag_mobile/core/ui/tokens.dart";
import "package:tailtag_mobile/core/ui/ui_strings.dart";
import "package:tailtag_mobile/core/ui/widgets/banner_scroll_top.dart";
import "package:tailtag_mobile/core/ui/widgets/empty_state.dart";
import "package:tailtag_mobile/core/ui/widgets/status_banner.dart";
import "package:tailtag_mobile/core/ui/widgets/tailtag_button.dart";
import "package:tailtag_mobile/core/ui/widgets/tailtag_tabs.dart";
import "package:tailtag_mobile/features/catches/catch_strings.dart";
import "package:tailtag_mobile/features/catches/request_list.dart";
import "package:tailtag_mobile/features/catches/requests_controller.dart";
import "package:tailtag_mobile/features/reviews/pending_summary_controller.dart";
import "package:tailtag_mobile/features/reviews/review_screen.dart";

/// Which side of the consolidated Requests hub is active.
enum RequestsTab {
  /// Incoming catch requests on the player's fursuits.
  received,

  /// Outgoing catch requests the player submitted.
  sent,
}

/// Consolidated catch requests hub: incoming owner reviews (`Received`) and
/// the player's own outgoing catch requests (`Sent`).
class RequestsScreen extends ConsumerStatefulWidget {
  /// Creates the consolidated requests screen for [convention].
  const new({
    required this.convention,
    required this.onReloadHome,
    required this.onScan,
    required this.onSelectTab,
    this.requestedTab,
    super.key,
  });

  /// The selected convention of the home, or null when none is selected.
  final Convention? convention;

  /// Reads the home state again.
  final VoidCallback onReloadHome;

  /// Opens the scanner from the Sent empty state.
  final VoidCallback onScan;

  /// Synchronizes the route URI when the player switches tabs, so
  /// direct entries from Home or Scanner can reapply their target tab later.
  final ValueChanged<RequestsTab> onSelectTab;

  /// Explicit target tab from a route query parameter, or null for the smart
  /// default.
  final RequestsTab? requestedTab;

  @override
  ConsumerState<RequestsScreen> createState() => _RequestsScreenState();
}

class _RequestsScreenState extends ConsumerState<RequestsScreen>
    with SingleTickerProviderStateMixin {
  /// The tab that a link or the player chose, or null for the default.
  RequestsTab? _chosen;

  /// The default tab, or null while the pending count is not known.
  RequestsTab? _default;

  /// Whether [_default] stays. After that, a review or a new count never
  /// moves the owner to the other tab while the section shows (#639 G4).
  bool _defaultKept = false;

  /// Whether the player pressed Sent. Then a return keeps Sent.
  bool _pressedSent = false;

  late final TabController _tabs;

  RequestsTab get _active => _chosen ?? _default ?? RequestsTab.sent;

  @override
  void initState() {
    super.initState();
    _chosen = widget.requestedTab;
    _pickDefault(ref.read(pendingSummaryProvider), fresh: false);
    _tabs = TabController(
      length: RequestsTab.values.length,
      initialIndex: _active.index,
      vsync: this,
    );
    // A provider cannot change while a widget builds, so the read waits.
    scheduleMicrotask(() {
      if (mounted) {
        unawaited(ref.read(pendingSummaryProvider.notifier).read());
      }
    });
    _readSentSoon();
  }

  @override
  void didUpdateWidget(RequestsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.requestedTab != null &&
        widget.requestedTab != oldWidget.requestedTab) {
      _chosen = widget.requestedTab;
      // A press on Received changes the link too.
      if (_chosen == RequestsTab.received) {
        _pressedSent = false;
      }
      _tabs.index = _active.index;
    }
    if (oldWidget.convention?.id != widget.convention?.id) {
      _readSentSoon();
    }
  }

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  /// Picks the default tab from [state]. A count of 0 from before the screen
  /// opened can be old, so only a [fresh] 0 keeps Sent.
  void _pickDefault(PendingSummaryState state, {required bool fresh}) {
    final summary = state.summary;
    if (_defaultKept || summary == null) {
      return;
    }
    final waiting = summary.pendingCount > 0;
    _default = waiting ? RequestsTab.received : RequestsTab.sent;
    _defaultKept = fresh || waiting;
  }

  /// Picks the default tab again when the player returns from another
  /// section. It can move the player only from Sent to Received.
  void _pickOnReturn() {
    if (_active == RequestsTab.received || _pressedSent) {
      return;
    }
    setState(() {
      _chosen = null;
      _default = null;
      _defaultKept = false;
      _pickDefault(ref.read(pendingSummaryProvider), fresh: false);
      _tabs.index = _active.index;
    });
  }

  /// A touch on the list means that the player uses it, so a late count
  /// cannot replace it.
  void _keepDefault() {
    _default = _active;
    _defaultKept = true;
  }

  /// Reads the sent requests for the count on their tab. The Sent list reads
  /// them itself when it shows. A banner that waits there for the player
  /// stops this read, because a good read can clear it (#543).
  void _readSentSoon() {
    scheduleMicrotask(() {
      if (!mounted ||
          _active != RequestsTab.received ||
          !ref.read(pendingSummaryProvider).available ||
          (ref.read(requestsControllerProvider.exists) &&
              ref.read(requestsControllerProvider).banner != null)) {
        return;
      }
      unawaited(ref.read(requestsControllerProvider.notifier).read());
    });
  }

  void _select(RequestsTab tab) {
    if (tab == RequestsTab.sent) {
      _pressedSent = true;
    }
    // A press on the default tab is a choice too, so a late count cannot
    // move the player away from it.
    if (tab == _chosen) {
      return;
    }
    setState(() => _chosen = tab);
    widget.onSelectTab(tab);
  }

  @override
  Widget build(BuildContext context) {
    ref
      ..listen(
        sectionOpenSignalProvider(OpenSection.requestsReturned),
        (_, _) => _pickOnReturn(),
      )
      ..listen(pendingSummaryProvider, (_, next) {
        if (!_defaultKept) {
          setState(() {
            _pickDefault(next, fresh: true);
            _tabs.index = _active.index;
          });
        }
      })
      ..listen(
        sectionOpenSignalProvider(OpenSection.requests),
        (_, _) => _readSentSoon(),
      )
      ..listen(
        sectionOpenSignalProvider(OpenSection.requestsReceived),
        (_, _) => _readSentSoon(),
      );
    final pendingState = ref.watch(pendingSummaryProvider);
    final canReview = pendingState.available;
    final pendingCount = pendingState.summary?.pendingCount ?? 0;
    final sentCount = ref.watch(sentPendingCountProvider);
    // The player has no requests to review while the server has no review.
    final active = canReview ? _active : RequestsTab.sent;

    return Scaffold(
      appBar: AppBar(
        title: const Text(CatchStrings.navRequests),
        // The tabs sit between the bar and the list, so the bar keeps the
        // color of the tabs while the list scrolls.
        notificationPredicate: canReview
            ? (_) => false
            : defaultScrollNotificationPredicate,
      ),
      body: SafeArea(
        child: Column(
          children: [
            if (canReview)
              TailTagTabs(
                key: const Key("requests-tabs"),
                controller: _tabs,
                onTap: (index) => _select(RequestsTab.values[index]),
                tabs: [
                  (
                    label: CatchStrings.requestsReceived,
                    count: pendingCount > 0 ? pendingCount : null,
                  ),
                  (
                    label: CatchStrings.requestsSent,
                    count: sentCount > 0 ? sentCount : null,
                  ),
                ],
              ),
            Expanded(
              child: Listener(
                onPointerDown: (_) => _keepDefault(),
                child: active == RequestsTab.received
                    ? ReviewListView(
                        convention: widget.convention,
                        onReloadHome: widget.onReloadHome,
                      )
                    : _SentRequestsList(
                        convention: widget.convention,
                        onReloadHome: widget.onReloadHome,
                        onScan: widget.onScan,
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The scrollable Sent requests list inside the Requests hub.
///
/// Keeping it as its own widget lets `requestsControllerProvider` pause when
/// the Received tab is shown (#572).
class _SentRequestsList extends ConsumerStatefulWidget {
  const new({
    required this.convention,
    required this.onReloadHome,
    required this.onScan,
  });

  final Convention? convention;
  final VoidCallback onReloadHome;
  final VoidCallback onScan;

  @override
  ConsumerState<_SentRequestsList> createState() => _SentRequestsListState();
}

class _SentRequestsListState extends ConsumerState<_SentRequestsList> {
  int _seenIneligibleEvents = 0;

  @override
  void initState() {
    super.initState();
    _seenIneligibleEvents = ref.read(requestsControllerProvider.exists)
        ? ref.read(requestsControllerProvider).ineligibleEvents
        : 0;
    _readSoon();
  }

  @override
  void didUpdateWidget(_SentRequestsList oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.convention?.id != widget.convention?.id) {
      _readSoon();
    }
  }

  /// A provider cannot change while a widget builds, so the read waits.
  void _readSoon() {
    scheduleMicrotask(() {
      if (mounted) {
        unawaited(ref.read(requestsControllerProvider.notifier).read());
      }
    });
  }

  Future<void> _withdraw(PlayerCatchRequest request) async {
    final controller = ref.read(requestsControllerProvider.notifier);
    final done = await showDialog<bool>(
      context: context,
      builder: (context) =>
          _WithdrawDialog(onConfirm: () => controller.withdraw(request)),
    );
    if ((done ?? false) && mounted) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(const SnackBar(content: Text(CatchStrings.withdrawn)));
    }
  }

  @override
  Widget build(BuildContext context) {
    // Only `ref.watch` subscribes to `requestsControllerProvider` so
    // `TickerMode(enabled: false)` on an inactive shell tab pauses it (#572).
    ref.listen(
      sectionOpenSignalProvider(OpenSection.requests),
      (_, _) => _readSoon(),
    );
    final state = ref.watch(requestsControllerProvider);
    if (state.ineligibleEvents > _seenIneligibleEvents) {
      scheduleMicrotask(widget.onReloadHome);
    }
    _seenIneligibleEvents = state.ineligibleEvents;
    final controller = ref.read(requestsControllerProvider.notifier);
    final requests = state.requests;
    final banner = _banner(state, controller.read);
    // A withdrawal fails lower in the list, so the banner scrolls into view
    // (#542).
    return BannerScrollTop(
      banner: banner,
      child: RefreshIndicator(
        onRefresh: controller.read,
        child: ListView(
          key: const Key("requests-list"),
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
              Padding(
                padding: const EdgeInsets.all(TokenSpacing.xl),
                child: EmptyState(
                  key: const Key("requests-empty"),
                  icon: Icons.inbox_outlined,
                  title: CatchStrings.requestsEmpty,
                  body: widget.convention == null
                      ? CatchStrings.chooseConventionFirst
                      : CatchStrings.requestsEmptyBody,
                  action: widget.convention?.catchingOpen ?? false
                      ? TailTagButton(
                          key: const Key("requests-empty-scan"),
                          label: CatchStrings.scanTag,
                          icon: Icons.qr_code_scanner,
                          onPressed: widget.onScan,
                        )
                      : null,
                ),
              )
            else if (requests != null)
              ...requestGroups(
                requests: requests,
                selectedConventionId: widget.convention?.id,
                conventions: state.conventions,
                texts: (
                  keyPrefix: "requests",
                  waiting: CatchStrings.waitingGroup,
                  until: CatchStrings.reviewUntil,
                  untilInstant: CatchStrings.reviewUntilInstant,
                ),
                card: (request) => _SentCard(
                  key: Key("request-row-${request.id}"),
                  request: request,
                  withdrawing: state.withdrawing == request.id,
                  onWithdraw: state.withdrawing == null
                      ? () => unawaited(_withdraw(request))
                      : null,
                ),
              ),
          ],
        ),
      ),
    );
  }

  StatusBanner? _banner(
    RequestsState state,
    Future<void> Function() onTryAgain,
  ) {
    final failure = state.readFailure;
    if (failure != null) {
      return StatusBanner(
        key: const Key("requests-banner"),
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
      RequestsBanner.serviceOff => (
        StatusTone.warning,
        CatchStrings.requestsOff,
      ),
      RequestsBanner.ineligible => (StatusTone.error, CatchStrings.ineligible),
      RequestsBanner.apiAccess => (
        StatusTone.error,
        GenericError.unknown.message,
      ),
      RequestsBanner.changed => (
        StatusTone.warning,
        CatchStrings.requestChanged,
      ),
      RequestsBanner.gone => (StatusTone.warning, CatchStrings.requestGone),
      RequestsBanner.withdrawUnknown => (
        StatusTone.warning,
        CatchStrings.withdrawUnknown,
      ),
      RequestsBanner.withdrawFailed => (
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
      key: const Key("requests-banner"),
      tone: tone,
      message: message,
      actionLabel: UiStrings.tryAgain,
      actionLoading: state.reading,
      onAction: () => unawaited(onTryAgain()),
    );
  }
}

class _SentCard extends StatelessWidget {
  const new({
    required this.request,
    required this.withdrawing,
    required this.onWithdraw,
    super.key,
  });

  final PlayerCatchRequest request;
  final bool withdrawing;
  final VoidCallback? onWithdraw;

  @override
  Widget build(BuildContext context) {
    final suitName = request.fursuit.available ? request.fursuit.name : null;
    final name = suitName ?? CatchStrings.unavailableSuit;
    final time = CatchStrings.instant(context, request.requestedAt);
    final stateLabel = CatchStrings.stateLabel(request.state);
    return RequestCard(
      // An unavailable suit shows the paw placeholder.
      suitName: suitName ?? "",
      photoUrl: suitName == null ? null : request.fursuit.photoUrl?.toString(),
      title: name,
      details: [time],
      badges: [requestBadge(request.state, stateLabel)],
      semanticsLabel: [name, time, stateLabel].join(", "),
      menu: suitName == null
          ? null
          : ReportMenuButton(
              key: Key("report-menu-request-${request.id}"),
              subject: ReportSubject.suitFromRequest(request.id),
              targetName: suitName,
            ),
      actions: [
        if (request.isPending)
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: TailTagButton(
              key: Key("request-withdraw-${request.id}"),
              label: CatchStrings.withdraw,
              semanticsLabel: CatchStrings.withdrawFor(suitName),
              variant: TailTagButtonVariant.secondary,
              loading: withdrawing,
              onPressed: onWithdraw,
            ),
          ),
      ],
    );
  }
}

class _WithdrawDialog extends StatefulWidget {
  const new({required this.onConfirm});

  final Future<bool> Function() onConfirm;

  @override
  State<_WithdrawDialog> createState() => _WithdrawDialogState();
}

class _WithdrawDialogState extends State<_WithdrawDialog> {
  bool _sending = false;

  Future<void> _confirm() async {
    setState(() => _sending = true);
    final done = await widget.onConfirm();
    if (mounted) {
      Navigator.of(context).pop(done);
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_sending,
      child: AlertDialog(
        scrollable: true,
        title: const Text(CatchStrings.withdrawTitle),
        content: const Text(CatchStrings.withdrawBody),
        actions: [
          TailTagButton(
            key: const Key("withdraw-cancel"),
            label: CatchStrings.cancel,
            variant: TailTagButtonVariant.secondaryText,
            onPressed: _sending ? null : () => Navigator.of(context).pop(),
          ),
          TailTagButton(
            key: const Key("withdraw-confirm"),
            label: CatchStrings.withdraw,
            variant: TailTagButtonVariant.destructive,
            loading: _sending,
            onPressed: _sending ? null : () => unawaited(_confirm()),
          ),
        ],
      ),
    );
  }
}
