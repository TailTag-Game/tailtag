import "dart:async";

import "package:flutter_riverpod/flutter_riverpod.dart";
import "package:material_ui/material_ui.dart";
import "package:tailtag_mobile/core/api/api_failure.dart";
import "package:tailtag_mobile/core/session/section_open_signal.dart";
import "package:tailtag_mobile/core/ui/tokens.dart";
import "package:tailtag_mobile/core/ui/widgets/empty_state.dart";
import "package:tailtag_mobile/core/ui/widgets/tailtag_button.dart";
import "package:tailtag_mobile/features/conventions/convention_strings.dart";
import "package:tailtag_mobile/features/conventions/home_failure_banner.dart";
import "package:tailtag_mobile/features/reviews/pending_summary_controller.dart";

/// The home of a player with no selected convention: one card that opens the
/// picker (#653).
///
/// It shows no count of its own. It reads the requests that wait only for the
/// badge on the navigation bar, which has no other reader here.
class NoConventionHomeScreen extends ConsumerStatefulWidget {
  /// Creates the screen.
  const new({
    required this.refreshing,
    required this.refreshFailure,
    required this.apiAccess,
    required this.onChooseConvention,
    required this.onRefresh,
    required this.accountMenu,
    super.key,
  });

  /// Whether a silent reload is running.
  final bool refreshing;

  /// The failure of the last silent reload, or null.
  final ApiFailure? refreshFailure;

  /// Whether the API refused the token during the last silent reload.
  final bool apiAccess;

  /// Opens the picker.
  final VoidCallback onChooseConvention;

  /// Reads the profile and the selected convention again.
  final Future<void> Function() onRefresh;

  /// The account menu action in the top app bar.
  final Widget accountMenu;

  @override
  ConsumerState<NoConventionHomeScreen> createState() =>
      _NoConventionHomeScreenState();
}

class _NoConventionHomeScreenState
    extends ConsumerState<NoConventionHomeScreen> {
  @override
  void initState() {
    super.initState();
    _readReviewsSoon();
  }

  /// A provider cannot change while a widget builds, so the read waits.
  void _readReviewsSoon() => scheduleMicrotask(() {
    if (mounted) {
      unawaited(ref.read(pendingSummaryProvider.notifier).read());
    }
  });

  Future<void> _pullToRefresh() => Future.wait([
    widget.onRefresh(),
    ref.read(pendingSummaryProvider.notifier).read(),
  ]);

  @override
  Widget build(BuildContext context) {
    ref.listen(
      sectionOpenSignalProvider(OpenSection.home),
      (_, _) => _readReviewsSoon(),
    );
    final banner = homeFailureBanner(
      failure: widget.refreshFailure,
      apiAccess: widget.apiAccess,
      refreshing: widget.refreshing,
      onTryAgain: () => unawaited(_pullToRefresh()),
    );
    return Scaffold(
      appBar: AppBar(
        title: const Text(ConventionStrings.appName),
        actions: [widget.accountMenu],
      ),
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: _pullToRefresh,
          child: SingleChildScrollView(
            key: const Key("no-convention-home"),
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.all(TokenSpacing.xl),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: TokenSpacing.lg,
              children: [
                ?banner,
                EmptyState(
                  key: const Key("no-convention-card"),
                  icon: Icons.event_outlined,
                  title: ConventionStrings.noConventionTitle,
                  body: ConventionStrings.noConventionBody,
                  action: TailTagButton(
                    key: const Key("convention-choose"),
                    label: ConventionStrings.chooseConvention,
                    onPressed: widget.onChooseConvention,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
