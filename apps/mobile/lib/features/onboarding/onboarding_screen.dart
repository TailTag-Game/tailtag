import "dart:async";

import "package:flutter_riverpod/flutter_riverpod.dart";
import "package:material_ui/material_ui.dart";
import "package:tailtag_mobile/core/privacy/terms_of_use.dart";
import "package:tailtag_mobile/core/session/player_profile.dart";
import "package:tailtag_mobile/core/session/player_scope.dart";
import "package:tailtag_mobile/core/ui/tailtag_theme.dart";
import "package:tailtag_mobile/core/ui/tokens.dart";
import "package:tailtag_mobile/core/ui/ui_strings.dart";
import "package:tailtag_mobile/core/ui/widgets/focus_ring.dart";
import "package:tailtag_mobile/core/ui/widgets/status_banner.dart";
import "package:tailtag_mobile/core/ui/widgets/tailtag_button.dart";
import "package:tailtag_mobile/core/ui/widgets/tailtag_text_field.dart";
import "package:tailtag_mobile/features/onboarding/onboarding_controller.dart";
import "package:tailtag_mobile/features/onboarding/onboarding_strings.dart";

/// The form that sets the handle and the display name.
class OnboardingScreen extends ConsumerStatefulWidget {
  /// Creates the screen.
  const new({
    required this.onResolved,
    required this.accountMenuBuilder,
    this.avatarControlBuilder,
    this.avatarBusy = false,
    super.key,
  });

  /// Reports a server profile that decides the next stage.
  final void Function(PlayerScope scope, PlayerProfile profile) onResolved;

  /// Builds the top app bar account menu, gating sign-in methods on `canLeave`.
  final Widget Function({required bool canLeave}) accountMenuBuilder;

  /// Builds the optional avatar control above the handle field (#560). It
  /// is off while the form saves.
  final Widget Function({required bool enabled})? avatarControlBuilder;

  /// Whether an avatar upload runs. Continue waits for it.
  final bool avatarBusy;

  @override
  ConsumerState<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends ConsumerState<OnboardingScreen> {
  final _formKey = GlobalKey<FormState>();
  final _handle = TextEditingController();
  final _displayName = TextEditingController();
  AutovalidateMode _autovalidate = AutovalidateMode.disabled;
  bool _termsAccepted = false;

  @override
  void dispose() {
    _handle.dispose();
    _displayName.dispose();
    super.dispose();
  }

  void _submit() {
    if (widget.avatarBusy || !_termsAccepted) {
      return;
    }
    setState(() => _autovalidate = AutovalidateMode.onUserInteraction);
    if (!(_formKey.currentState?.validate() ?? false)) {
      return;
    }
    unawaited(
      ref
          .read(onboardingControllerProvider.notifier)
          .submit(
            handle: _handle.text,
            displayName: _displayName.text,
            termsVersion: termsOfUseVersion,
          ),
    );
  }

  static String? _required(String? value, String message) =>
      (value ?? "").trim().isEmpty ? message : null;

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(onboardingControllerProvider);
    final controller = ref.read(onboardingControllerProvider.notifier);
    ref.listen(
      onboardingControllerProvider.select((state) => state.resolution),
      (previous, resolution) {
        if (resolution != null) {
          widget.onResolved(resolution.scope, resolution.profile);
        }
      },
    );
    final banner = state.banner;
    final idle = state.pending == null;
    return Scaffold(
      appBar: AppBar(
        title: const Text(OnboardingStrings.title),
        actions: [widget.accountMenuBuilder(canLeave: state.canLeave)],
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(TokenSpacing.xl),
          child: Form(
            key: _formKey,
            autovalidateMode: _autovalidate,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: TokenSpacing.lg,
              children: [
                if (banner != null)
                  StatusBanner(
                    key: const Key("onboarding-banner"),
                    tone: StatusTone.error,
                    message: OnboardingStrings.bannerText(banner),
                    actionLabel: state.writesLocked ? UiStrings.tryAgain : null,
                    actionLoading: state.pending == OnboardingPending.read,
                    onAction: state.writesLocked ? controller.retry : null,
                  ),
                ?widget.avatarControlBuilder?.call(enabled: idle),
                TailTagTextField(
                  key: const Key("onboarding-handle"),
                  label: OnboardingStrings.handleLabel,
                  controller: _handle,
                  enabled: idle,
                  maxLength: 32,
                  autocorrect: false,
                  enableSuggestions: false,
                  autofillHints: const [AutofillHints.username],
                  textInputAction: TextInputAction.next,
                  errorText: state.handleError,
                  helperText: OnboardingStrings.handleHelper,
                  validator: (value) =>
                      _required(value, OnboardingStrings.handleEmpty),
                  onChanged: (_) =>
                      controller.clearFieldError(OnboardingField.handle),
                ),
                TailTagTextField(
                  key: const Key("onboarding-display-name"),
                  label: OnboardingStrings.displayNameLabel,
                  controller: _displayName,
                  enabled: idle,
                  maxLength: 50,
                  textCapitalization: TextCapitalization.words,
                  // No autofill, as for any name that TailTag shows.
                  autofillHints: null,
                  textInputAction: TextInputAction.done,
                  errorText: state.displayNameError,
                  validator: (value) =>
                      _required(value, OnboardingStrings.displayNameEmpty),
                  onChanged: (_) =>
                      controller.clearFieldError(OnboardingField.displayName),
                  onSubmitted: (_) => _submit(),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    FocusRing(
                      child: CheckboxListTile(
                        key: const Key("onboarding-terms"),
                        value: _termsAccepted,
                        enabled: idle,
                        contentPadding: EdgeInsets.zero,
                        controlAffinity: ListTileControlAffinity.leading,
                        title: const Text(TermsOfUseStrings.agree),
                        onChanged: (value) =>
                            setState(() => _termsAccepted = value ?? false),
                      ),
                    ),
                    const TermsOfUseLink(key: Key("onboarding-terms-link")),
                  ],
                ),
                TailTagButton(
                  key: const Key("onboarding-continue"),
                  label: OnboardingStrings.submit,
                  loading: state.pending == OnboardingPending.save,
                  onPressed:
                      state.canContinue && !widget.avatarBusy && _termsAccepted
                      ? _submit
                      : null,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
