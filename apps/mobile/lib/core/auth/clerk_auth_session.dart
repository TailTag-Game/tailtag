import "dart:async";

import "package:tailtag_clerk/tailtag_clerk.dart";
import "package:tailtag_mobile/core/api/api_failure.dart";
import "package:tailtag_mobile/core/auth/apple_authorization.dart";
import "package:tailtag_mobile/core/auth/auth_attempt_result.dart";
import "package:tailtag_mobile/core/auth/auth_failure.dart";
import "package:tailtag_mobile/core/auth/auth_session.dart";
import "package:tailtag_mobile/core/auth/auth_state.dart";
import "package:tailtag_mobile/core/auth/passkey.dart";
import "package:tailtag_mobile/core/auth/sign_in_methods.dart";
import "package:tailtag_mobile/core/auth/token_fetch_categories.dart";

/// The [AuthSession] backed by the native Clerk SDKs.
///
/// This is the only app file that imports `package:tailtag_clerk`. TailTag
/// adds no storage for sessions or tokens: each native SDK keeps the session
/// in its own secure storage.
final class ClerkAuthSession implements AuthSession {
  /// Creates a session over a native bridge. Call [start] before use.
  ///
  /// `onTokenFetchFailure` receives the error category name of each failed
  /// token fetch, for diagnostics (#581).
  new({
    required this._bridge,
    required this._publishableKey,
    this._onTokenFetchFailure,
  });

  /// Creates a session over the real native bridge.
  factory native({
    required String publishableKey,
    void Function(String category)? onTokenFetchFailure,
  }) => ClerkAuthSession(
    bridge: TailTagClerk(),
    publishableKey: publishableKey,
    onTokenFetchFailure: onTokenFetchFailure,
  );

  final TailTagClerk _bridge;
  final String _publishableKey;
  final void Function(String category)? _onTokenFetchFailure;
  final StreamController<AuthState> _controller =
      StreamController<AuthState>.broadcast();
  StreamSubscription<ClerkBridgeState>? _subscription;
  AuthState _state = const AuthRestoring();
  bool _disposed = false;
  bool _attemptPending = false;

  @override
  AuthState get state => _state;

  @override
  Stream<AuthState> get states => _controller.stream;

  /// Starts the native SDK, then follows its state.
  ///
  /// It never throws. If the SDK cannot start, the state becomes
  /// [AuthFailed]. When the returned future completes, the session is
  /// already subscribed to the native state events.
  Future<void> start() async {
    try {
      await _bridge.configure(publishableKey: _publishableKey);
    } on Object catch (error) {
      _set(AuthFailed(_failureFor(error)));
      return;
    }
    if (_disposed) {
      return;
    }
    _subscription = _bridge.states.listen(
      (event) => _set(switch (event) {
        ClerkBridgeState.loading => const AuthRestoring(),
        ClerkBridgeState.signedOut => const AuthSignedOut(),
        ClerkBridgeState.signedIn => const AuthSignedIn(),
      }),
      onError: (Object error) => _set(AuthFailed(_failureFor(error))),
    );
  }

  /// Stops following the native state and closes [states].
  void dispose() {
    _disposed = true;
    unawaited(_subscription?.cancel());
    unawaited(_controller.close());
  }

  /// Null unless signed in. A signed-in session with no token throws, so
  /// the request is never sent without one (#540).
  @override
  Future<String?> token() async {
    if (_state is! AuthSignedIn) {
      return null;
    }
    final String? token;
    try {
      token = await _bridge.getToken();
    } on ClerkBridgeException catch (error) {
      _reportTokenFetchFailure(error.category.name);
      throw error.category == ClerkBridgeErrorCategory.sessionEnded
          ? const ApiUnauthenticatedFailure()
          : const ApiConnectivityFailure();
    } on Object {
      _reportTokenFetchFailure(ClerkBridgeErrorCategory.unexpected.name);
      throw const ApiConnectivityFailure();
    }
    if (token == null || token.isEmpty) {
      // Native returns no token only when the session is not active.
      _reportTokenFetchFailure(missingTokenCategory);
      throw const ApiUnauthenticatedFailure();
    }
    return token;
  }

  void _reportTokenFetchFailure(String category) {
    try {
      _onTokenFetchFailure?.call(category);
    } on Object {
      // A broken diagnostics hook must never change the token outcome.
    }
  }

  @override
  Future<void> startEmailSignIn(String emailAddress) =>
      _attempt(() => _bridge.startEmailSignIn(emailAddress));

  @override
  Future<void> startEmailSignUp(String emailAddress) =>
      _attempt(() => _bridge.startEmailSignUp(emailAddress));

  @override
  Future<void> resendEmailCode() => _attempt(_bridge.resendEmailCode);

  /// The state is not set here: [AuthSignedIn] comes only from the native
  /// state events, which report the SDK session status.
  @override
  Future<AuthAttemptResult> verifyEmailCode(String code) =>
      _attempt(() async => _resultFor(await _bridge.verifyEmailCode(code)));

  /// The contract allows only three failures here. The native side maps
  /// Clerk errors with the shared email table, so any other category, such
  /// as a rate limit, becomes [AuthUnexpectedFailure].
  @override
  Future<AuthAttemptResult> continueWithGoogle() =>
      _provider(_bridge.continueWithGoogle);

  /// Like [continueWithGoogle], and [AuthUnsupportedFailure] also stays,
  /// because Android has no Apple flow. Its plugin has no Apple method.
  @override
  Future<AuthAttemptResult> continueWithApple() =>
      _provider(_bridge.continueWithApple, allowUnsupported: true);

  /// Runs one provider [call]. The state is not set here: [AuthSignedIn]
  /// comes only from the native state events, which report the SDK session
  /// status. Only the allowed failure categories stay. Every other one
  /// becomes [AuthUnexpectedFailure].
  Future<AuthAttemptResult> _provider(
    Future<String?> Function() call, {
    bool allowUnsupported = false,
  }) => _narrowed(
    () => _attempt(() async => _resultFor(await call())),
    (failure) => switch (failure) {
      AuthProviderUnavailableFailure() || AuthConnectivityFailure() => true,
      AuthUnsupportedFailure() => allowUnsupported,
      _ => false,
    },
  );

  @override
  Future<bool> hasAppleAccount() async {
    try {
      return await _bridge.hasAppleAccount();
    } on Object catch (error) {
      throw _failureFor(error);
    }
  }

  @override
  Future<AppleAuthorizationResult> requestAppleAuthorization() =>
      _attempt(() async {
        final authorization = await _bridge.requestAppleAuthorizationCode();
        return switch (authorization.result) {
          ClerkAppleAuthorizationResult.granted => AppleAuthorizationGranted(
            authorization.code!,
          ),
          ClerkAppleAuthorizationResult.cancelled =>
            const AppleAuthorizationCancelled(),
          ClerkAppleAuthorizationResult.notLinked =>
            const AppleAuthorizationNotLinked(),
          ClerkAppleAuthorizationResult.accountMismatch =>
            throw const AuthUnexpectedFailure(),
        };
      });

  @override
  Future<PasskeyAvailability> passkeyAvailability() async {
    try {
      return await _bridge.passkeyAvailability()
          ? PasskeyAvailability.available
          : PasskeyAvailability.unavailable;
    } on Object {
      return PasskeyAvailability.unavailable;
    }
  }

  /// Only `completed` and `cancelled` are passkey results. An email code
  /// never follows a passkey, so `needsEmailCode` is unexpected.
  @override
  Future<AuthAttemptResult> signInWithPasskey() => _narrowed(
    () => _attempt(
      () async => _passkeyResultFor(await _bridge.signInWithPasskey()),
    ),
    (failure) => switch (failure) {
      AuthPasskeyUnavailableFailure() ||
      AuthAccountNotFoundFailure() ||
      AuthConnectivityFailure() => true,
      _ => false,
    },
  );

  @override
  Future<AuthAttemptResult> createPasskey() => _narrowed(
    () =>
        _attempt(() async => _passkeyResultFor(await _bridge.createPasskey())),
    (failure) => switch (failure) {
      AuthPasskeyUnavailableFailure() ||
      AuthReverificationRequiredFailure() ||
      AuthSessionEndedFailure() ||
      AuthConnectivityFailure() => true,
      _ => false,
    },
  );

  @override
  Future<List<PasskeyInfo>> listPasskeys() => _narrowed(
    () => _attempt(() async {
      final passkeys = await _bridge.listPasskeys();
      return [
        for (final passkey in passkeys)
          PasskeyInfo(
            id: passkey.id,
            name: passkey.name,
            createdAt: passkey.createdAt,
            lastUsedAt: passkey.lastUsedAt,
          ),
      ];
    }),
    (failure) => switch (failure) {
      AuthSessionEndedFailure() || AuthConnectivityFailure() => true,
      _ => false,
    },
  );

  /// Reads the removal facts, applies [_removalAllowed], and only then asks
  /// native to delete. Both steps run inside one attempt.
  @override
  Future<void> removePasskey(String passkeyId) => _narrowed(
    () => _attempt(() async {
      final facts = await _bridge.passkeyRemovalFacts(passkeyId);
      if (!_removalAllowed(facts)) {
        throw const AuthLastMethodRequiredFailure();
      }
      await _bridge.removePasskey(passkeyId);
    }),
    (failure) => switch (failure) {
      AuthLastMethodRequiredFailure() ||
      AuthReverificationRequiredFailure() ||
      AuthSessionEndedFailure() ||
      AuthConnectivityFailure() => true,
      _ => false,
    },
  );

  /// The last-method rule of the #476 spec: a removal keeps another way to
  /// sign in. Clerk does not enforce it on the server.
  static bool _removalAllowed(ClerkRemovalFacts facts) =>
      facts.otherVerifiedPasskey ||
      (facts.verifiedEmail && facts.emailCodeEnabled) ||
      (facts.verifiedGoogle && facts.googleEnabled) ||
      (facts.verifiedApple && facts.appleEnabled);

  @override
  Future<SignInMethods> signInMethods() =>
      _narrowed(() => _attempt(_readMethods), _methodFailure);

  Future<SignInMethods> _readMethods() async {
    final raw = await _bridge.listSignInMethods();
    return SignInMethods(
      emails: [
        for (final email in raw.emails)
          EmailMethod(
            id: email.id,
            address: email.address,
            isPrimary: email.primary,
            isLinked: email.linked,
          ),
      ],
      accounts: [
        for (final account in raw.accounts)
          LinkedAccount(
            id: account.id,
            provider: account.isApple
                ? LinkedProvider.apple
                : LinkedProvider.google,
            address: account.address,
          ),
      ],
      emailCodeEnabled: raw.emailCodeEnabled,
      googleEnabled: raw.googleEnabled,
      appleEnabled: raw.appleEnabled,
    );
  }

  @override
  Future<void> startNewEmail(String emailAddress) => _narrowed(
    () => _attempt(() => _bridge.startNewEmail(emailAddress)),
    (failure) => failure is AuthAccountExistsFailure || _methodFailure(failure),
  );

  @override
  Future<void> resendNewEmailCode() =>
      _narrowed(() => _attempt(_bridge.resendNewEmailCode), _methodFailure);

  /// A failure after the code was accepted never hides the verified address:
  /// the result then says why the old address stays.
  @override
  Future<EmailAdditionResult> verifyNewEmail(
    String code, {
    String? replacing,
  }) => _narrowed(
    () => _attempt(() async {
      final emailId = await _bridge.verifyNewEmail(code);
      if (replacing == null) {
        return EmailAdditionResult(emailId: emailId);
      }
      try {
        await _replaceEmail(replacing, emailId);
      } on Object catch (error) {
        return EmailAdditionResult(
          emailId: emailId,
          oldAddressFailure: error is AuthFailure ? error : _failureFor(error),
        );
      }
      return EmailAdditionResult(emailId: emailId);
    }),
    (failure) => failure is AuthInvalidCodeFailure || _methodFailure(failure),
  );

  @override
  Future<void> finishEmailChange({
    required String oldEmailId,
    required String newEmailId,
  }) => _narrowed(
    () => _attempt(() => _replaceEmail(oldEmailId, newEmailId)),
    _removalFailure,
  );

  /// Removes the old address only while the new one is verified and the
  /// removal rule allows it.
  Future<void> _replaceEmail(String oldEmailId, String newEmailId) async {
    final methods = await _readMethods();
    if (!methods.emails.any((email) => email.id == newEmailId)) {
      throw const AuthUnexpectedFailure();
    }
    for (final old in methods.emails.where((email) => email.id == oldEmailId)) {
      if (!methods.canRemove(old.id)) {
        throw const AuthLastMethodRequiredFailure();
      }
      if (old.isPrimary) {
        await _bridge.makeEmailPrimary(newEmailId);
      }
      if (old.isLinked) {
        throw const AuthEmailLinkedFailure();
      }
      await _bridge.removeEmail(old.id);
    }
  }

  @override
  Future<AuthAttemptResult> linkGoogle() => _link(_bridge.linkGoogle);

  @override
  Future<AuthAttemptResult> linkApple() => _link(_bridge.linkApple);

  /// A link never needs an email code, so it shares the passkey results.
  Future<AuthAttemptResult> _link(Future<String?> Function() call) => _narrowed(
    () => _attempt(() async => _passkeyResultFor(await call())),
    (failure) => switch (failure) {
      AuthAccountExistsFailure() ||
      AuthProviderUnavailableFailure() ||
      AuthUnsupportedFailure() => true,
      _ => _methodFailure(failure),
    },
  );

  @override
  Future<void> removeSignInMethod(String id) => _narrowed(
    () => _attempt(() async {
      final methods = await _readMethods();
      final emails = methods.emails.where((email) => email.id == id);
      if (emails.isEmpty &&
          !methods.accounts.any((account) => account.id == id)) {
        throw const AuthUnexpectedFailure();
      }
      if (!methods.canRemove(id)) {
        throw const AuthLastMethodRequiredFailure();
      }
      if (emails.isEmpty) {
        await _bridge.removeLinkedAccount(id);
        return;
      }
      if (emails.first.isLinked) {
        throw const AuthEmailLinkedFailure();
      }
      // Clerk needs another primary address first, if one stays.
      final others = methods.emails.where((email) => email.id != id).toList()
        ..sort(
          (a, b) =>
              a.isAppleRelay == b.isAppleRelay ? 0 : (a.isAppleRelay ? 1 : -1),
        );
      if (emails.first.isPrimary && others.isNotEmpty) {
        await _bridge.makeEmailPrimary(others.first.id);
      }
      await _bridge.removeEmail(id);
    }),
    _removalFailure,
  );

  /// The failures that every sign-in method operation keeps.
  static bool _methodFailure(AuthFailure failure) => switch (failure) {
    AuthReverificationRequiredFailure() ||
    AuthRateLimitedFailure() ||
    AuthSessionEndedFailure() ||
    AuthConnectivityFailure() => true,
    _ => false,
  };

  static bool _removalFailure(AuthFailure failure) =>
      failure is AuthLastMethodRequiredFailure ||
      failure is AuthEmailLinkedFailure ||
      _methodFailure(failure);

  /// Runs [call] and keeps only the failures that [allowed] accepts. Every
  /// other failure becomes [AuthUnexpectedFailure].
  static Future<T> _narrowed<T>(
    Future<T> Function() call,
    bool Function(AuthFailure failure) allowed,
  ) async {
    try {
      return await call();
    } on AuthFailure catch (failure) {
      throw allowed(failure) ? failure : const AuthUnexpectedFailure();
    }
  }

  @override
  Future<void> signOut() async {
    await _guard(_bridge.signOut);
    _set(const AuthSignedOut());
  }

  @override
  Future<void> recheckSession() async {
    try {
      final token = await _bridge.getToken(skipCache: true);
      if (token == null) {
        _set(const AuthSignedOut());
      }
    } on ClerkBridgeException catch (error) {
      // #581: a failed recheck is a failed token fetch, like in token().
      _reportTokenFetchFailure(error.category.name);
      if (error.category == ClerkBridgeErrorCategory.sessionEnded) {
        _set(const AuthSignedOut());
      }
    } on Object {
      // Any other error leaves the state as it is.
      _reportTokenFetchFailure(ClerkBridgeErrorCategory.unexpected.name);
    }
  }

  @override
  Future<void> reloadSession() async {
    if (_disposed) {
      return;
    }
    if (_subscription == null) {
      // The SDK never started, so start it again.
      _set(const AuthRestoring());
      await start();
      return;
    }
    _set(const AuthRestoring());
    try {
      await _bridge.reload();
    } on Object catch (error) {
      _set(AuthFailed(_failureFor(error)));
    }
  }

  /// Runs one account-access [call] and turns a bridge error into an
  /// [AuthFailure]. A second call while one is pending throws
  /// [AuthUnexpectedFailure] and leaves the pending call alone.
  Future<T> _attempt<T>(Future<T> Function() call) async {
    if (_attemptPending) {
      throw const AuthUnexpectedFailure();
    }
    _attemptPending = true;
    try {
      return await call();
    } on AuthFailure {
      rethrow;
    } on Object catch (error) {
      throw _failureFor(error);
    } finally {
      _attemptPending = false;
    }
  }

  /// Runs [call] and turns a bridge error into an [AuthFailure].
  Future<void> _guard(Future<void> Function() call) async {
    try {
      await call();
    } on Object catch (error) {
      throw _failureFor(error);
    }
  }

  /// Moves to [next] and tells listeners. A repeat of the same state, such as
  /// the native echo of a sign-in that just finished, is dropped.
  void _set(AuthState next) {
    if (_disposed) {
      return;
    }
    if (next is! AuthFailed && next.runtimeType == _state.runtimeType) {
      return;
    }
    _state = next;
    _controller.add(next);
  }

  /// Turns a native result name into an [AuthAttemptResult]. An unknown name
  /// is a failure, never a success.
  static AuthAttemptResult _resultFor(String? result) => switch (result) {
    "completed" => const AuthAttemptCompleted(),
    "needsEmailCode" => const AuthAttemptNeedsEmailCode(),
    "cancelled" => const AuthAttemptCancelled(),
    _ => throw const AuthUnexpectedFailure(),
  };

  /// Like [_resultFor], for the passkey operations.
  static AuthAttemptResult _passkeyResultFor(String? result) =>
      switch (result) {
        "completed" => const AuthAttemptCompleted(),
        "cancelled" => const AuthAttemptCancelled(),
        _ => throw const AuthUnexpectedFailure(),
      };

  static AuthFailure _failureFor(Object error) {
    if (error is! ClerkBridgeException) {
      return const AuthUnexpectedFailure();
    }
    return switch (error.category) {
      ClerkBridgeErrorCategory.connectivity => const AuthConnectivityFailure(),
      ClerkBridgeErrorCategory.invalidCode => const AuthInvalidCodeFailure(),
      ClerkBridgeErrorCategory.sessionEnded => const AuthSessionEndedFailure(),
      ClerkBridgeErrorCategory.unsupported => const AuthUnsupportedFailure(),
      ClerkBridgeErrorCategory.rateLimited => const AuthRateLimitedFailure(),
      ClerkBridgeErrorCategory.accountExists =>
        const AuthAccountExistsFailure(),
      ClerkBridgeErrorCategory.accountNotFound =>
        const AuthAccountNotFoundFailure(),
      ClerkBridgeErrorCategory.providerUnavailable =>
        const AuthProviderUnavailableFailure(),
      ClerkBridgeErrorCategory.passkeyUnavailable =>
        const AuthPasskeyUnavailableFailure(),
      ClerkBridgeErrorCategory.reverificationRequired =>
        const AuthReverificationRequiredFailure(),
      ClerkBridgeErrorCategory.lastMethodRequired =>
        const AuthLastMethodRequiredFailure(),
      ClerkBridgeErrorCategory.emailLinked => const AuthEmailLinkedFailure(),
      ClerkBridgeErrorCategory.unexpected => const AuthUnexpectedFailure(),
    };
  }
}
