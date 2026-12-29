import "dart:async";

import "package:flutter_riverpod/flutter_riverpod.dart";
import "package:material_ui/material_ui.dart";
import "package:tailtag_mobile/core/auth/auth_failure.dart";
import "package:tailtag_mobile/core/auth/auth_providers.dart";
import "package:tailtag_mobile/core/auth/passkey.dart";
import "package:tailtag_mobile/core/feature_flags/feature_flags_providers.dart";
import "package:tailtag_mobile/core/ui/tailtag_theme.dart";
import "package:tailtag_mobile/core/ui/widgets/status_banner.dart";
import "package:tailtag_mobile/core/ui/widgets/tailtag_button.dart";
import "package:tailtag_mobile/core/ui/widgets/tailtag_text_field.dart";
import "package:tailtag_mobile/features/account_access/access_flow_controller.dart";
import "package:tailtag_mobile/features/account_access/access_scaffold.dart";
import "package:tailtag_mobile/features/account_access/account_access_strings.dart";
import "package:tailtag_mobile/features/account_access/email_address.dart";

/// Email entry for sign-in or account creation.
///
/// The link at the end opens the other one and keeps the typed address. The
/// sign-in screen also has "Sign in with a passkey" when the server flag is on
/// (#548) and passkeys work on this device.
class EmailEntryScreen extends ConsumerStatefulWidget {
  /// Creates the screen. [onCodeSent] opens code entry, also for a passkey
  /// attempt that needs an email code.
  const new({required this.onCodeSent, super.key});

  /// Opens code entry after Clerk sent a code.
  final VoidCallback onCodeSent;

  @override
  ConsumerState<EmailEntryScreen> createState() => _EmailEntryScreenState();
}

class _EmailEntryScreenState extends ConsumerState<EmailEntryScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _email = TextEditingController(
    text: ref.read(accessFlowProvider).email,
  );

  @override
  void dispose() {
    _email.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    if (!(_formKey.currentState?.validate() ?? false)) {
      return;
    }
    final sent = await ref
        .read(accessFlowProvider.notifier)
        .sendCode(_email.text);
    if (sent && mounted) {
      widget.onCodeSent();
    }
  }

  Future<void> _signInWithPasskey() async {
    final codeSent = await ref
        .read(accessFlowProvider.notifier)
        .continueWithPasskey();
    if (codeSent && mounted) {
      widget.onCodeSent();
    }
  }

  @override
  Widget build(BuildContext context) {
    final flow = ref.watch(accessFlowProvider);
    final notifier = ref.read(accessFlowProvider.notifier);
    final failure = flow.failure;
    final failedAction = flow.failedAction;
    final signIn = flow.mode == AccessMode.signIn;
    // Unknown while it loads. The button then does not show.
    final showPasskey =
        signIn &&
        ref.watch(passkeysEnabledProvider) &&
        ref.watch(passkeyAvailabilityProvider).value ==
            PasskeyAvailability.available;
    return PopScope(
      canPop: !flow.isPending,
      onPopInvokedWithResult: (didPop, _) {
        // A route change can pop this page while the tree builds, so the
        // flow changes after the frame.
        if (didPop) {
          scheduleMicrotask(notifier.reset);
        }
      },
      child: Form(
        key: _formKey,
        child: AccessScaffold(
          title: signIn
              ? AccountAccessStrings.signInTitle
              : AccountAccessStrings.createTitle,
          body: signIn ? AccountAccessStrings.signInBody : null,
          footer: Wrap(
            alignment: WrapAlignment.center,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                signIn
                    ? AccountAccessStrings.newPlayer
                    : AccountAccessStrings.haveAccount,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodyMedium,
              ),
              TailTagButton(
                key: const Key("access-switch-mode"),
                label: signIn
                    ? AccountAccessStrings.createAccount
                    : AccountAccessStrings.signIn,
                variant: TailTagButtonVariant.secondaryText,
                onPressed: flow.isPending ? null : notifier.switchMode,
              ),
            ],
          ),
          children: [
            if (failure != null)
              StatusBanner(
                key: const Key("access-failure"),
                tone: StatusTone.error,
                message: failedAction == null
                    ? AccountAccessStrings.failureMessage(failure)
                    : AccountAccessStrings.providerFailureMessage(
                        failedAction,
                        failure,
                      ),
                actionLabel: switch (failure) {
                  // A passkey failure does not concern the typed address.
                  _ when failedAction != null => null,
                  AuthAccountExistsFailure() =>
                    AccountAccessStrings.signInInstead,
                  AuthAccountNotFoundFailure() =>
                    AccountAccessStrings.createInstead,
                  _ => null,
                },
                onAction: notifier.switchMode,
              ),
            // Each mode is its own screen to the player, so a field error
            // does not follow the address to the other one.
            KeyedSubtree(
              key: ValueKey(flow.mode),
              child: TailTagTextField(
                key: const Key("access-email"),
                label: AccountAccessStrings.emailLabel,
                controller: _email,
                enabled: !flow.isPending,
                keyboardType: TextInputType.emailAddress,
                textInputAction: TextInputAction.done,
                autocorrect: false,
                enableSuggestions: false,
                autofillHints: const [AutofillHints.email],
                helperText: AccountAccessStrings.emailHelper,
                validator: (value) =>
                    isPlausibleEmailAddress((value ?? "").trim())
                    ? null
                    : AccountAccessStrings.emailInvalid,
                onSubmitted: (_) => _send(),
              ),
            ),
            TailTagButton(
              key: const Key("access-send-code"),
              label: AccountAccessStrings.sendCode,
              loading: flow.pending == AccessAction.send,
              onPressed: flow.isPending ? null : _send,
            ),
            if (showPasskey)
              TailTagButton(
                key: const Key("access-passkey"),
                label: AccountAccessStrings.signInWithPasskey,
                icon: Icons.key_outlined,
                variant: TailTagButtonVariant.secondary,
                loading: flow.pending == AccessAction.passkey,
                onPressed: flow.isPending ? null : _signInWithPasskey,
              ),
          ],
        ),
      ),
    );
  }
}
