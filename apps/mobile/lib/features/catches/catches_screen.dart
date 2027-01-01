import "dart:async";
import "dart:math" as math;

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
import "package:tailtag_mobile/core/ui/widgets/empty_state.dart";
import "package:tailtag_mobile/core/ui/widgets/photo_tile.dart";
import "package:tailtag_mobile/core/ui/widgets/status_badge.dart";
import "package:tailtag_mobile/core/ui/widgets/status_banner.dart";
import "package:tailtag_mobile/core/ui/widgets/tailtag_button.dart";
import "package:tailtag_mobile/features/catches/catch_detail_screen.dart";
import "package:tailtag_mobile/features/catches/catch_strings.dart";
import "package:tailtag_mobile/features/catches/catches_controller.dart";
import "package:tailtag_mobile/features/fursuits/fursuit_strings.dart";

/// The narrowest viewport that keeps two collection columns side by side.
const double _minTwoColumnWidth = 340;

/// The private collection (F9): completed catches as photo tiles, with
/// convention filter chips and the count. The next page loads at the end of
/// the list (#511 AC28, AC29).
class CatchesScreen extends ConsumerStatefulWidget {
  /// Creates the collection for the selected [convention], if any.
  const new({required this.convention, required this.onScan, super.key});

  /// The selected convention of the home, the default filter. Null when none
  /// is selected, and then every convention shows (#653).
  final Convention? convention;

  /// Opens the full-screen scanner from the empty state.
  final VoidCallback onScan;

  @override
  ConsumerState<CatchesScreen> createState() => _CatchesScreenState();
}

class _CatchesScreenState extends ConsumerState<CatchesScreen> {
  @override
  void initState() {
    super.initState();
    _readSoon();
  }

  @override
  void didUpdateWidget(CatchesScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.convention?.id != widget.convention?.id) {
      _readSoon();
    }
  }

  /// A provider cannot change while a widget builds, so the read waits.
  void _readSoon() {
    scheduleMicrotask(() {
      if (mounted) {
        unawaited(
          ref
              .read(catchesControllerProvider(widget.convention?.id).notifier)
              .read(),
        );
      }
    });
  }

  Future<void> _openDetail(CaughtFursuit caught) => showCatchDetail(
    context,
    caught: caught,
    catches: catchesControllerProvider(widget.convention?.id)
        .select((state) => state.catches),
  );

  @override
  Widget build(BuildContext context) {
    ref.listen(
      sectionOpenSignalProvider(OpenSection.catches),
      (_, _) => _readSoon(),
    );
    final provider = catchesControllerProvider(widget.convention?.id);
    final state = ref.watch(provider);
    final controller = ref.read(provider.notifier);
    final catches = state.catches;
    final failure = state.readFailure;
    final textScale = MediaQuery.textScalerOf(context).scale(1);
    // An empty list has its own scan button.
    final canScan =
        (widget.convention?.catchingOpen ?? false) &&
        (catches?.isNotEmpty ?? false);
    return Scaffold(
      appBar: AppBar(title: const Text(CatchStrings.navCatches)),
      floatingActionButton: canScan ? _ScanButton(onScan: widget.onScan) : null,
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final twoColumns =
                constraints.maxWidth >= _minTwoColumnWidth &&
                textScale <= StatusBadge.maxBesideTitleTextScale;
            VoidCallback? onShownFor(int index, int count) =>
                // The last card asks for the next page once it builds near the
                // viewport. After a failure only "Try again" reads again, so a
                // broken connection never starts a request loop.
                index == count - 1 &&
                    state.hasNext &&
                    failure == null &&
                    !state.moreFailed
                ? () => unawaited(controller.loadMore())
                : null;
            return RefreshIndicator(
              onRefresh: controller.read,
              child: CustomScrollView(
                key: const Key("catches-list"),
                physics: const AlwaysScrollableScrollPhysics(),
                slivers: [
                  SliverPadding(
                    padding: const EdgeInsets.only(top: TokenSpacing.lg),
                    sliver: SliverToBoxAdapter(
                      // A player who joined nothing has nothing to filter.
                      child:
                          widget.convention == null && state.conventions.isEmpty
                          ? null
                          : _Chips(
                              conventions: state.conventions,
                              filter: state.filter,
                              onSelect: (filter) =>
                                  unawaited(controller.select(filter)),
                            ),
                    ),
                  ),
                  if (failure != null)
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.all(TokenSpacing.xl),
                        child: StatusBanner(
                          key: const Key("catches-banner"),
                          tone: StatusTone.error,
                          message:
                              (genericErrorFor(failure) ?? GenericError.unknown)
                                  .message,
                          actionLabel: UiStrings.tryAgain,
                          actionLoading: state.reading,
                          onAction: () => unawaited(controller.read()),
                        ),
                      ),
                    ),
                  if (state.catchCount != 0)
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(
                          TokenSpacing.lg,
                          0,
                          TokenSpacing.lg,
                          TokenSpacing.md,
                        ),
                        child: _CountCard(
                          count: state.catchCount,
                          reading: state.reading,
                        ),
                      ),
                    ),
                  if (catches == null && state.reading)
                    const SliverToBoxAdapter(child: _Loading())
                  else if (catches != null && catches.isEmpty)
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.all(TokenSpacing.xl),
                        child: EmptyState(
                          key: const Key("catches-empty"),
                          icon: Icons.catching_pokemon_outlined,
                          title: CatchStrings.catchesEmpty,
                          body: widget.convention == null
                              ? CatchStrings.chooseConventionFirst
                              : CatchStrings.catchesEmptyBody,
                          action: widget.convention?.catchingOpen ?? false
                              ? TailTagButton(
                                  key: const Key("catches-empty-scan"),
                                  label: CatchStrings.scanTag,
                                  icon: Icons.qr_code_scanner,
                                  onPressed: widget.onScan,
                                )
                              : null,
                        ),
                      ),
                    )
                  else if (catches != null) ...[
                    if (!twoColumns)
                      SliverPadding(
                        key: const Key("catches-single-column"),
                        padding: const EdgeInsets.symmetric(
                          horizontal: TokenSpacing.lg,
                        ),
                        sliver: SliverList.separated(
                          itemCount: catches.length,
                          separatorBuilder: (context, index) =>
                              const SizedBox(height: TokenSpacing.md),
                          itemBuilder: (context, index) => _CatchTile(
                            caught: catches[index],
                            showConvention: state.filter == null,
                            onShown: onShownFor(index, catches.length),
                            onOpen: () =>
                                unawaited(_openDetail(catches[index])),
                          ),
                        ),
                      )
                    else
                      SliverPadding(
                        key: const Key("catches-grid"),
                        padding: const EdgeInsets.symmetric(
                          horizontal: TokenSpacing.lg,
                        ),
                        sliver: SliverList.separated(
                          itemCount: (catches.length + 1) ~/ 2,
                          separatorBuilder: (context, index) =>
                              const SizedBox(height: TokenSpacing.md),
                          itemBuilder: (context, rowIndex) {
                            final first = rowIndex * 2;
                            final second = first + 1;
                            return Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              spacing: TokenSpacing.md,
                              children: [
                                Expanded(
                                  child: _CatchTile(
                                    caught: catches[first],
                                    showConvention: state.filter == null,
                                    onShown: onShownFor(first, catches.length),
                                    onOpen: () =>
                                        unawaited(_openDetail(catches[first])),
                                  ),
                                ),
                                Expanded(
                                  child: second < catches.length
                                      ? _CatchTile(
                                          caught: catches[second],
                                          showConvention: state.filter == null,
                                          onShown: onShownFor(
                                            second,
                                            catches.length,
                                          ),
                                          onOpen: () => unawaited(
                                            _openDetail(catches[second]),
                                          ),
                                        )
                                      : const SizedBox.shrink(),
                                ),
                              ],
                            );
                          },
                        ),
                      ),
                    if (state.moreFailed)
                      SliverToBoxAdapter(
                        child: _MoreFailed(
                          loading: state.loadingMore,
                          onTryAgain: () => unawaited(controller.loadMore()),
                        ),
                      )
                    else if (state.loadingMore)
                      const SliverToBoxAdapter(child: _Loading()),
                  ],
                  SliverToBoxAdapter(
                    child: SizedBox(
                      // The floating button covers no part of the last row.
                      height: canScan
                          ? TokenSize.minTarget * math.max(1, textScale) +
                                kFloatingActionButtonMargin * 2
                          : TokenSpacing.lg,
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

class _Loading extends StatelessWidget {
  const new();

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

class _Chips extends StatelessWidget {
  const new({
    required this.conventions,
    required this.filter,
    required this.onSelect,
  });

  final List<Convention> conventions;
  final int? filter;
  final ValueChanged<int?> onSelect;

  @override
  Widget build(BuildContext context) {
    final chips = [
      FilterChip(
        key: const Key("catches-chip-all"),
        label: const Text(CatchStrings.allConventions),
        selected: filter == null,
        onSelected: (_) => onSelect(null),
      ),
      for (final convention in conventions)
        FilterChip(
          key: Key("catches-chip-${convention.id}"),
          label: Text(convention.name),
          selected: filter == convention.id,
          onSelected: (_) => onSelect(convention.id),
        ),
    ];
    final wrapChips =
        MediaQuery.textScalerOf(context).scale(1) >
        StatusBadge.maxBesideTitleTextScale;
    const padding = EdgeInsets.fromLTRB(
      TokenSpacing.lg,
      0,
      TokenSpacing.lg,
      TokenSpacing.md,
    );
    if (wrapChips) {
      return Padding(
        padding: padding,
        child: Wrap(
          spacing: TokenSpacing.sm,
          runSpacing: TokenSpacing.sm,
          children: chips,
        ),
      );
    }
    return SingleChildScrollView(
      key: const Key("catches-chips-scroll"),
      scrollDirection: Axis.horizontal,
      padding: padding,
      child: Row(spacing: TokenSpacing.sm, children: chips),
    );
  }
}

/// How many catches the selected filter has, or a dash.
class _CountCard extends StatelessWidget {
  const new({required this.count, required this.reading});

  final int? count;
  final bool reading;

  @override
  Widget build(BuildContext context) {
    final count = this.count;
    return Card(
      key: const Key("catches-count"),
      child: Padding(
        padding: const EdgeInsets.all(TokenSpacing.lg),
        child: Text(
          count == null
              ? CatchStrings.catchCountDash
              : CatchStrings.catchCount(count),
          semanticsLabel: count == null
              ? CatchStrings.countMissing(
                  reading ? UiStrings.loading : FursuitStrings.countUnavailable,
                )
              : null,
          style: Theme.of(context).textTheme.titleMedium,
        ),
      ),
    );
  }
}

/// The floating button, a primary button with a shadow.
class _ScanButton extends StatelessWidget {
  const new({required this.onScan});

  final VoidCallback onScan;

  @override
  Widget build(BuildContext context) => Material(
    color: Theme.of(context).colorScheme.primary,
    elevation: TokenElevation.level3,
    shape: const StadiumBorder(),
    child: TailTagButton(
      key: const Key("catches-scan"),
      label: CatchStrings.scan,
      semanticsLabel: CatchStrings.scanTag,
      icon: Icons.qr_code_scanner,
      onPressed: onScan,
    ),
  );
}

/// The end of the list when the next page did not load.
class _MoreFailed extends StatelessWidget {
  const new({required this.loading, required this.onTryAgain});

  final bool loading;
  final VoidCallback onTryAgain;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(
      TokenSpacing.lg,
      TokenSpacing.md,
      TokenSpacing.lg,
      0,
    ),
    child: Card(
      child: Padding(
        padding: const EdgeInsets.all(TokenSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: TokenSpacing.md,
          children: [
            Semantics(
              liveRegion: true,
              child: Text(
                CatchStrings.moreCatchesFailed,
                style: Theme.of(context).textTheme.bodyMedium,
              ),
            ),
            TailTagButton(
              key: const Key("catches-more-try-again"),
              label: UiStrings.tryAgain,
              variant: TailTagButtonVariant.secondary,
              loading: loading,
              onPressed: onTryAgain,
            ),
          ],
        ),
      ),
    ),
  );
}

class _CatchTile extends StatefulWidget {
  const new({
    required this.caught,
    required this.showConvention,
    required this.onShown,
    required this.onOpen,
  });

  final CaughtFursuit caught;
  final bool showConvention;
  final VoidCallback? onShown;
  final VoidCallback onOpen;

  @override
  State<_CatchTile> createState() => _CatchTileState();
}

class _CatchTileState extends State<_CatchTile> {
  @override
  void initState() {
    super.initState();
    _notifyShown();
  }

  @override
  void didUpdateWidget(_CatchTile oldWidget) {
    super.didUpdateWidget(oldWidget);
    _notifyShown();
  }

  void _notifyShown() {
    final onShown = widget.onShown;
    if (onShown != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          onShown();
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final caught = widget.caught;
    final suitName = caught.fursuit.available ? caught.fursuit.name : null;
    final time = CatchStrings.instant(context, caught.caughtAt);
    final detail = widget.showConvention
        ? "${caught.conventionName}\n$time"
        : time;
    final key = Key("catch-row-${caught.id}");
    if (suitName == null) {
      return PhotoTile.unavailable(
        key: key,
        name: CatchStrings.unavailableSuit,
        detail: detail,
      );
    }
    return PhotoTile(
      key: key,
      name: suitName,
      detail: detail,
      imageUrl: caught.fursuit.photoUrl?.toString(),
      menu: ReportMenuButton(
        key: Key("report-menu-catch-${caught.id}"),
        subject: ReportSubject.suitFromCatch(caught.id),
        targetName: suitName,
      ),
      onTap: widget.onOpen,
    );
  }
}
