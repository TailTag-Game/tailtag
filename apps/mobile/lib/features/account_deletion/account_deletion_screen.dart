import "dart:async";

import "package:flutter_riverpod/flutter_riverpod.dart";
import "package:material_ui/material_ui.dart";
import "package:tailtag_mobile/core/privacy/privacy_policy.dart";
import "package:tailtag_mobile/core/ui/tailtag_theme.dart";
import "package:tailtag_mobile/core/ui/tokens.dart";
import "package:tailtag_mobile/core/ui/widgets/status_banner.dart";
import "package:tailtag_mobile/core/ui/widgets/tailtag_button.dart";
import "package:tailtag_mobile/features/account_deletion/account_deletion_controller.dart";
import "package:tailtag_mobile/features/account_deletion/account_deletion_strings.dart";

/// The signed-in account deletion screen (#555).
///
/// It lists what TailTag deletes and asks for confirmation before it sends
/// the request. It needs no profile and no convention. Close and system
/// Back call [onClose], except while the request runs.
class AccountDeletionScreen extends ConsumerWidget {
  /// Creates the screen.
  const new({required this.onClose, required this.onDeleted, super.key});

  /// Leaves the screen. The app then derives the entry stage again.
  final VoidCallback onClose;

  /// Finishes after the server deleted the account: sign out and show the
  /// account screen.
  final Future<void> Function() onDeleted;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(accountDeletionControllerProvider);
    final textTheme = Theme.of(context).textTheme;
    final failure = state.failure;
    final canLeave = !state.deleting;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop && canLeave) {
          onClose();
        }
      },
      child: Scaffold(
        appBar: AppBar(
          leading: IconButton(
            key: const Key("account-deletion-close"),
            icon: const Icon(Icons.close),
            tooltip: AccountDeletionStrings.close,
            onPressed: canLeave ? onClose : null,
          ),
          title: const Text(AccountDeletionStrings.title),
        ),
        body: SafeArea(
          child: ListView(
            padding: const EdgeInsets.all(TokenSpacing.xl),
            children: [
              Text(AccountDeletionStrings.intro, style: textTheme.bodyLarge),
              const SizedBox(height: TokenSpacing.lg),
              Text(
                AccountDeletionStrings.deletesHeading,
                style: textTheme.titleMedium,
              ),
              const SizedBox(height: TokenSpacing.sm),
              for (final item in AccountDeletionStrings.deletes)
                Padding(
                  padding: const EdgeInsets.only(bottom: TokenSpacing.xs),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text("•  ", style: textTheme.bodyMedium),
                      Expanded(child: Text(item, style: textTheme.bodyMedium)),
                    ],
                  ),
                ),
              const SizedBox(height: TokenSpacing.lg),
              Text(
                AccountDeletionStrings.appleNote,
                style: textTheme.bodyMedium,
              ),
              const SizedBox(height: TokenSpacing.xs),
              SelectableText(
                AccountDeletionStrings.appleUrl,
                key: const Key("account-deletion-apple-url"),
                style: textTheme.bodyMedium,
              ),
              if (failure != null) ...[
                const SizedBox(height: TokenSpacing.lg),
                StatusBanner(
                  key: const Key("account-deletion-failure"),
                  tone: failure == AccountDeletionFailure.blocked
                      ? StatusTone.warning
                      : StatusTone.error,
                  message: failure == AccountDeletionFailure.blocked
                      ? AccountDeletionStrings.blocked
                      : AccountDeletionStrings.retry,
                ),
              ],
              const SizedBox(height: TokenSpacing.xl),
              TailTagButton(
                key: const Key("account-deletion-delete"),
                label: AccountDeletionStrings.delete,
                variant: TailTagButtonVariant.destructive,
                loading: state.deleting,
                onPressed:
                    state.deleting || failure == AccountDeletionFailure.blocked
                    ? null
                    : () => unawaited(_confirmDelete(context, ref)),
              ),
              const SizedBox(height: TokenSpacing.md),
              const Center(
                child: PrivacyPolicyLink(
                  key: Key("account-deletion-privacy-policy"),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Asks before the deletion. Cancelling sends nothing.
  Future<void> _confirmDelete(BuildContext context, WidgetRef ref) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text(AccountDeletionStrings.confirmTitle),
        content: const Text(AccountDeletionStrings.confirmBody),
        actions: [
          TailTagButton(
            key: const Key("account-deletion-cancel"),
            label: AccountDeletionStrings.cancel,
            variant: TailTagButtonVariant.secondaryText,
            onPressed: () => Navigator.of(context).pop(false),
          ),
          TailTagButton(
            key: const Key("account-deletion-confirm"),
            label: AccountDeletionStrings.confirm,
            variant: TailTagButtonVariant.destructive,
            onPressed: () => Navigator.of(context).pop(true),
          ),
        ],
      ),
    );
    if (!(confirmed ?? false) || !context.mounted) {
      return;
    }
    final deleted = await ref
        .read(accountDeletionControllerProvider.notifier)
        .delete();
    if (deleted) {
      await onDeleted();
    }
  }
}
