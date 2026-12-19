import "dart:async";

import "package:flutter_riverpod/flutter_riverpod.dart";
import "package:material_ui/material_ui.dart";
import "package:tailtag_mobile/core/privacy/terms_of_use.dart";
import "package:tailtag_mobile/core/session/player_profile.dart";
import "package:tailtag_mobile/core/session/player_scope.dart";
import "package:tailtag_mobile/core/ui/tailtag_theme.dart";
import "package:tailtag_mobile/core/ui/tokens.dart";
import "package:tailtag_mobile/core/ui/widgets/status_banner.dart";
import "package:tailtag_mobile/core/ui/widgets/tailtag_button.dart";
import "package:tailtag_mobile/features/terms/terms_acceptance_controller.dart";
import "package:tailtag_mobile/features/terms/terms_strings.dart";

/// The blocking screen that asks an onboarded player to accept the current
/// terms of use (#567 AC9).
class TermsAcceptanceScreen extends ConsumerWidget {
  /// Creates the screen.
  const new({
    required this.onResolved,
    required this.accountMenuBuilder,
    required this.onSignOut,
    super.key,
  });

  /// Reports a server profile that decides the next stage.
  final void Function(PlayerScope scope, PlayerProfile profile) onResolved;

  /// Builds the top app bar account menu, gating its screens on `canLeave`.
  final Widget Function({required bool canLeave}) accountMenuBuilder;

  /// Signs the player out.
  final VoidCallback onSignOut;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(termsAcceptanceControllerProvider);
    final controller = ref.read(termsAcceptanceControllerProvider.notifier);
    ref.listen(
      termsAcceptanceControllerProvider.select((state) => state.resolution),
      (previous, resolution) {
        if (resolution != null) {
          onResolved(resolution.scope, resolution.profile);
        }
      },
    );
    final banner = state.banner;
    return Scaffold(
      appBar: AppBar(
        title: const Text(TermsStrings.title),
        actions: [accountMenuBuilder(canLeave: state.canLeave)],
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(TokenSpacing.xl),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: TokenSpacing.lg,
            children: [
              if (banner != null)
                StatusBanner(
                  key: const Key("terms-banner"),
                  tone: StatusTone.error,
                  message: TermsStrings.bannerText(banner),
                ),
              const Text(TermsStrings.body),
              const Align(
                alignment: AlignmentDirectional.centerStart,
                child: TermsOfUseLink(key: Key("terms-link")),
              ),
              TailTagButton(
                key: const Key("terms-accept"),
                label: TermsStrings.accept,
                loading: state.pending,
                onPressed: state.pending
                    ? null
                    : () => unawaited(controller.accept()),
              ),
              TailTagButton(
                key: const Key("terms-sign-out"),
                label: TermsStrings.signOut,
                variant: TailTagButtonVariant.secondaryText,
                onPressed: onSignOut,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
