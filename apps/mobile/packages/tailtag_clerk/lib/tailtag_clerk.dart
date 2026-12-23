/// A thin bridge to the native Clerk SDKs (email code access, Google access,
/// Apple access on iOS, passkeys, sign-in methods, session reload, and
/// tokens).
///
/// The native side only forwards calls and maps errors. No token, email
/// address, or Clerk identifier crosses the bridge except the values the
/// caller asks for ([TailTagClerk.getToken] returns a token, and
/// [TailTagClerk.listSignInMethods] returns the player's own addresses).
library;

import "dart:async";

import "package:flutter/services.dart";

/// The name of the method channel that carries the calls.
const String clerkMethodChannelName = "app.tailtag/clerk";

/// The name of the event channel that carries the state changes.
const String clerkStateChannelName = "app.tailtag/clerk/state";

/// What the native Clerk SDK reports about the session.
enum ClerkBridgeState {
  /// The native SDK has not finished loading.
  loading,

  /// The SDK has loaded and there is no active session.
  signedOut,

  /// The SDK has loaded and a session is active.
  signedIn,
}

/// Why a bridge call failed.
enum ClerkBridgeErrorCategory {
  /// The network could not be reached.
  connectivity,

  /// The verification code was wrong or has expired.
  invalidCode,

  /// There is no session, or the session was ended or revoked.
  sessionEnded,

  /// The native Clerk plugin is not available on this platform.
  unsupported,

  /// Clerk refused the request because of its rate limits.
  rateLimited,

  /// An account already uses the email address or the linked account.
  accountExists,

  /// Email sign-in found no account.
  accountNotFound,

  /// The provider sign-in cannot run on this device.
  providerUnavailable,

  /// The device or OS cannot use a passkey now.
  passkeyUnavailable,

  /// Clerk needs a fresh sign-in before an account change.
  reverificationRequired,

  /// Clerk refused to remove the last way to identify the account.
  lastMethodRequired,

  /// A linked account uses the email address, so Clerk keeps it.
  emailLinked,

  /// Anything else.
  unexpected,
}

/// One verified passkey, as the native side reports it.
///
/// [id] exists only to remove the passkey. Never log it.
final class ClerkPasskey {
  /// Creates the item.
  const new({
    required this.id,
    required this.name,
    required this.createdAt,
    this.lastUsedAt,
  });

  /// The opaque Clerk passkey identifier.
  final String id;

  /// The name that Clerk gave the passkey.
  final String name;

  /// When the passkey was added.
  final DateTime createdAt;

  /// When the passkey was last used, or null if never.
  final DateTime? lastUsedAt;

  @override
  String toString() => "ClerkPasskey($name)";
}

/// What remains for signing in if one passkey goes away. The native side
/// reads these values from fresh Clerk state. They carry no identifier.
final class ClerkRemovalFacts {
  /// Creates the facts.
  const new({
    required this.otherVerifiedPasskey,
    required this.usableEmail,
    required this.emailCodeEnabled,
    required this.verifiedGoogle,
    required this.googleEnabled,
    required this.verifiedApple,
    required this.appleEnabled,
  });

  /// Another verified passkey stays.
  final bool otherVerifiedPasskey;

  /// The account has a verified email address that is not an Apple relay
  /// address. Clerk codes can fail to reach a relay address.
  final bool usableEmail;

  /// The instance allows email codes as a first factor.
  final bool emailCodeEnabled;

  /// The account has a verified Google external account.
  final bool verifiedGoogle;

  /// The instance allows Google sign-in.
  final bool googleEnabled;

  /// The account has a verified Apple external account. Always false on
  /// Android.
  final bool verifiedApple;

  /// The instance allows Apple sign-in. Always false on Android.
  final bool appleEnabled;
}

/// One verified email address. Never log it.
final class ClerkEmail {
  /// Creates the item.
  const new({
    required this.id,
    required this.address,
    required this.primary,
    required this.linked,
  });

  /// The opaque Clerk identifier.
  final String id;

  /// The full address.
  final String address;

  /// Whether it is the primary address.
  final bool primary;

  /// Whether a linked account uses it.
  final bool linked;

  @override
  String toString() => "ClerkEmail";
}

/// One verified Google or Apple account. Never log it.
final class ClerkLinkedAccount {
  /// Creates the item.
  const new({required this.id, required this.isApple, this.address});

  /// The opaque Clerk identifier.
  final String id;

  /// Apple when true, and Google when false.
  final bool isApple;

  /// The email address of the linked account, or null.
  final String? address;

  @override
  String toString() => "ClerkLinkedAccount";
}

/// The verified methods of the signed-in user and the instance settings.
final class ClerkSignInMethods {
  /// Creates the value.
  const new({
    required this.emails,
    required this.accounts,
    required this.emailCodeEnabled,
    required this.googleEnabled,
    required this.appleEnabled,
  });

  /// The verified email addresses.
  final List<ClerkEmail> emails;

  /// The verified Google and Apple accounts.
  final List<ClerkLinkedAccount> accounts;

  /// The instance allows email codes as a first factor.
  final bool emailCodeEnabled;

  /// The instance allows Google sign-in.
  final bool googleEnabled;

  /// The instance allows Apple sign-in. Always false on Android.
  final bool appleEnabled;
}

/// What the native Apple confirmation returned (#561).
enum ClerkAppleAuthorizationResult {
  /// Apple confirmed. Only this result carries a code.
  granted,

  /// The player dismissed the Apple sheet.
  cancelled,

  /// The account has no verified Apple account. No sheet appeared.
  notLinked,

  /// The device uses a different Apple Account than the linked one.
  accountMismatch,
}

/// The result of an Apple confirmation. Never log [code].
final class ClerkAppleAuthorization {
  /// Creates the value.
  const new(this.result, [this.code]);

  /// What happened.
  final ClerkAppleAuthorizationResult result;

  /// The single-use authorization code. Only `granted` carries one.
  final String? code;

  @override
  String toString() => "ClerkAppleAuthorization(${result.name})";
}

/// A failed bridge call.
///
/// It carries only a [category]. The native message and details are never
/// read, so no failure can leak a token, an email address, or Clerk text.
final class ClerkBridgeException implements Exception {
  /// Creates an exception for [category].
  const new(this.category);

  /// The loggable category of this failure.
  final ClerkBridgeErrorCategory category;

  @override
  String toString() => "ClerkBridgeException(${category.name})";
}

/// The Dart side of the native Clerk bridge.
final class TailTagClerk {
  /// Creates a bridge over the default channels.
  new();

  static const MethodChannel _methods = MethodChannel(clerkMethodChannelName);
  static const EventChannel _stateEvents = EventChannel(clerkStateChannelName);

  /// Starts the native Clerk SDK with the publishable key.
  Future<void> configure({required String publishableKey}) =>
      _invoke<void>("configure", {"publishableKey": publishableKey});

  /// Starts an email code sign-in for [emailAddress] and sends the code.
  ///
  /// The native side binds to this attempt. Any earlier binding ends.
  Future<void> startEmailSignIn(String emailAddress) =>
      _invoke<void>("startEmailSignIn", {"emailAddress": emailAddress});

  /// Starts an email account creation for [emailAddress] and sends the
  /// code.
  ///
  /// The native side binds to this attempt. Any earlier binding ends.
  Future<void> startEmailSignUp(String emailAddress) =>
      _invoke<void>("startEmailSignUp", {"emailAddress": emailAddress});

  /// Sends a new code for the bound attempt.
  Future<void> resendEmailCode() => _invoke<void>("resendEmailCode");

  /// Verifies [code] against the bound attempt.
  ///
  /// Returns the native result name, for example `completed`. The native
  /// side returns `completed` only when the session is active.
  Future<String?> verifyEmailCode(String code) =>
      _invoke<String>("verifyEmailCode", {"code": code});

  /// Signs in or creates an account through Google.
  ///
  /// Returns the native result name: `completed`, `cancelled`, or
  /// `needsEmailCode`. The native side returns `completed` only when the
  /// session is active. For `needsEmailCode`, the native side binds to the
  /// attempt and has already sent the code. Any earlier binding ends.
  Future<String?> continueWithGoogle() => _invoke<String>("continueWithGoogle");

  /// Signs in or creates an account through Apple, on iOS only.
  ///
  /// The results are the same as for [continueWithGoogle]. Android has no
  /// Apple method, so the call fails with
  /// [ClerkBridgeErrorCategory.unsupported] there.
  Future<String?> continueWithApple() => _invoke<String>("continueWithApple");

  /// Whether the signed-in user has a verified Apple account.
  Future<bool> hasAppleAccount() async =>
      await _invoke<bool>("hasAppleAccount") ??
      (throw const ClerkBridgeException(ClerkBridgeErrorCategory.unexpected));

  /// Asks the linked Apple user to confirm, and returns a fresh
  /// authorization code. iOS only: Android fails with
  /// [ClerkBridgeErrorCategory.unsupported].
  ///
  /// It does not change the Clerk session.
  Future<ClerkAppleAuthorization> requestAppleAuthorizationCode() async {
    final raw = await _invoke<Map<Object?, Object?>>(
      "requestAppleAuthorizationCode",
    );
    return switch ((raw?["result"], raw?["code"])) {
      ("granted", final String code) when code.isNotEmpty =>
        ClerkAppleAuthorization(ClerkAppleAuthorizationResult.granted, code),
      ("cancelled", _) => const ClerkAppleAuthorization(
        ClerkAppleAuthorizationResult.cancelled,
      ),
      ("notLinked", _) => const ClerkAppleAuthorization(
        ClerkAppleAuthorizationResult.notLinked,
      ),
      ("accountMismatch", _) => const ClerkAppleAuthorization(
        ClerkAppleAuthorizationResult.accountMismatch,
      ),
      _ => throw const ClerkBridgeException(
        ClerkBridgeErrorCategory.unexpected,
      ),
    };
  }

  /// Whether the device and the Clerk instance allow passkeys now.
  ///
  /// Anything other than a native `true` is false.
  Future<bool> passkeyAvailability() async =>
      await _invoke<bool>("passkeyAvailability") ?? false;

  /// Signs in with a passkey from the system sheet.
  ///
  /// Returns the native result name: `completed` or `cancelled`. The native
  /// side returns `completed` only when the session is active.
  Future<String?> signInWithPasskey() => _invoke<String>("signInWithPasskey");

  /// Adds a passkey for the signed-in user.
  ///
  /// Returns `completed` only after Clerk verified the passkey, or
  /// `cancelled` when the player dismissed the sheet.
  Future<String?> createPasskey() => _invoke<String>("createPasskey");

  /// The signed-in user's verified passkeys, after a fresh client read.
  ///
  /// A malformed item fails the whole call as
  /// [ClerkBridgeErrorCategory.unexpected].
  Future<List<ClerkPasskey>> listPasskeys() async {
    final raw = await _invoke<List<Object?>>("listPasskeys");
    if (raw == null) {
      throw const ClerkBridgeException(ClerkBridgeErrorCategory.unexpected);
    }
    return [for (final item in raw) _passkeyFrom(item)];
  }

  /// What remains for signing in if [passkeyId] goes away, after a fresh
  /// client read. An unknown [passkeyId] fails as
  /// [ClerkBridgeErrorCategory.unexpected].
  Future<ClerkRemovalFacts> passkeyRemovalFacts(String passkeyId) async {
    final raw = await _invoke<Map<Object?, Object?>>("passkeyRemovalFacts", {
      "passkeyId": passkeyId,
    });
    bool fact(String key) => switch (raw?[key]) {
      final bool value => value,
      _ => throw const ClerkBridgeException(
        ClerkBridgeErrorCategory.unexpected,
      ),
    };
    return ClerkRemovalFacts(
      otherVerifiedPasskey: fact("otherVerifiedPasskey"),
      usableEmail: fact("usableEmail"),
      emailCodeEnabled: fact("emailCodeEnabled"),
      verifiedGoogle: fact("verifiedGoogle"),
      googleEnabled: fact("googleEnabled"),
      verifiedApple: fact("verifiedApple"),
      appleEnabled: fact("appleEnabled"),
    );
  }

  /// Deletes the verified passkey [passkeyId] of the signed-in user. An
  /// unknown [passkeyId] fails as [ClerkBridgeErrorCategory.unexpected]
  /// and deletes nothing.
  Future<void> removePasskey(String passkeyId) =>
      _invoke<void>("removePasskey", {"passkeyId": passkeyId});

  /// The signed-in user's verified email addresses and linked accounts,
  /// after a fresh client read. A malformed item fails the whole call as
  /// [ClerkBridgeErrorCategory.unexpected].
  Future<ClerkSignInMethods> listSignInMethods() async {
    final raw = await _invoke<Map<Object?, Object?>>("listSignInMethods");
    if (raw case {
      "emails": final List<Object?> emails,
      "accounts": final List<Object?> accounts,
      "emailCodeEnabled": final bool emailCodeEnabled,
      "googleEnabled": final bool googleEnabled,
      "appleEnabled": final bool appleEnabled,
    }) {
      return ClerkSignInMethods(
        emails: [for (final item in emails) _emailFrom(item)],
        accounts: [for (final item in accounts) _accountFrom(item)],
        emailCodeEnabled: emailCodeEnabled,
        googleEnabled: googleEnabled,
        appleEnabled: appleEnabled,
      );
    }
    throw const ClerkBridgeException(ClerkBridgeErrorCategory.unexpected);
  }

  /// Sends a code to [emailAddress] for the signed-in user, and binds to it.
  /// An unverified entry for the same address is used again.
  Future<void> startNewEmail(String emailAddress) =>
      _invoke<void>("startNewEmail", {"emailAddress": emailAddress});

  /// Sends another code to the bound new address.
  Future<void> resendNewEmailCode() => _invoke<void>("resendNewEmailCode");

  /// Verifies [code] for the bound new address and returns its identifier.
  Future<String> verifyNewEmail(String code) async {
    final id = await _invoke<String>("verifyNewEmail", {"code": code});
    if (id == null || id.isEmpty) {
      throw const ClerkBridgeException(ClerkBridgeErrorCategory.unexpected);
    }
    return id;
  }

  /// Makes the verified address [id] the primary one.
  Future<void> makeEmailPrimary(String id) =>
      _invoke<void>("makeEmailPrimary", {"id": id});

  /// Deletes the email address [id] of the signed-in user.
  Future<void> removeEmail(String id) =>
      _invoke<void>("removeEmail", {"id": id});

  /// Links Google in the SDK browser session. Returns `completed` only for a
  /// verified account, or `cancelled`.
  Future<String?> linkGoogle() => _invoke<String>("linkGoogle");

  /// Links Apple through the Apple sheet, on iOS only. The results are the
  /// same as for [linkGoogle].
  Future<String?> linkApple() => _invoke<String>("linkApple");

  /// Deletes the linked account [id] of the signed-in user.
  Future<void> removeLinkedAccount(String id) =>
      _invoke<void>("removeLinkedAccount", {"id": id});

  /// Loads the native session state again without clearing storage.
  Future<void> reload() => _invoke<void>("reload");

  /// The current session token, or null when no session is active.
  ///
  /// With [skipCache] set, the SDK fetches a fresh token from the server.
  Future<String?> getToken({bool skipCache = false}) =>
      _invoke<String>("getToken", {"skipCache": skipCache});

  /// Ends the current session.
  Future<void> signOut() => _invoke<void>("signOut");

  /// The state changes, one event per change.
  ///
  /// Values other than the three known states are ignored. A failure on the
  /// channel, such as a native SDK that could not start, arrives as a
  /// [ClerkBridgeException].
  Stream<ClerkBridgeState> get states =>
      _stateEvents.receiveBroadcastStream().transform(
        StreamTransformer<Object?, ClerkBridgeState>.fromHandlers(
          handleData: (event, sink) {
            final state = switch (event) {
              "loading" => ClerkBridgeState.loading,
              "signedOut" => ClerkBridgeState.signedOut,
              "signedIn" => ClerkBridgeState.signedIn,
              _ => null,
            };
            if (state != null) sink.add(state);
          },
          handleError: (error, stackTrace, sink) =>
              sink.addError(_exceptionFor(error), stackTrace),
        ),
      );

  Future<T?> _invoke<T>(
    String method, [
    Map<String, Object?>? arguments,
  ]) async {
    try {
      return await _methods.invokeMethod<T>(method, arguments);
    } on Object catch (error, stackTrace) {
      Error.throwWithStackTrace(_exceptionFor(error), stackTrace);
    }
  }

  /// Reads one passkey map: `id` and `name` strings, `createdAt` and an
  /// optional `lastUsedAt` in epoch milliseconds.
  static ClerkPasskey _passkeyFrom(Object? item) {
    if (item case final Map<Object?, Object?> map) {
      final lastUsedAt = map["lastUsedAt"];
      if (map
          case {
            "id": final String id,
            "name": final String name,
            "createdAt": final int createdAt,
          }
          when id.isNotEmpty && (lastUsedAt == null || lastUsedAt is int)) {
        return ClerkPasskey(
          id: id,
          name: name,
          createdAt: DateTime.fromMillisecondsSinceEpoch(createdAt),
          lastUsedAt: lastUsedAt is int
              ? DateTime.fromMillisecondsSinceEpoch(lastUsedAt)
              : null,
        );
      }
    }
    throw const ClerkBridgeException(ClerkBridgeErrorCategory.unexpected);
  }

  static ClerkEmail _emailFrom(Object? item) => switch (item) {
    {
      "id": final String id,
      "address": final String address,
      "primary": final bool primary,
      "linked": final bool linked,
    }
        when id.isNotEmpty && address.isNotEmpty =>
      ClerkEmail(id: id, address: address, primary: primary, linked: linked),
    _ => throw const ClerkBridgeException(ClerkBridgeErrorCategory.unexpected),
  };

  static ClerkLinkedAccount _accountFrom(Object? item) {
    if (item case {"id": final String id, "provider": final String provider}
        when id.isNotEmpty && (provider == "google" || provider == "apple")) {
      final address = item["address"];
      return ClerkLinkedAccount(
        id: id,
        isApple: provider == "apple",
        address: address is String && address.isNotEmpty ? address : null,
      );
    }
    throw const ClerkBridgeException(ClerkBridgeErrorCategory.unexpected);
  }

  static ClerkBridgeException _exceptionFor(Object error) {
    final category = switch (error) {
      MissingPluginException() => ClerkBridgeErrorCategory.unsupported,
      PlatformException(:final code) => switch (code) {
        "connectivity" => ClerkBridgeErrorCategory.connectivity,
        "invalidCode" => ClerkBridgeErrorCategory.invalidCode,
        "sessionEnded" => ClerkBridgeErrorCategory.sessionEnded,
        "unsupported" => ClerkBridgeErrorCategory.unsupported,
        "rateLimited" => ClerkBridgeErrorCategory.rateLimited,
        "accountExists" => ClerkBridgeErrorCategory.accountExists,
        "accountNotFound" => ClerkBridgeErrorCategory.accountNotFound,
        "providerUnavailable" => ClerkBridgeErrorCategory.providerUnavailable,
        "passkeyUnavailable" => ClerkBridgeErrorCategory.passkeyUnavailable,
        "reverificationRequired" =>
          ClerkBridgeErrorCategory.reverificationRequired,
        "lastMethodRequired" => ClerkBridgeErrorCategory.lastMethodRequired,
        "emailLinked" => ClerkBridgeErrorCategory.emailLinked,
        _ => ClerkBridgeErrorCategory.unexpected,
      },
      _ => ClerkBridgeErrorCategory.unexpected,
    };
    return ClerkBridgeException(category);
  }
}
