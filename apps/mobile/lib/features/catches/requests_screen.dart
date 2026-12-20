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
import "package:tailtag_mobile/core/ui/widgets/status_badge.dart";
import "package:tailtag_mobile/core/ui/widgets/status_banner.dart";
import "package:tailtag_mobile/core/ui/widgets/tailtag_avatar.dart";
import "package:tailtag_mobile/core/ui/widgets/tailtag_button.dart";
import "package:tailtag_mobile/features/catches/catch_strings.dart";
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

  /// The selected convention of the home.
  final Convention convention;

  /// Reads the home state again.
  final VoidCallback onReloadHome;

  /// Opens the scanner from the Sent empty state.
  final VoidCallback onScan;

  /// Synchronizes the route URI when the player switches segments manually so
  /// direct entries from Home or Scanner can reapply their target tab later.
  final ValueChanged<RequestsTab> onSelectTab;

  /// Explicit target tab from a route query parameter, or null for the smart
  /// default.
  final RequestsTab? requestedTab;

  @override
  ConsumerState<RequestsScreen> createState() => _RequestsScreenState();
}

class _RequestsScreenState extends ConsumerState<RequestsScreen> {
  RequestsTab? _selectedTab;

  @override
  void initState() {
    super.initState();
    _selectedTab = widget.requestedTab;
    // A provider cannot change while a widget builds, so the read waits.
    scheduleMicrotask(() {
      if (mounted) {
        unawaited(ref.read(pendingSummaryProvider.notifier).read());
      }
    });
  }

  @override
  void didUpdateWidget(RequestsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.requestedTab != null &&
        widget.requestedTab != oldWidget.requestedTab) {
      _selectedTab = widget.requestedTab;
    }
  }

  RequestsTab _activeTab({required bool canReview, required int pendingCount}) {
    if (!canReview) {
      return RequestsTab.sent;
    }
    if (_selectedTab != null) {
      return _selectedTab!;
    }
    return pendingCount > 0 ? RequestsTab.received : RequestsTab.sent;
  }

  @override
  Widget build(BuildContext context) {
    final pendingState = ref.watch(pendingSummaryProvider);
    final canReview = pendingState.available;
    final pendingCount = pendingState.summary?.pendingCount ?? 0;
    final active = _activeTab(canReview: canReview, pendingCount: pendingCount);
    final switcher = canReview
        ? Padding(
            padding: const EdgeInsets.fromLTRB(
              TokenSpacing.xl,
              0,
              TokenSpacing.xl,
              TokenSpacing.lg,
            ),
            child: SegmentedButton<RequestsTab>(
              key: const Key("requests-segment"),
              showSelectedIcon: false,
              segments: [
                ButtonSegment(
                  value: RequestsTab.received,
                  label: Text(
                    pendingCount > 0
                        ? CatchStrings.requestsReceivedCount(pendingCount)
                        : CatchStrings.requestsReceived,
                    key: const Key("requests-tab-received"),
                  ),
                ),
                const ButtonSegment(
                  value: RequestsTab.sent,
                  label: Text(
                    CatchStrings.requestsSent,
                    key: Key("requests-tab-sent"),
                  ),
                ),
              ],
              selected: {active},
              onSelectionChanged: (next) {
                final tab = next.first;
                setState(() => _selectedTab = tab);
                widget.onSelectTab(tab);
              },
            ),
          )
        : null;

    return Scaffold(
      appBar: AppBar(title: const Text(CatchStrings.navRequests)),
      body: SafeArea(
        child: active == RequestsTab.received
            ? ReviewListView(
                convention: widget.convention,
                onReloadHome: widget.onReloadHome,
                header: switcher,
              )
            : _SentRequestsList(
                convention: widget.convention,
                onReloadHome: widget.onReloadHome,
                onScan: widget.onScan,
                header: switcher,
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
    this.header,
  });

  final Convention convention;
  final VoidCallback onReloadHome;
  final VoidCallback onScan;
  final Widget? header;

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
    if (oldWidget.convention.id != widget.convention.id) {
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
            ?widget.header,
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
                  body: CatchStrings.requestsEmptyBody,
                  action: widget.convention.catchingOpen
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
              for (final group in _groups(requests)) ...[
                _GroupHeader(
                  conventionId: group.conventionId,
                  convention: state.conventions[group.conventionId],
                  deadlineAt: group.requests.first.reviewDeadlineAt,
                ),
                for (final request in group.requests)
                  _RequestRow(
                    request: request,
                    withdrawing: state.withdrawing == request.id,
                    onWithdraw: state.withdrawing == null
                        ? () => unawaited(_withdraw(request))
                        : null,
                  ),
              ],
          ],
        ),
      ),
    );
  }

  /// The groups in display order: the selected convention first, then the
  /// others by their newest request. The server order is newest first, so
  /// a group's first appearance is its newest request.
  List<({int conventionId, List<PlayerCatchRequest> requests})> _groups(
    List<PlayerCatchRequest> requests,
  ) {
    final byConvention = <int, List<PlayerCatchRequest>>{};
    for (final request in requests) {
      (byConvention[request.conventionId] ??= []).add(request);
    }
    // The map keeps first-appearance order. The selected convention moves
    // to the front.
    final selected = widget.convention.id;
    final ids = [
      if (byConvention.containsKey(selected)) selected,
      for (final id in byConvention.keys)
        if (id != selected) id,
    ];
    return [
      for (final id in ids) (conventionId: id, requests: byConvention[id]!),
    ];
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

/// The convention name and the review deadline of one group.
class _GroupHeader extends StatelessWidget {
  const new({
    required this.conventionId,
    required this.convention,
    required this.deadlineAt,
  });

  final int conventionId;
  final Convention? convention;
  final DateTime deadlineAt;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final known = convention;
    final deadline = known?.reviewDeadlineLocalDate == null
        ? CatchStrings.reviewUntilInstant(
            CatchStrings.instant(context, deadlineAt),
          )
        : CatchStrings.reviewUntil(
            CatchStrings.reviewEnd(
              context,
              convention: known,
              deadlineAt: deadlineAt,
            ),
          );
    return MergeSemantics(
      child: Padding(
        key: Key("requests-group-$conventionId"),
        padding: const EdgeInsets.fromLTRB(
          TokenSpacing.xl,
          TokenSpacing.lg,
          TokenSpacing.xl,
          TokenSpacing.sm,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: TokenSpacing.xs,
          children: [
            Semantics(
              header: true,
              child: Text(
                known?.name ?? CatchStrings.otherConvention,
                style: textTheme.titleMedium,
              ),
            ),
            Text(deadline, style: textTheme.bodyMedium),
          ],
        ),
      ),
    );
  }
}

class _RequestRow extends StatelessWidget {
  const new({
    required this.request,
    required this.withdrawing,
    required this.onWithdraw,
  });

  final PlayerCatchRequest request;
  final bool withdrawing;
  final VoidCallback? onWithdraw;

  @override
  Widget build(BuildContext context) {
    final badge = StatusBadge(
      tone: switch (request.state) {
        CatchRequestState.approved => StatusTone.success,
        CatchRequestState.declined => StatusTone.warning,
        _ => StatusTone.neutral,
      },
      label: CatchStrings.stateLabel(request.state),
    );
    final suitName = request.fursuit.available ? request.fursuit.name : null;
    final name = suitName ?? CatchStrings.unavailableSuit;
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: TokenSpacing.xl,
        vertical: TokenSpacing.xs,
      ),
      child: Card(
        key: Key("request-row-${request.id}"),
        margin: EdgeInsets.zero,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: TokenSpacing.xs),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    // One semantics node joins the name, the time, and the
                    // state.
                    child: MergeSemantics(
                      child: ListTile(
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: TokenSpacing.lg,
                        ),
                        leading: TailTagAvatar(
                          // An unavailable suit shows the paw placeholder.
                          name: suitName ?? "",
                          kind: AvatarKind.fursuit,
                          imageUrl: suitName == null
                              ? null
                              : request.fursuit.photoUrl?.toString(),
                        ),
                        title: Text(
                          name,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        // The menu takes the trailing space, so the badge
                        // always sits below the time.
                        subtitle: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          spacing: TokenSpacing.xs,
                          children: [
                            Text(
                              CatchStrings.instant(
                                context,
                                request.requestedAt,
                              ),
                            ),
                            badge,
                          ],
                        ),
                      ),
                    ),
                  ),
                  if (suitName != null)
                    Padding(
                      padding: const EdgeInsetsDirectional.only(
                        end: TokenSpacing.xs,
                      ),
                      child: ReportMenuButton(
                        key: Key("report-menu-request-${request.id}"),
                        subject: ReportSubject.suitFromRequest(request.id),
                        targetName: suitName,
                      ),
                    ),
                ],
              ),
              if (request.state == CatchRequestState.pending)
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    TokenSpacing.lg,
                    0,
                    TokenSpacing.lg,
                    TokenSpacing.sm,
                  ),
                  child: Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: TailTagButton(
                      key: Key("request-withdraw-${request.id}"),
                      label: CatchStrings.withdraw,
                      variant: TailTagButtonVariant.secondary,
                      loading: withdrawing,
                      onPressed: onWithdraw,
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
