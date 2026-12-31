import "dart:async";

import "package:flutter_riverpod/flutter_riverpod.dart";
import "package:material_ui/material_ui.dart";
import "package:tailtag_mobile/core/api/api_failure.dart";
import "package:tailtag_mobile/core/catches/catch_models.dart";
import "package:tailtag_mobile/core/conventions/convention.dart";
import "package:tailtag_mobile/core/fursuits/fursuit.dart";
import "package:tailtag_mobile/core/session/section_open_signal.dart";
import "package:tailtag_mobile/core/ui/generic_error.dart";
import "package:tailtag_mobile/core/ui/tailtag_theme.dart";
import "package:tailtag_mobile/core/ui/tokens.dart";
import "package:tailtag_mobile/core/ui/ui_strings.dart";
import "package:tailtag_mobile/core/ui/widgets/empty_state.dart";
import "package:tailtag_mobile/core/ui/widgets/photo_tile.dart";
import "package:tailtag_mobile/core/ui/widgets/stat.dart";
import "package:tailtag_mobile/core/ui/widgets/status_banner.dart";
import "package:tailtag_mobile/core/ui/widgets/tailtag_button.dart";
import "package:tailtag_mobile/features/catches/catch_detail_sheet.dart";
import "package:tailtag_mobile/features/catches/catch_strings.dart";
import "package:tailtag_mobile/features/conventions/convention_strings.dart";
import "package:tailtag_mobile/features/conventions/home_controller.dart";
import "package:tailtag_mobile/features/conventions/home_convention_card.dart";
import "package:tailtag_mobile/features/conventions/home_rows.dart";
import "package:tailtag_mobile/features/fursuits/fursuit_strings.dart";
import "package:tailtag_mobile/features/fursuits/suit_status.dart";
import "package:tailtag_mobile/features/fursuits/suit_widgets.dart";
import "package:tailtag_mobile/features/fursuits/suits_controller.dart";
import "package:tailtag_mobile/features/reviews/pending_summary_controller.dart";

/// The gameplay home of the selected convention.
///
/// It reads its catches, counts, and suits when it opens, on pull to refresh,
/// on foreground return, and each time the player comes back to it (#637 G9).
class ConventionHomeScreen extends ConsumerStatefulWidget {
  /// Creates the screen for [enrollment].
  const new({
    required this.enrollment,
    required this.refreshing,
    required this.refreshFailure,
    required this.apiAccess,
    required this.onChangeConvention,
    required this.onRefresh,
    required this.onScan,
    required this.onShowMyTag,
    required this.onSeeAllCatches,
    required this.onSeeAllSuits,
    required this.onOpenSuit,
    required this.onAddSuit,
    required this.reviewEntry,
    required this.accountMenu,
    super.key,
  });

  /// The selected enrollment.
  final ConventionEnrollment enrollment;

  /// Whether a silent reload is running.
  final bool refreshing;

  /// The failure of the last silent reload, or null.
  final ApiFailure? refreshFailure;

  /// Whether the API refused the token during the last silent reload.
  final bool apiAccess;

  /// Opens the picker.
  final VoidCallback onChangeConvention;

  /// Reads the profile and the selected convention again.
  final Future<void> Function() onRefresh;

  /// Opens the scanner.
  final VoidCallback onScan;

  /// Opens the suit selector sheet to show a TailTag.
  final VoidCallback onShowMyTag;

  /// Opens the Catches section.
  final VoidCallback onSeeAllCatches;

  /// Opens the Suits section.
  final VoidCallback onSeeAllSuits;

  /// Opens the screen of a suit.
  final ValueChanged<int> onOpenSuit;

  /// Opens the add form.
  final VoidCallback onAddSuit;

  /// The card that opens owner catch review. It shows only while requests
  /// wait (#512 AC3).
  final Widget reviewEntry;

  /// The account menu action in the top app bar.
  final Widget accountMenu;

  @override
  ConsumerState<ConventionHomeScreen> createState() =>
      _ConventionHomeScreenState();
}

class _ConventionHomeScreenState extends ConsumerState<ConventionHomeScreen> {
  Convention get _convention => widget.enrollment.convention;

  HomeController get _home =>
      ref.read(homeControllerProvider(_convention.id).notifier);

  SuitsController get _suits =>
      ref.read(suitsControllerProvider(_convention.id).notifier);

  @override
  void initState() {
    super.initState();
    // The review entry reads the pending summary itself when it opens.
    _soon(_readData);
  }

  @override
  void didUpdateWidget(ConventionHomeScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.enrollment.convention.id != _convention.id) {
      _soon(_readData);
    }
  }

  /// A provider cannot change while a widget builds, so the read waits.
  void _soon(Future<void> Function() read) => scheduleMicrotask(() {
    if (mounted) {
      unawaited(read());
    }
  });

  Future<void> _readData() => Future.wait([_home.read(), _suits.read()]);

  Future<void> _readDataAndReviews() => Future.wait([
    _readData(),
    ref.read(pendingSummaryProvider.notifier).read(),
  ]);

  Future<void> _pullToRefresh() =>
      Future.wait([widget.onRefresh(), _readDataAndReviews()]);

  @override
  Widget build(BuildContext context) {
    ref.listen(
      sectionOpenSignalProvider(OpenSection.home),
      (_, _) => _soon(_readDataAndReviews),
    );
    final home = ref.watch(homeControllerProvider(_convention.id));
    final suits = ref.watch(suitsControllerProvider(_convention.id));
    final reviewOff =
        home.reviewOff || !ref.watch(pendingSummaryProvider).available;
    return Scaffold(
      appBar: AppBar(
        title: const Text(ConventionStrings.appName),
        actions: [widget.accountMenu],
      ),
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: _pullToRefresh,
          child: SingleChildScrollView(
            key: const Key("home-scroll"),
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.symmetric(vertical: TokenSpacing.xl),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: TokenSpacing.lg,
              children: [
                if (_banner() case final banner?)
                  Padding(padding: homeInset, child: banner),
                Padding(
                  padding: homeInset,
                  child: HomeConventionCard(
                    convention: _convention,
                    stats: _stats(home, suits, reviewOff: reviewOff),
                    onChangeConvention: widget.onChangeConvention,
                  ),
                ),
                Padding(padding: homeInset, child: _actions(context)),
                _recentCatches(context, home),
                _mySuits(suits),
              ],
            ),
          ),
        ),
      ),
    );
  }

  List<Stat> _stats(
    HomeState home,
    SuitsState suits, {
    required bool reviewOff,
  }) {
    String missing({required bool reading}) =>
        reading ? UiStrings.loading : FursuitStrings.countUnavailable;
    final participating = suits.fursuits
        ?.where((suit) => suits.activations[suit.id]?.isParticipating ?? false)
        .length;
    return [
      Stat(
        key: const Key("home-count-catches"),
        label: FursuitStrings.catches,
        value: home.catchCount?.toString(),
        missingLabel: missing(reading: home.catchesReading),
        variant: StatVariant.plain,
      ),
      Stat(
        key: const Key("home-count-participating"),
        label: FursuitStrings.badgeParticipating,
        value: participating?.toString(),
        missingLabel: missing(reading: suits.reading),
        variant: StatVariant.plain,
      ),
      if (!reviewOff)
        Stat(
          key: const Key("home-count-review"),
          label: ConventionStrings.toReview,
          value: home.toReview?.toString(),
          missingLabel: missing(reading: home.toReviewReading),
          variant: StatVariant.plain,
        ),
    ];
  }

  /// Gameplay actions stay together with zero empty gap when the review card
  /// is hidden.
  Widget _actions(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      TailTagButton(
        key: const Key("convention-scan"),
        label: CatchStrings.scanTag,
        icon: Icons.qr_code_scanner,
        onPressed: _convention.catchingOpen ? widget.onScan : null,
      ),
      if (!_convention.catchingOpen)
        Padding(
          padding: const EdgeInsets.only(top: TokenSpacing.sm),
          child: Text(
            CatchStrings.scanClosed(_convention.name),
            key: const Key("convention-scan-closed"),
            style: Theme.of(context).textTheme.bodyMedium,
          ),
        ),
      const SizedBox(height: TokenSpacing.md),
      TailTagButton(
        key: const Key("convention-show-tag"),
        label: ConventionStrings.showMyTag,
        icon: Icons.qr_code_2,
        variant: TailTagButtonVariant.secondary,
        onPressed: widget.onShowMyTag,
      ),
      widget.reviewEntry,
    ],
  );

  Widget _recentCatches(BuildContext context, HomeState home) => HomeSection(
    name: "catches",
    title: ConventionStrings.recentCatches,
    seeAllLabel: ConventionStrings.seeAllCatches,
    onSeeAll: widget.onSeeAllCatches,
    tiles: home.catches
        ?.map((caught) => _catchTile(context, caught))
        .toList(growable: false),
    empty: EmptyState(
      key: const Key("home-catches-empty"),
      icon: Icons.catching_pokemon_outlined,
      title: CatchStrings.catchesEmpty,
      body: CatchStrings.catchesEmptyBody,
      action: _convention.catchingOpen
          ? TailTagButton(
              key: const Key("home-catches-scan"),
              label: CatchStrings.scanTag,
              icon: Icons.qr_code_scanner,
              variant: TailTagButtonVariant.secondary,
              onPressed: widget.onScan,
            )
          : null,
    ),
    reading: home.catchesReading,
    failed: home.catchesFailed,
    failedText: ConventionStrings.catchesFailed,
    onTryAgain: () => unawaited(_home.readCatches()),
  );

  Widget _catchTile(BuildContext context, CaughtFursuit caught) {
    final key = Key("home-catch-${caught.id}");
    final time = CatchStrings.instant(context, caught.caughtAt);
    final name = caught.fursuit.available ? caught.fursuit.name : null;
    if (name == null) {
      return PhotoTile.unavailable(
        key: key,
        name: CatchStrings.unavailableSuit,
        detail: time,
      );
    }
    return PhotoTile(
      key: key,
      name: name,
      detail: time,
      imageUrl: caught.fursuit.photoUrl?.toString(),
      onTap: () => unawaited(
        showCatchDetail(
          context,
          caught: caught,
          catches: homeControllerProvider(_convention.id)
              .select((state) => state.catches),
          // A newer catch can push this one out of the short row.
          closeWhenMissing: false,
        ),
      ),
    );
  }

  Widget _mySuits(SuitsState suits) => HomeSection(
    name: "suits",
    title: FursuitStrings.mySuits,
    seeAllLabel: ConventionStrings.seeAllSuits,
    onSeeAll: widget.onSeeAllSuits,
    tiles: suits.fursuits
        ?.take(homeRowLimit)
        .map((suit) => _suitTile(suit, suits.activations[suit.id]))
        .toList(growable: false),
    empty: EmptyState(
      key: const Key("home-suits-empty"),
      icon: Icons.pets_outlined,
      title: FursuitStrings.emptyTitle,
      body: FursuitStrings.emptyBody,
      action: TailTagButton(
        key: const Key("home-suits-add"),
        label: FursuitStrings.registerSuit,
        variant: TailTagButtonVariant.secondary,
        onPressed: widget.onAddSuit,
      ),
    ),
    reading: suits.reading,
    // A refused token sets a banner of the suit screens and no read failure.
    failed: suits.readFailure != null || !suits.reading,
    failedText: ConventionStrings.suitsFailed,
    onTryAgain: () => unawaited(_suits.read()),
  );

  Widget _suitTile(Fursuit suit, FursuitActivation? activation) => PhotoTile(
    key: Key("home-suit-${suit.id}"),
    name: suit.name,
    detail: suitBadge(badgeFor(activation)).label,
    imageUrl: suit.photoUrl.toString(),
    onTap: () => widget.onOpenSuit(suit.id),
  );

  /// One banner at a time. A reload problem replaces the inactive notice.
  /// The status badge still shows the real status.
  Widget? _banner() {
    final failure = widget.refreshFailure;
    if (failure != null || widget.apiAccess) {
      return StatusBanner(
        key: const Key("convention-home-banner"),
        tone: StatusTone.error,
        message: failure == null
            ? ConventionStrings.apiAccess
            : (genericErrorFor(failure) ?? GenericError.unknown).message,
        actionLabel: UiStrings.tryAgain,
        actionLoading: widget.refreshing,
        onAction: () => unawaited(_pullToRefresh()),
      );
    }
    if (_convention.isOpen) {
      return null;
    }
    return const StatusBanner(
      key: Key("convention-home-banner"),
      tone: StatusTone.warning,
      message: ConventionStrings.inactive,
    );
  }
}
