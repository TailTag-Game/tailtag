import "dart:async";

import "package:flutter_riverpod/flutter_riverpod.dart";
import "package:material_ui/material_ui.dart";
import "package:tailtag_mobile/core/auth/auth_failure.dart";
import "package:tailtag_mobile/core/auth/sign_in_methods.dart";
import "package:tailtag_mobile/core/feature_flags/feature_flags_providers.dart";
import "package:tailtag_mobile/core/ui/tailtag_theme.dart";
import "package:tailtag_mobile/core/ui/tokens.dart";
import "package:tailtag_mobile/core/ui/ui_strings.dart";
import "package:tailtag_mobile/core/ui/widgets/focus_ring.dart";
import "package:tailtag_mobile/core/ui/widgets/status_banner.dart";
import "package:tailtag_mobile/core/ui/widgets/tailtag_button.dart";
import "package:tailtag_mobile/features/account_deletion/account_deletion_strings.dart";
import "package:tailtag_mobile/features/sign_in_methods/new_email_screen.dart";
import "package:tailtag_mobile/features/sign_in_methods/sign_in_methods_controller.dart";
import "package:tailtag_mobile/features/sign_in_methods/sign_in_methods_strings.dart";

enum _EmailAction { change, remove }

/// The signed-in screen that lists, adds, changes, and removes sign-in
/// methods (#571).
///
/// It needs no profile and no convention. While the player enters a new
/// address, it shows [NewEmailScreen] in its place. Close and system Back
/// wait while a change runs.
class SignInMethodsScreen extends ConsumerWidget {
  /// Creates the screen.
  const new({required this.onClose, required this.onOpenPasskeys, super.key});

  /// Leaves the screen. The app then derives the entry stage again.
  final VoidCallback onClose;

  /// Opens the passkey screen.
  final VoidCallback onOpenPasskeys;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(signInMethodsControllerProvider);
    final controller = ref.read(signInMethodsControllerProvider.notifier);
    ref.listen(
      signInMethodsControllerProvider.select((state) => state.notice),
      (previous, notice) {
        final text = SignInMethodsStrings.noticeMessage(notice);
        if (text != null) {
          ScaffoldMessenger.of(context)
            ..hideCurrentSnackBar()
            ..showSnackBar(SnackBar(content: Text(text)));
        }
        if (notice == SignInMethodsNotice.appleRemoved) {
          unawaited(_showAppleSteps(context));
        }
      },
    );
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop || !state.canClose) {
          return;
        }
        if (state.draft == null) {
          onClose();
        } else {
          controller.backFromEmail();
        }
      },
      child: state.draft == null
          ? _MethodList(onClose: onClose, onOpenPasskeys: onOpenPasskeys)
          : const NewEmailScreen(),
    );
  }

  /// Apple's own steps: TailTag stays in the player's Apple Account list.
  static Future<void> _showAppleSteps(BuildContext context) => showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      key: const Key("sign-in-methods-apple-steps"),
      title: const Text(SignInMethodsStrings.appleRemovedTitle),
      content: const Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: TokenSpacing.md,
        children: [
          Text(SignInMethodsStrings.appleRemovedBody),
          SelectableText(AccountDeletionStrings.appleUrl),
        ],
      ),
      actions: [
        TailTagButton(
          key: const Key("sign-in-methods-apple-steps-done"),
          label: SignInMethodsStrings.done,
          variant: TailTagButtonVariant.secondaryText,
          onPressed: () => Navigator.of(context).pop(),
        ),
      ],
    ),
  );
}

class _MethodList extends ConsumerWidget {
  const new({required this.onClose, required this.onOpenPasskeys});

  final VoidCallback onClose;
  final VoidCallback onOpenPasskeys;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(signInMethodsControllerProvider);
    final controller = ref.read(signInMethodsControllerProvider.notifier);
    final passkeysEnabled = ref.watch(passkeysEnabledProvider);
    final methods = state.methods;
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          key: const Key("sign-in-methods-close"),
          icon: const Icon(Icons.close),
          tooltip: SignInMethodsStrings.close,
          onPressed: state.canClose ? onClose : null,
        ),
        title: const Text(SignInMethodsStrings.title),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(TokenSpacing.xl),
          children: [
            Text(
              SignInMethodsStrings.intro,
              style: Theme.of(context).textTheme.bodyLarge,
            ),
            const SizedBox(height: TokenSpacing.lg),
            ..._banners(state, controller),
            if (methods == null && state.reading)
              const Center(
                child: Padding(
                  padding: EdgeInsets.all(TokenSpacing.lg),
                  child: CircularProgressIndicator(
                    semanticsLabel: UiStrings.loading,
                  ),
                ),
              ),
            if (methods != null) ...[
              const _Heading(SignInMethodsStrings.emailHeading),
              if (methods.emails.isEmpty)
                const Text(SignInMethodsStrings.noEmail),
              for (final email in methods.emails)
                _EmailRow(
                  email: email,
                  showPrimary: methods.emails.length > 1,
                  onAction: state.canChange
                      ? (action) => unawaited(
                          _onEmailAction(context, controller, email, action),
                        )
                      : null,
                ),
              _AddButton(
                key: const Key("sign-in-methods-add-email"),
                label: SignInMethodsStrings.addEmail,
                onPressed: state.canChange ? controller.startEmail : null,
              ),
              ..._provider(
                context,
                state,
                controller,
                LinkedProvider.google,
                heading: SignInMethodsStrings.googleHeading,
                canAdd: methods.canAddGoogle,
                addLabel: SignInMethodsStrings.addGoogle,
                adding: state.change == SignInMethodsChange.google,
                onAdd: controller.linkGoogle,
              ),
              ..._provider(
                context,
                state,
                controller,
                LinkedProvider.apple,
                heading: SignInMethodsStrings.appleHeading,
                canAdd: methods.canAddApple,
                addLabel: SignInMethodsStrings.addApple,
                adding: state.change == SignInMethodsChange.apple,
                onAdd: controller.linkApple,
              ),
            ],
            // The passkey screen reads its own list, so this row needs only
            // the server flag.
            if (passkeysEnabled) ...[
              const _Heading(SignInMethodsStrings.passkeyHeading),
              FocusRing(
                child: ListTile(
                  key: const Key("sign-in-methods-passkeys"),
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.key_outlined),
                  title: const Text(SignInMethodsStrings.managePasskeys),
                  trailing: const Icon(Icons.chevron_right),
                  enabled: state.canClose && !state.reading,
                  onTap: onOpenPasskeys,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  List<Widget> _banners(
    SignInMethodsState state,
    SignInMethodsController controller,
  ) {
    final failure = state.failure;
    final failedChange = state.failedChange;
    final unfinished = state.unfinished;
    final readFailure = state.readFailure;
    return [
      if (state.notice == SignInMethodsNotice.unconfirmed &&
          readFailure == null) ...[
        const StatusBanner(
          key: Key("sign-in-methods-unconfirmed"),
          tone: StatusTone.warning,
          message: SignInMethodsStrings.unconfirmed,
        ),
        const SizedBox(height: TokenSpacing.lg),
      ],
      if (failure != null && failedChange != null) ...[
        StatusBanner(
          key: const Key("sign-in-methods-failure"),
          tone: StatusTone.error,
          message: SignInMethodsStrings.failureMessage(failedChange, failure),
        ),
        const SizedBox(height: TokenSpacing.lg),
      ],
      if (unfinished != null && state.change == null) ...[
        StatusBanner(
          key: const Key("sign-in-methods-old-address"),
          tone: StatusTone.warning,
          message: switch (unfinished.failure) {
            AuthReverificationRequiredFailure() =>
              SignInMethodsStrings.reverification,
            AuthLastMethodRequiredFailure() =>
              SignInMethodsStrings.failureMessage(
                SignInMethodsChange.finishChange,
                unfinished.failure,
              ),
            _ => SignInMethodsStrings.oldAddressStays(
              unfinished.old.address,
              linked: unfinished.failure is AuthEmailLinkedFailure,
            ),
          },
          actionLabel: SignInMethodsStrings.removeOldAddress,
          onAction: state.canChange ? controller.finishEmailChange : null,
        ),
        const SizedBox(height: TokenSpacing.lg),
      ],
      if (readFailure != null) ...[
        StatusBanner(
          key: const Key("sign-in-methods-read-failure"),
          tone: StatusTone.error,
          message: readFailure is AuthConnectivityFailure
              ? UiStrings.noConnection
              : SignInMethodsStrings.readFailed,
        ),
        const SizedBox(height: TokenSpacing.md),
        TailTagButton(
          key: const Key("sign-in-methods-retry"),
          label: UiStrings.tryAgain,
          variant: TailTagButtonVariant.secondary,
          onPressed: controller.retryRead,
        ),
        const SizedBox(height: TokenSpacing.lg),
      ],
    ];
  }

  /// One provider section. It is absent when the player has no account of
  /// [provider] and cannot add one here.
  List<Widget> _provider(
    BuildContext context,
    SignInMethodsState state,
    SignInMethodsController controller,
    LinkedProvider provider, {
    required String heading,
    required bool canAdd,
    required String addLabel,
    required bool adding,
    required VoidCallback onAdd,
  }) {
    final methods = state.methods!;
    final accounts = [
      for (final account in methods.accounts)
        if (account.provider == provider) account,
    ];
    if (accounts.isEmpty && !canAdd) {
      return const [];
    }
    final name = SignInMethodsStrings.providerName(provider);
    // Android has no Apple flow, so a linked Apple account works elsewhere.
    final notHere =
        provider == LinkedProvider.apple &&
        Theme.of(context).platform == TargetPlatform.android;
    return [
      _Heading(heading),
      if (accounts.isEmpty) const Text(SignInMethodsStrings.notConnected),
      for (final account in accounts)
        ListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(account.address ?? SignInMethodsStrings.connected),
          subtitle: notHere
              ? const Text(SignInMethodsStrings.appleOnlyOnIphone)
              : null,
          trailing: IconButton(
            key: Key("sign-in-methods-remove-${provider.name}"),
            icon: const Icon(Icons.delete_outline),
            tooltip: SignInMethodsStrings.removeAccountLabel(provider),
            onPressed: state.canChange
                ? () => unawaited(
                    _confirmRemove(
                      context,
                      controller,
                      id: account.id,
                      name: name,
                      body: SignInMethodsStrings.removeAccountBody(
                        provider,
                        address:
                            methods.emails.any(
                              (email) =>
                                  email.address.toLowerCase() ==
                                  account.address?.toLowerCase(),
                            )
                            ? account.address
                            : null,
                      ),
                    ),
                  )
                : null,
          ),
        ),
      if (canAdd)
        _AddButton(
          key: Key("sign-in-methods-add-${provider.name}"),
          label: addLabel,
          loading: adding,
          onPressed: state.canChange ? onAdd : null,
        ),
    ];
  }

  Future<void> _onEmailAction(
    BuildContext context,
    SignInMethodsController controller,
    EmailMethod email,
    _EmailAction action,
  ) async {
    switch (action) {
      case _EmailAction.change:
        controller.startEmail(replacing: email);
      case _EmailAction.remove:
        await _confirmRemove(
          context,
          controller,
          id: email.id,
          name: email.address,
          body: SignInMethodsStrings.removeEmailBody,
        );
    }
  }

  /// Asks before a removal. Cancelling sends nothing.
  Future<void> _confirmRemove(
    BuildContext context,
    SignInMethodsController controller, {
    required String id,
    required String name,
    required String body,
  }) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(SignInMethodsStrings.removeTitle(name)),
        content: Text(body),
        actions: [
          TailTagButton(
            key: const Key("sign-in-methods-remove-cancel"),
            label: SignInMethodsStrings.cancel,
            variant: TailTagButtonVariant.secondaryText,
            onPressed: () => Navigator.of(context).pop(false),
          ),
          TailTagButton(
            key: const Key("sign-in-methods-remove-confirm"),
            label: SignInMethodsStrings.remove,
            variant: TailTagButtonVariant.destructive,
            onPressed: () => Navigator.of(context).pop(true),
          ),
        ],
      ),
    );
    if ((confirmed ?? false) && context.mounted) {
      await controller.remove(id);
    }
  }
}

class _Heading extends StatelessWidget {
  const new(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(
      top: TokenSpacing.lg,
      bottom: TokenSpacing.sm,
    ),
    child: Semantics(
      header: true,
      child: Text(text, style: Theme.of(context).textTheme.titleMedium),
    ),
  );
}

class _AddButton extends StatelessWidget {
  const new({
    required this.label,
    required this.onPressed,
    this.loading = false,
    super.key,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool loading;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: TokenSpacing.sm),
    child: TailTagButton(
      label: label,
      icon: Icons.add,
      variant: TailTagButtonVariant.secondary,
      loading: loading,
      onPressed: onPressed,
    ),
  );
}

class _EmailRow extends StatelessWidget {
  const new({
    required this.email,
    required this.showPrimary,
    required this.onAction,
  });

  final EmailMethod email;
  final bool showPrimary;
  final ValueChanged<_EmailAction>? onAction;

  @override
  Widget build(BuildContext context) {
    final notes = [
      if (showPrimary && email.isPrimary) SignInMethodsStrings.mainAddress,
      if (email.isAppleRelay) SignInMethodsStrings.relayAddress,
    ];
    return ListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(email.address),
      subtitle: notes.isEmpty ? null : Text(notes.join(". ")),
      trailing: PopupMenuButton<_EmailAction>(
        tooltip: SignInMethodsStrings.emailActions(email.address),
        enabled: onAction != null,
        onSelected: onAction,
        itemBuilder: (context) => const [
          PopupMenuItem(
            key: Key("sign-in-methods-email-change"),
            value: _EmailAction.change,
            child: Text(SignInMethodsStrings.changeEmail),
          ),
          PopupMenuItem(
            key: Key("sign-in-methods-email-remove"),
            value: _EmailAction.remove,
            child: Text(SignInMethodsStrings.remove),
          ),
        ],
      ),
    );
  }
}
