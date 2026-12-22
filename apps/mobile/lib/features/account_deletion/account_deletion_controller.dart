import "package:flutter/foundation.dart";
import "package:flutter_riverpod/flutter_riverpod.dart";
import "package:tailtag_mobile/core/api/api_failure.dart";
import "package:tailtag_mobile/core/auth/apple_authorization.dart";
import "package:tailtag_mobile/core/auth/auth_failure.dart";
import "package:tailtag_mobile/core/auth/auth_providers.dart";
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
  const new({
    this.deleting = false,
    this.failure,
    this.needsAppleChoice = false,
  });

  /// Whether a deletion request is running.
  final bool deleting;

  /// The failure of the last request, or null.
  final AccountDeletionFailure? failure;

  /// Whether the Apple grant stays, so the player must choose between
  /// another try and a deletion without the revocation (#561).
  final bool needsAppleChoice;
}

/// What this device can do about the player's Apple grant (#561).
enum AppleRemoval {
  /// The account has no Apple account, or iOS could not tell.
  none,

  /// iOS asks Apple to confirm and removes TailTag from the Apple Account.
  automatic,

  /// Android has no native Apple flow, so the player follows Apple's steps.
  manual,
}

/// The note while the answer is not known. The manual note starts with "If",
/// so Android can show it in doubt.
AppleRemoval get appleRemovalInDoubt =>
    defaultTargetPlatform == TargetPlatform.iOS
    ? AppleRemoval.none
    : AppleRemoval.manual;

/// Decides which Apple note the screen shows. It never fails.
final FutureProvider<AppleRemoval> appleRemovalProvider =
    FutureProvider.autoDispose<AppleRemoval>((ref) async {
      final session = ref.watch(authSessionProvider);
      final onIos = defaultTargetPlatform == TargetPlatform.iOS;
      try {
        if (!await session.hasAppleAccount()) {
          return AppleRemoval.none;
        }
      } on AuthFailure {
        return appleRemovalInDoubt;
      }
      return onIos ? AppleRemoval.automatic : AppleRemoval.manual;
    });

/// Runs one account deletion at a time (#555).
///
/// On iOS it first revokes the Apple grant of a linked player (#561). A
/// failed revocation never blocks the deletion, but the player decides.
final class AccountDeletionController extends Notifier<AccountDeletionState> {
  /// Whether the Apple step is over, so a retry repeats only the deletion.
  ///
  /// It is over when no grant is left, and also after the first delete
  /// request: that request can succeed with a lost answer, so a later choice
  /// must not say that nothing is deleted.
  bool _appleDone = false;

  @override
  AccountDeletionState build() => const AccountDeletionState();

  /// Asks the server to delete the account. Returns true when the account
  /// is gone, so the screen can finish the sign-out.
  ///
  /// With [withoutApple], it skips the Apple revocation.
  Future<bool> delete({bool withoutApple = false}) async {
    if (state.deleting) {
      return false;
    }
    state = const AccountDeletionState(deleting: true);
    if (!withoutApple &&
        !_appleDone &&
        defaultTargetPlatform == TargetPlatform.iOS) {
      final refusal = await _revokeApple();
      if (!ref.mounted) {
        return refusal == AccountDeletionOutcome.deleted;
      }
      if (refusal != null) {
        return _finish(refusal);
      }
      if (!_appleDone) {
        state = const AccountDeletionState(needsAppleChoice: true);
        return false;
      }
    }
    _appleDone = true;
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
    return _finish(outcome);
  }

  /// Sets [_appleDone] when no Apple grant is left to revoke. Returns an
  /// outcome only when the server refused the account itself.
  Future<AccountDeletionOutcome?> _revokeApple() async {
    final repository = ref.read(accountDeletionRepositoryProvider);
    try {
      switch (await ref.read(authSessionProvider).requestAppleAuthorization()) {
        case AppleAuthorizationNotLinked():
          _appleDone = true;
        case AppleAuthorizationCancelled():
          break;
        case AppleAuthorizationGranted(:final code):
          final refusal = await repository.revokeApple(code);
          _appleDone = refusal == null;
          return refusal;
      }
    } on AuthFailure {
      // The player chooses what happens next.
    } on ApiFailure {
      // The same choice. A new try needs a new code.
    }
    return null;
  }

  bool _finish(AccountDeletionOutcome outcome) {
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
