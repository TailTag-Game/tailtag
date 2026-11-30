import "package:flutter/foundation.dart";
import "package:flutter_riverpod/flutter_riverpod.dart";
import "package:tailtag_mobile/core/api/api_failure.dart";
import "package:tailtag_mobile/core/session/account_deletion_providers.dart";
import "package:tailtag_mobile/core/session/account_deletion_repository.dart";

/// Why the last deletion did not happen.
enum AccountDeletionFailure {
  /// The deletion did not finish, and a retry is safe.
  retry,

  /// Operator records protect the account. A retry gives the same result.
  blocked,
}

/// What the account deletion screen shows. It lives in memory only.
@immutable
final class AccountDeletionState {
  /// Creates a state.
  const new({this.deleting = false, this.failure});

  /// Whether a deletion request is running.
  final bool deleting;

  /// The failure of the last request, or null.
  final AccountDeletionFailure? failure;
}

/// Runs one account deletion request at a time (#555).
final class AccountDeletionController extends Notifier<AccountDeletionState> {
  @override
  AccountDeletionState build() => const AccountDeletionState();

  /// Asks the server to delete the account. Returns true when the account
  /// is gone, so the screen can finish the sign-out.
  Future<bool> delete() async {
    if (state.deleting) {
      return false;
    }
    state = const AccountDeletionState(deleting: true);
    final AccountDeletionOutcome outcome;
    try {
      outcome = await ref.read(accountDeletionRepositoryProvider).delete();
    } on ApiFailure {
      if (ref.mounted) {
        state = const AccountDeletionState(
          failure: AccountDeletionFailure.retry,
        );
      }
      return false;
    }
    if (!ref.mounted) {
      return outcome == AccountDeletionOutcome.deleted;
    }
    switch (outcome) {
      case AccountDeletionOutcome.deleted:
        // The screen stays busy until the app leaves it.
        return true;
      case AccountDeletionOutcome.blocked:
        state = const AccountDeletionState(
          failure: AccountDeletionFailure.blocked,
        );
        return false;
    }
  }
}

/// The controller of the account deletion screen.
final NotifierProvider<AccountDeletionController, AccountDeletionState>
accountDeletionControllerProvider =
    NotifierProvider.autoDispose<
      AccountDeletionController,
      AccountDeletionState
    >(AccountDeletionController.new);
