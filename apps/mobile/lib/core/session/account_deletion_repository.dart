import "package:tailtag_api/tailtag_api.dart";
import "package:tailtag_mobile/core/api/api_failure.dart";
import "package:tailtag_mobile/core/api/api_transport.dart";

/// The server code for an account that operator records protect (#555).
const accountDeletionBlockedCode = "account_deletion_blocked";

/// The 401 code for a still-valid session of a deleted account (#555).
const accountDeletedCode = "account_deleted";

/// What a deletion request ended with, when it did not fail.
enum AccountDeletionOutcome {
  /// The server accepted the deletion, and the player's game data is gone.
  /// The Clerk user and the images can take about a day longer (#559).
  deleted,

  /// Operator records protect the account. Nothing changed.
  blocked,
}

/// Revokes the Apple grant and deletes the signed-in player's account.
///
/// Wire types stay inside this class: callers get an [AccountDeletionOutcome]
/// or an [ApiFailure].
final class AccountDeletionRepository {
  /// Creates a repository over the shared [_transport].
  const new(this._transport);

  final ApiTransport _transport;

  /// Asks the server to revoke the Apple grant of [authorizationCode]
  /// (#561). It deletes nothing.
  ///
  /// Null means that Apple confirmed the revocation. An outcome means that
  /// the server refused: an earlier deletion already finished, or operator
  /// records protect the account. Everything else throws an [ApiFailure].
  Future<AccountDeletionOutcome?> revokeApple(String authorizationCode) =>
      _outcomeOf(
        () => _transport.execute(
          operationId: "accountAppleRevocationCreate",
          call: (token) => _transport.account.accountAppleRevocationCreate(
            body: AppleRevocationPayload(authorizationCode: authorizationCode),
            cancellation: token,
          ),
        ),
      );

  /// Asks the server to delete the account.
  ///
  /// A 401 with the [accountDeletedCode] counts as deleted (#555 G20): the
  /// server tombstone rejects the old session, so a retry after a lost 204
  /// lands here. Any other 401, such as an expired or missing token, deleted
  /// nothing, so it throws like every other failure (#555 F1).
  Future<AccountDeletionOutcome> delete() async =>
      await _outcomeOf(
        () => _transport.execute(
          operationId: "accountDestroy",
          call: (token) =>
              _transport.account.accountDestroy(cancellation: token),
        ),
      ) ??
      AccountDeletionOutcome.deleted;

  /// Runs [call] and maps the two refusals that both requests share. Null
  /// means that the call succeeded.
  static Future<AccountDeletionOutcome?> _outcomeOf(
    Future<Object> Function() call,
  ) async {
    try {
      await call();
    } on ApiUnauthenticatedFailure catch (failure) {
      if (failure.code == accountDeletedCode) {
        return AccountDeletionOutcome.deleted;
      }
      rethrow;
    } on ApiConflictFailure catch (failure) {
      if (failure.code == accountDeletionBlockedCode) {
        return AccountDeletionOutcome.blocked;
      }
      rethrow;
    }
    return null;
  }
}
