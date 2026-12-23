import "package:flutter/foundation.dart";
import "package:tailtag_mobile/core/auth/auth_failure.dart";

/// The providers that a player can link to the account.
enum LinkedProvider {
  /// Google, on both platforms.
  google,

  /// Apple. Only iOS can add it or sign in with it.
  apple,
}

/// One verified email address of the signed-in player.
///
/// [address] goes on the sign-in methods screens only. Neither it nor [id]
/// enters a log, an error, or analytics.
@immutable
final class EmailMethod {
  /// Creates the item.
  const new({
    required this.id,
    required this.address,
    this.isPrimary = false,
    this.isLinked = false,
  });

  /// The opaque identifier that the change and remove operations take.
  final String id;

  /// The full address.
  final String address;

  /// Whether Clerk marks it as the main address.
  final bool isPrimary;

  /// Whether a linked account uses it. Clerk then refuses to remove it.
  final bool isLinked;

  /// Whether Apple made this address to hide the real one. It can stop
  /// working when the player disconnects Apple, and Clerk's codes reach it only
  /// after the owner registers the sender with Apple.
  bool get isAppleRelay =>
      address.toLowerCase().endsWith("@privaterelay.appleid.com");

  /// Leaves out the address and [id], so a printed item cannot leak them.
  @override
  String toString() => "EmailMethod";
}

/// One verified Google or Apple account of the signed-in player, with the
/// same privacy rule as [EmailMethod].
@immutable
final class LinkedAccount {
  /// Creates the item.
  const new({required this.id, required this.provider, this.address});

  /// The opaque identifier that the remove operation takes.
  final String id;

  /// Who runs the account.
  final LinkedProvider provider;

  /// The email address of the linked account, or null when unknown.
  final String? address;

  @override
  String toString() => "LinkedAccount(${provider.name})";
}

/// The verified sign-in methods of the signed-in player, without passkeys.
@immutable
final class SignInMethods {
  /// Creates the value.
  const new({
    required this.emails,
    required this.accounts,
    required this.emailCodeEnabled,
    required this.googleEnabled,
    required this.appleEnabled,
  });

  /// The verified email addresses.
  final List<EmailMethod> emails;

  /// The verified linked accounts.
  final List<LinkedAccount> accounts;

  /// Whether Clerk accepts email codes.
  final bool emailCodeEnabled;

  /// Whether Clerk accepts Google sign-in.
  final bool googleEnabled;

  /// Whether this device can sign in with Apple. Always false on Android.
  final bool appleEnabled;

  /// Whether the player can add Google now.
  bool get canAddGoogle => googleEnabled && !_has(LinkedProvider.google);

  /// Whether the player can add Apple now.
  bool get canAddApple => appleEnabled && !_has(LinkedProvider.apple);

  /// The last-method rule (#571 G6): whether another usable method stays when
  /// the method [id] goes away.
  ///
  /// A passkey never counts, because the server flag can hide passkeys. An
  /// Apple relay address never counts, because Clerk codes can fail to reach
  /// it.
  bool canRemove(String id) =>
      (emailCodeEnabled &&
          emails.any((email) => email.id != id && !email.isAppleRelay)) ||
      (googleEnabled && _has(LinkedProvider.google, except: id)) ||
      (appleEnabled && _has(LinkedProvider.apple, except: id));

  bool _has(LinkedProvider provider, {String? except}) => accounts.any(
    (account) => account.provider == provider && account.id != except,
  );
}

/// The result of a correct code for a new email address.
@immutable
final class EmailAdditionResult {
  /// Creates the value.
  const new({required this.emailId, this.oldAddressFailure});

  /// The identifier of the new address.
  final String emailId;

  /// Why a change could not remove the old address, or null. With a failure,
  /// both addresses can sign in.
  final AuthFailure? oldAddressFailure;

  @override
  String toString() => "EmailAdditionResult($oldAddressFailure)";
}
