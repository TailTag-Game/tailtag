import "dart:async";

import "package:flutter_riverpod/flutter_riverpod.dart";
import "package:tailtag_mobile/app/entry/entry_stage.dart";
import "package:tailtag_mobile/core/api/api_failure.dart";
import "package:tailtag_mobile/core/auth/auth_providers.dart";
import "package:tailtag_mobile/core/auth/auth_session.dart";
import "package:tailtag_mobile/core/auth/auth_state.dart";
import "package:tailtag_mobile/core/conventions/convention.dart";
import "package:tailtag_mobile/core/conventions/convention_providers.dart";
import "package:tailtag_mobile/core/feature_flags/feature_flags_providers.dart";
import "package:tailtag_mobile/core/session/account_deletion_repository.dart";
import "package:tailtag_mobile/core/session/current_user_providers.dart";
import "package:tailtag_mobile/core/session/foreground_signal.dart";
import "package:tailtag_mobile/core/session/player_profile.dart";
import "package:tailtag_mobile/core/session/player_profile_providers.dart";
import "package:tailtag_mobile/core/session/player_scope.dart";
import "package:tailtag_mobile/core/ui/image_cache.dart";

/// The entry coordinator. It selects the [EntryStage] from the auth state,
/// the bootstrap reads, and sign-out.
///
/// It owns the session epoch: it advances [playerScopeProvider] when a
/// session starts, when a session ends, and when sign-out starts. Every read
/// it starts belongs to one scope. A result from a closed scope is dropped.
///
/// The coordinator never retries a read or an auth call on its own.
final class EntryController extends Notifier<EntryStage> {
  late AuthSession _session;

  /// Whether the last auth state was [AuthSignedIn].
  bool _signedIn = false;

  /// Whether sign-out started and the session has not ended yet.
  bool _signingOut = false;

  /// Whether the last session ended because a read said that its account was
  /// deleted. The account screen explains it until the next sign-in (#559).
  bool _accountDeleted = false;

  /// The ID of the running silent reload, or null. A reload whose ID is no
  /// longer here lost its right to change the stage.
  int? _reload;
  int _lastReload = 0;

  @override
  EntryStage build() {
    _session = ref.watch(authSessionProvider);
    final subscription = _session.states.listen(_onAuth);
    ref
      ..onDispose(subscription.cancel)
      ..listen(foregroundSignalProvider, (_, _) => _onForeground());
    final initial = _session.state;
    if (initial is AuthSignedIn) {
      // The restored session uses the first scope. A provider cannot change
      // another provider while it builds, so the read starts afterwards.
      _signedIn = true;
      scheduleMicrotask(() => unawaited(_bootstrap()));
      return const EntryIdentityLoading();
    }
    return _stageWithoutSession(initial);
  }

  /// Loads the native session again from the auth-recovery stage.
  void reloadSession() {
    final current = state;
    // The session state becomes restoring at once, so a second tap in the
    // same frame does not start a second reload.
    if (current is EntryAuthRecovery &&
        current.canRetry &&
        _session.state is AuthFailed) {
      unawaited(_session.reloadSession());
    }
  }

  /// Runs the bootstrap again from the failed stage.
  void retryIdentity() {
    if (state is EntryIdentityFailed) {
      unawaited(_bootstrap());
    }
  }

  /// Runs the bootstrap again from the account-unavailable stage.
  void refreshProfile() {
    if (state is EntryAccountUnavailable) {
      unawaited(_bootstrap());
    }
  }

  /// Selects the stage from a server [profile] that the onboarding form or
  /// the terms screen resolved. A result from a closed [scope] or another
  /// stage is dropped.
  void acceptProfile(PlayerScope scope, PlayerProfile profile) {
    final current = state;
    if (_isCurrent(scope) &&
        (current is EntryOnboarding || current is EntryTermsAcceptance)) {
      unawaited(_guardRead(scope, () => _routeFromProfile(scope, profile)));
    }
  }

  /// Shows the home of [enrollment], which the picker confirmed with the
  /// server. A result from a closed [scope] or another stage is dropped.
  void acceptSelection(PlayerScope scope, ConventionEnrollment enrollment) {
    final current = state;
    if (_isCurrent(scope) && current is EntryConventionPicker) {
      state = EntryConventionHome(enrollment, profile: current.profile);
    }
  }

  /// Shows the [profile] that an avatar change returned (#560) on the picker
  /// or the home. A result from a closed [scope] or another stage is
  /// dropped.
  ///
  /// A running silent reload read the profile before the change, so it
  /// loses its right to change the stage.
  void acceptProfileUpdate(PlayerScope scope, PlayerProfile profile) {
    if (!_isCurrent(scope)) {
      return;
    }
    final current = state;
    if (current is EntryConventionPicker) {
      state = EntryConventionPicker(current: current.current, profile: profile);
    } else if (current is EntryConventionHome) {
      _dropReload();
      state = EntryConventionHome(
        current.enrollment,
        profile: profile,
        refreshFailure: current.refreshFailure,
        apiAccess: current.apiAccess,
      );
    }
  }

  /// Leaves the picker when a fresh [profile] is no longer eligible. A
  /// result from a closed [scope] or another stage is dropped.
  void acceptIneligibleProfile(PlayerScope scope, PlayerProfile profile) {
    final stage = _stageForIneligible(profile);
    if (_isCurrent(scope) && state is EntryConventionPicker && stage != null) {
      state = stage;
    }
  }

  /// Opens the picker from the home. The selection stays until the server
  /// accepts another one.
  void openConventionPicker() {
    final current = state;
    if (current is EntryConventionHome && !_signingOut) {
      _dropReload();
      state = EntryConventionPicker(
        current: current.enrollment,
        profile: current.profile,
      );
    }
  }

  /// Returns from the picker to the home that opened it, also when the player
  /// has no selection (#653).
  ///
  /// With [writesLocked] true, the selection can differ from the one that
  /// the home showed, so a fresh bootstrap derives the stage.
  void closeConventionPicker({required bool writesLocked}) {
    final current = state;
    if (current is! EntryConventionPicker) {
      return;
    }
    if (writesLocked) {
      _advanceScope();
      unawaited(_bootstrap());
      return;
    }
    state = EntryConventionHome(current.current, profile: current.profile);
  }

  /// Reads the profile and the selection again from the home.
  Future<void> refreshHome() async {
    if (state is EntryConventionHome) {
      await _reloadSilently();
    }
  }

  /// Opens the sign-in methods screen from a settled signed-in stage (#571).
  ///
  /// Opening closes the current player scope, so a read that started
  /// earlier cannot move the stage while the screen is open.
  void openSignInMethods() {
    final current = state;
    if (!_signedIn ||
        _signingOut ||
        (current is! EntryConventionHome &&
            current is! EntryConventionPicker &&
            current is! EntryIdentityFailed &&
            current is! EntryOnboarding &&
            current is! EntryTermsAcceptance &&
            current is! EntryAccountUnavailable)) {
      return;
    }
    _advanceScope();
    state = const EntrySignInMethods();
  }

  /// Closes the sign-in methods screen with a fresh bootstrap of the
  /// session, so the coordinator derives the stage again.
  void closeSignInMethods() {
    if (state is! EntrySignInMethods) {
      return;
    }
    _advanceScope();
    unawaited(_bootstrap());
  }

  /// Opens the passkey screen from the sign-in methods screen, while the
  /// server passkey flag is on (#548).
  void openPasskeys() {
    if (state is EntrySignInMethods &&
        _signedIn &&
        !_signingOut &&
        ref.read(passkeysEnabledProvider)) {
      state = const EntryPasskeys();
    }
  }

  /// Closes the passkey screen and shows the sign-in methods again.
  void closePasskeys() {
    if (state is EntryPasskeys) {
      state = const EntrySignInMethods();
    }
  }

  /// Opens the account deletion screen from a settled signed-in stage
  /// (#555). A disabled profile and an incomplete one can open it too.
  void openAccountDeletion() {
    final current = state;
    if (!_signedIn ||
        _signingOut ||
        (current is! EntryConventionHome &&
            current is! EntryConventionPicker &&
            current is! EntryIdentityFailed &&
            current is! EntryOnboarding &&
            current is! EntryTermsAcceptance &&
            current is! EntryAccountUnavailable)) {
      return;
    }
    _advanceScope();
    state = const EntryAccountDeletion();
  }

  /// Closes the account deletion screen with a fresh bootstrap of the
  /// session, so the coordinator derives the stage again.
  void closeAccountDeletion() {
    if (state is! EntryAccountDeletion) {
      return;
    }
    _advanceScope();
    unawaited(_bootstrap());
  }

  /// Signs out after the server deleted the account, and always ends on the
  /// signed-out stage (#555).
  ///
  /// The Clerk user is usually gone, so the native sign-out can fail. The
  /// native SDK ends a deleted user's session on its own later: iOS within
  /// about two minutes, Android on the next return to the foreground. So a
  /// failure here still shows the account screen, with no error.
  Future<void> finishDeletedAccount() async {
    if (state is! EntryAccountDeletion || _signingOut || !_signedIn) {
      return;
    }
    _signingOut = true;
    _advanceScope();
    state = const EntrySigningOut();
    try {
      await _session.signOut();
      return;
    } on Object {
      // Fall through: ask Clerk once more, then leave regardless.
    }
    try {
      await _session.recheckSession();
    } on Object {
      // The next native refresh ends the session.
    }
    if (!ref.mounted || !_signingOut) {
      // A session-end event already moved the stage.
      return;
    }
    _signedIn = false;
    _signingOut = false;
    _advanceScope();
    unawaited(TailTagImageCache.empty());
    state = _stageWithoutSession(const AuthSignedOut());
  }

  /// Signs out a session whose account the server already deleted (#559).
  ///
  /// Clerk can keep the player's sign-in account for about a day after the
  /// deletion, so a player can sign in again too early. No retry can work,
  /// so the account screen explains the wait. The native session can still be
  /// active, so a failed sign-out offers a retry like any other.
  Future<void> _endDeletedSession() async {
    _accountDeleted = true;
    await signOut();
  }

  /// Starts sign-out. Protected content hides at once.
  Future<void> signOut() async {
    if (_signingOut || !_signedIn) {
      return;
    }
    _signingOut = true;
    _advanceScope();
    state = const EntrySigningOut();
    try {
      await _session.signOut();
    } on Object {
      if (!ref.mounted || !_signingOut) {
        return;
      }
      // The native state decides. If the session ended anyway, the state
      // events move the stage to signed out.
      if (_session.state is AuthSignedIn) {
        state = const EntrySignOutFailed();
      }
    }
  }

  /// Tries sign-out again from the sign-out-failed stage.
  Future<void> retrySignOut() async {
    if (state is! EntrySignOutFailed) {
      return;
    }
    _signingOut = false;
    await signOut();
  }

  /// Leaves the sign-out-failed stage with a fresh bootstrap of the session
  /// that is still active.
  void returnAfterFailedSignOut() {
    if (state is! EntrySignOutFailed) {
      return;
    }
    _signingOut = false;
    _advanceScope();
    unawaited(_bootstrap());
  }

  void _onAuth(AuthState next) {
    if (!ref.mounted) {
      return;
    }
    if (next is AuthSignedIn) {
      if (_signedIn) {
        return;
      }
      _signedIn = true;
      _signingOut = false;
      _accountDeleted = false;
      _advanceScope();
      unawaited(_bootstrap());
      return;
    }
    if (_signedIn) {
      _signedIn = false;
      _advanceScope();
    }
    if (next is AuthSignedOut) {
      // A sign-out, after account deletion too, leaves no player images on
      // disk for the next player (#554). The native session can pass
      // through other states first, so every signed-out state empties it.
      unawaited(TailTagImageCache.empty());
    }
    _signingOut = false;
    state = _stageWithoutSession(next);
  }

  /// The coordinator reloads only the stages with no feature controller.
  /// The picker and the onboarding form reload themselves, because they
  /// know when a write runs.
  void _onForeground() {
    if (!ref.mounted) {
      return;
    }
    final current = state;
    if (current is EntryConventionHome || current is EntryAccountUnavailable) {
      unawaited(_reloadSilently());
    }
  }

  Future<void> _bootstrap() async {
    // A bootstrap scheduled earlier must not replace a later stage, such as
    // signing out.
    if (!ref.mounted || !_signedIn || _signingOut) {
      return;
    }
    _dropReload();
    final scope = ref.read(playerScopeProvider);
    state = const EntryIdentityLoading();
    await _guardRead(scope, () async {
      await ref
          .read(currentUserRepositoryProvider)
          .fetch(cancellation: scope.cancellation);
      if (!_isCurrent(scope)) {
        return;
      }
      final profile = await ref
          .read(playerProfileRepositoryProvider)
          .fetch(cancellation: scope.cancellation);
      if (_isCurrent(scope)) {
        await _routeFromProfile(scope, profile);
      }
    });
  }

  /// Selects the stage from [profile]. An eligible profile needs the
  /// selection first, so the loading stage shows during that read. With no
  /// selection, the home says so. The app never selects a convention for the
  /// player.
  Future<void> _routeFromProfile(
    PlayerScope scope,
    PlayerProfile profile,
  ) async {
    final ineligible = _stageForIneligible(profile);
    if (ineligible != null) {
      state = ineligible;
      return;
    }
    state = const EntryIdentityLoading();
    final selection = await ref
        .read(conventionRepositoryProvider)
        .readSelection(cancellation: scope.cancellation);
    if (_isCurrent(scope)) {
      state = EntryConventionHome(selection, profile: profile);
    }
  }

  /// Runs a bootstrap read and maps its failure to a stage.
  Future<void> _guardRead(
    PlayerScope scope,
    Future<void> Function() read,
  ) async {
    try {
      await read();
    } on ApiCancelledFailure {
      return;
    } on ApiUnauthenticatedFailure catch (failure) {
      if (!_isCurrent(scope)) {
        return;
      }
      if (failure.code == accountDeletedCode) {
        await _endDeletedSession();
        return;
      }
      await _session.recheckSession();
      // If the session ended, the state events move the stage.
      if (_isCurrent(scope) && _session.state is AuthSignedIn) {
        state = const EntryIdentityFailed();
      }
    } on ApiFailure catch (failure) {
      if (_isCurrent(scope)) {
        state = EntryIdentityFailed(failure: failure);
      }
    }
  }

  /// Reads the current stage's server state with no loading stage. It sends
  /// no write. One reload runs at a time.
  Future<void> _reloadSilently() async {
    if (_reload != null || !_signedIn || _signingOut) {
      return;
    }
    final id = ++_lastReload;
    _reload = id;
    final scope = ref.read(playerScopeProvider);
    bool live() => _isCurrent(scope) && _reload == id;

    final shown = state;
    if (shown is EntryConventionHome) {
      state = EntryConventionHome(
        shown.enrollment,
        profile: shown.profile,
        refreshing: true,
      );
    }
    try {
      final profile = await ref
          .read(playerProfileRepositoryProvider)
          .fetch(cancellation: scope.cancellation);
      if (!live()) {
        return;
      }
      final ineligible = _stageForIneligible(profile);
      if (ineligible != null) {
        state = ineligible;
        return;
      }
      final selection = await ref
          .read(conventionRepositoryProvider)
          .readSelection(cancellation: scope.cancellation);
      if (live()) {
        state = EntryConventionHome(selection, profile: profile);
      }
    } on ApiCancelledFailure {
      return;
    } on ApiUnauthenticatedFailure catch (failure) {
      if (!live()) {
        return;
      }
      if (failure.code == accountDeletedCode) {
        await _endDeletedSession();
        return;
      }
      await _session.recheckSession();
      // If the session ended, the state events move the stage.
      if (live() && _session.state is AuthSignedIn) {
        _showReloadFailure(null);
      }
    } on ApiFailure catch (failure) {
      if (live()) {
        _showReloadFailure(failure);
      }
    } finally {
      if (_reload == id) {
        _reload = null;
      }
    }
  }

  /// The content stays. A null [failure] means that the API refused the
  /// token of an active session.
  void _showReloadFailure(ApiFailure? failure) {
    final current = state;
    if (current is EntryConventionHome) {
      state = EntryConventionHome(
        current.enrollment,
        profile: current.profile,
        refreshFailure: failure,
        apiAccess: failure == null,
      );
    } else if (current is EntryAccountUnavailable && failure == null) {
      state = const EntryAccountUnavailable(apiAccess: true);
    }
  }

  void _dropReload() => _reload = null;

  bool _isCurrent(PlayerScope scope) =>
      ref.mounted && scope.isActive && _signedIn && !_signingOut;

  void _advanceScope() => ref.read(playerScopeProvider.notifier).advance();

  /// The stage of a profile that cannot participate, or null for an
  /// eligible one. A disabled profile comes first, even when it is
  /// incomplete. Onboarding accepts the terms, so the terms screen is only
  /// for an onboarded profile (#567).
  static EntryStage? _stageForIneligible(PlayerProfile profile) {
    if (!profile.isEnabled) {
      return const EntryAccountUnavailable();
    }
    if (!profile.onboardingComplete) {
      return const EntryOnboarding();
    }
    return profile.termsAcceptanceRequired
        ? const EntryTermsAcceptance()
        : null;
  }

  EntryStage _stageWithoutSession(AuthState state) => switch (state) {
    AuthRestoring() => const EntryRestoring(),
    AuthSignedOut() => EntrySignedOut(accountDeleted: _accountDeleted),
    AuthFailed(:final failure) => EntryAuthRecovery(failure),
    // Handled by the callers before they get here.
    AuthSignedIn() => const EntryIdentityLoading(),
  };
}

/// The current entry stage.
final entryControllerProvider = NotifierProvider<EntryController, EntryStage>(
  EntryController.new,
);

/// The active convention ID of the signed-in session, or null when no
/// convention is selected.
///
/// It stays unchanged while the convention picker is open so cancelling the
/// picker keeps in-memory lists (#572).
final selectedConventionIdProvider = Provider<int?>((ref) {
  return ref.watch(
    entryControllerProvider.select(
      (stage) => switch (stage) {
        EntryConventionHome(:final enrollment) => enrollment?.convention.id,
        EntryConventionPicker(:final current) => current?.convention.id,
        _ => null,
      },
    ),
  );
});

/// Whether the signed-in session shows the home or the picker above it.
///
/// In-memory lists stay only while it is true. [selectedConventionIdProvider]
/// alone cannot say so, because it is also null on the home of a player with
/// no selection (#653).
final homeOpenProvider = Provider<bool>((ref) {
  return ref.watch(
    entryControllerProvider.select(
      (stage) => stage is EntryConventionHome || stage is EntryConventionPicker,
    ),
  );
});
