import "package:tailtag_mobile/core/auth/auth_failure.dart";
import "package:tailtag_mobile/core/auth/sign_in_methods.dart";
import "package:tailtag_mobile/core/ui/ui_strings.dart";
import "package:tailtag_mobile/features/sign_in_methods/sign_in_methods_controller.dart";

/// The English text of the sign-in methods screens (#571).
abstract final class SignInMethodsStrings {
  /// The screen title.
  static const title = "Sign-in methods";

  /// The close action.
  static const close = "Close";

  /// The screen text.
  static const intro =
      "These are the ways you can sign in to TailTag. Add a second one, so "
      "you can still sign in if you lose the first.";

  /// The email section heading.
  static const emailHeading = "Email";

  /// The Google section heading.
  static const googleHeading = "Google";

  /// The Apple section heading.
  static const appleHeading = "Apple";

  /// The passkey section heading.
  static const passkeyHeading = "Passkeys";

  /// The text for an account with no email address.
  static const noEmail = "No email address.";

  /// The text for a provider with no linked account.
  static const notConnected = "Not connected.";

  /// The note on the main address, when there is more than one.
  static const mainAddress = "Main address";

  /// The note on an Apple relay address.
  static const relayAddress = "Private address from Apple";

  /// The note on a linked Apple account on Android.
  static const appleOnlyOnIphone =
      "You can sign in with Apple only on an iPhone.";

  /// The row title of a linked account with no known address.
  static const connected = "Connected";

  /// The action that adds an email address.
  static const addEmail = "Add an email";

  /// The action that links Google.
  static const addGoogle = "Add Google";

  /// The action that links Apple.
  static const addApple = "Add Apple";

  /// The action that replaces an email address.
  static const changeEmail = "Change";

  /// The action that removes a method.
  static const remove = "Remove";

  /// The action that keeps the method.
  static const cancel = "Cancel";

  /// The row that opens the passkey screen.
  static const managePasskeys = "Manage passkeys";

  /// The label of the actions menu of the email [address].
  static String emailActions(String address) => "Options for $address";

  /// The label of the remove action of a linked account.
  static String removeAccountLabel(LinkedProvider provider) =>
      "Remove ${providerName(provider)}";

  /// The brand name of [provider].
  static String providerName(LinkedProvider provider) => switch (provider) {
    LinkedProvider.google => "Google",
    LinkedProvider.apple => "Apple",
  };

  /// The email entry title for another address.
  static const addEmailTitle = "Add an email";

  /// The email entry title for a change.
  static const changeEmailTitle = "Change email";

  /// The email entry text while [address] is being replaced.
  static String changeBody(String address) =>
      "The new address replaces $address. After that, $address can no longer "
      "sign in to your account.";

  /// The email entry text for another address.
  static const addBody = "You can sign in with any address on your account.";

  /// The email field helper text.
  static const emailHelper = "We send a code to this address.";

  /// The email field error for an address that is already on the account.
  static const alreadyYours = "This address is already on your account.";

  /// The action that returns from code entry to email entry.
  static const otherAddress = "Use another address";

  /// The confirmation dialog title.
  static String removeTitle(String name) => "Remove $name?";

  /// The confirmation text for an email address.
  static const removeEmailBody =
      "You can no longer sign in to TailTag with this address.";

  /// The confirmation text for a linked account. An [address] that stays on
  /// the account still signs in, and Clerk links a provider account with the
  /// same address again.
  static String removeAccountBody(LinkedProvider provider, {String? address}) =>
      address == null
      ? "You can no longer sign in to TailTag with this "
            "${providerName(provider)} account."
      : "$address can stay on your account as an email address. While it is "
            "there, this ${providerName(provider)} account can still sign in. "
            "To stop that, remove the address too.";

  /// The title of the dialog after Apple was removed.
  static const appleRemovedTitle = "Apple removed";

  /// The text of that dialog. Apple keeps its own list, and Apple's page
  /// follows the text.
  static const appleRemovedBody =
      "TailTag can still show in your Apple Account. You can remove it there. "
      "Apple explains how at:";

  /// The action that closes that dialog.
  static const done = "Done";

  /// The snackbar after a confirmed change, or null for no snackbar.
  static String? noticeMessage(SignInMethodsNotice? notice) => switch (notice) {
    SignInMethodsNotice.emailAdded => "Email added",
    SignInMethodsNotice.emailChanged => "Email changed",
    SignInMethodsNotice.googleAdded => "Google added",
    SignInMethodsNotice.appleAdded => "Apple added",
    SignInMethodsNotice.removed => "Sign-in method removed",
    SignInMethodsNotice.appleRemoved ||
    SignInMethodsNotice.unconfirmed ||
    null => null,
  };

  /// The notice after a change with an unknown outcome.
  static const unconfirmed =
      "We cannot confirm the change. These are your current sign-in methods.";

  /// The read failure text.
  static const readFailed = "TailTag could not load your sign-in methods.";

  /// The banner after a change that could not remove the old [address].
  static String oldAddressStays(String address, {required bool linked}) =>
      linked
      ? "Your new address works. $address still works too, because your "
            "Google or Apple account uses it. Remove that account first, then "
            "try again."
      : "Your new address works. $address still works too, because we could "
            "not remove it.";

  /// The action that removes the old address again.
  static const removeOldAddress = "Remove the old address";

  /// The text when Clerk demands a fresh sign-in. It must not send a player
  /// who lost the only other method out of the account (#571 G1).
  static const reverification =
      "TailTag needs a fresh sign-in before it makes this change. Do not sign "
      "out unless you can still use one of the sign-in methods below.";

  /// The banner text for a [change] that failed with [failure].
  static String failureMessage(
    SignInMethodsChange change,
    AuthFailure failure,
  ) => switch (failure) {
    AuthAccountExistsFailure() => switch (change) {
      SignInMethodsChange.google =>
        "Another TailTag account uses this Google account.",
      SignInMethodsChange.apple =>
        "Another TailTag account uses this Apple Account.",
      _ => "Another TailTag account uses this email address.",
    },
    AuthLastMethodRequiredFailure() =>
      "Add another way to sign in before you remove this one. Passkeys and "
          "private Apple addresses do not count.",
    AuthEmailLinkedFailure() =>
      "Your Google or Apple account uses this address. Remove that account "
          "first.",
    AuthReverificationRequiredFailure() => reverification,
    AuthInvalidCodeFailure() =>
      "That code is wrong or has expired. Check it, or send a new code.",
    AuthRateLimitedFailure() =>
      "Too many attempts. Wait a few minutes, then try again.",
    AuthSessionEndedFailure() => switch (change) {
      SignInMethodsChange.verifyCode || SignInMethodsChange.resendCode =>
        "This code request has ended. Enter the address again.",
      _ => "Your session has ended. Sign in again.",
    },
    AuthProviderUnavailableFailure() =>
      "Sign in with Apple is not available on this device. Sign in to your "
          "Apple Account in Settings, then try again.",
    AuthConnectivityFailure() => UiStrings.noConnection,
    _ => UiStrings.unknownError,
  };
}
