import "package:tailtag_mobile/core/api/api_failure.dart";
import "package:tailtag_mobile/core/api/api_transport.dart";

/// The server code for an account that operator records protect (#555).
const accountDeletionBlockedCode = "account_deletion_blocked";

/// What a deletion request ended with, when it did not fail.
enum AccountDeletionOutcome {
  /// The account, its data, and its Clerk user are gone.
  deleted,

  /// Operator records protect the account. Nothing changed.
  blocked,
}

/// Deletes the signed-in player's account with `DELETE /api/account/`.
///
/// Wire types stay inside this class: callers get an [AccountDeletionOutcome]
/// or an [ApiFailure].
final class AccountDeletionRepository {
  /// Creates a repository over the shared [_transport].
  const new(this._transport);

  final ApiTransport _transport;

  /// Asks the server to delete the account.
  ///
  /// A 401 counts as deleted (#555 G20): after a deletion only the tombstone
  /// rejects a still-valid session, so a retry after a lost 204 lands here.
  /// Every other failure throws its [ApiFailure], and the account is unchanged.
  Future<AccountDeletionOutcome> delete() async {
    try {
      await _transport.execute(
        operationId: "accountDestroy",
        call: (token) => _transport.account.accountDestroy(cancellation: token),
      );
    } on ApiUnauthenticatedFailure {
      return AccountDeletionOutcome.deleted;
    } on ApiConflictFailure catch (failure) {
      if (failure.code == accountDeletionBlockedCode) {
        return AccountDeletionOutcome.blocked;
      }
      rethrow;
    }
    return AccountDeletionOutcome.deleted;
  }
}
