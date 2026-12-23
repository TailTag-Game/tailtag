import "dart:async";

import "package:flutter/foundation.dart";
import "package:flutter_riverpod/flutter_riverpod.dart";
import "package:tailtag_mobile/core/auth/auth_attempt_result.dart";
import "package:tailtag_mobile/core/auth/auth_failure.dart";
import "package:tailtag_mobile/core/auth/auth_providers.dart";
import "package:tailtag_mobile/core/auth/sign_in_methods.dart";
import "package:tailtag_mobile/core/session/foreground_signal.dart";

/// The change that is running, or the one that failed.
enum SignInMethodsChange {
  /// Sending the first code to a new address.
  sendCode,

  /// Sending another code.
  resendCode,

  /// Verifying the code of a new address.
  verifyCode,

  /// Removing the old address after a change.
  finishChange,

  /// Linking Google.
  google,

  /// Linking Apple.
  apple,

  /// Removing an email address or a linked account.
  remove,
}

/// An outcome that a fresh read confirmed, or that stays unknown.
enum SignInMethodsNotice {
  /// The list shows the new address.
  emailAdded,

  /// The list shows the new address and no longer the old one.
  emailChanged,

  /// The list shows the Google account.
  googleAdded,

  /// The list shows the Apple account.
  appleAdded,

  /// The list no longer shows the removed method.
  removed,

  /// The list no longer shows the removed Apple account.
  appleRemoved,

  /// The outcome is not known. The fresh list is the truth.
  unconfirmed,
}

/// The new address that the player is entering.
@immutable
final class EmailDraft {
  /// Creates the draft. [replacing] is the old address of a change.
  const new({this.replacing, this.address = "", this.codeSent = false});

  /// The address that the new one replaces, or null for an addition.
  final EmailMethod? replacing;

  /// The new address.
  final String address;

  /// Whether Clerk sent a code to [address].
  final bool codeSent;
}

/// An email change whose old address is still on the account.
@immutable
final class UnfinishedEmailChange {
  /// Creates the value.
  const new({
    required this.old,
    required this.newEmailId,
    required this.failure,
  });

  /// The old address.
  final EmailMethod old;

  /// The identifier of the new address.
  final String newEmailId;

  /// Why the old address stays.
  final AuthFailure failure;
}

/// What the sign-in methods screens show. It lives in memory only.
@immutable
final class SignInMethodsState {
  /// Creates a state.
  const new({
    this.methods,
    this.reading = false,
    this.readFailure,
    this.change,
    this.failedChange,
    this.failure,
    this.notice,
    this.draft,
    this.codeResent = false,
    this.unfinished,
  });

  /// The last list that Clerk confirmed, or null before the first read.
  final SignInMethods? methods;

  /// Whether a list read is running.
  final bool reading;

  /// The failure of the last list read, or null.
  final AuthFailure? readFailure;

  /// The running change, or null.
  final SignInMethodsChange? change;

  /// The change that failed with [failure], or null.
  final SignInMethodsChange? failedChange;

  /// The clear refusal of the last change, or null. An unknown outcome shows
  /// as [SignInMethodsNotice.unconfirmed] instead.
  final AuthFailure? failure;

  /// The outcome of the last change, or null.
  final SignInMethodsNotice? notice;

  /// The new address in progress, or null while the list shows.
  final EmailDraft? draft;

  /// Whether the last action sent another code.
  final bool codeResent;

  /// The change that left its old address behind, or null.
  final UnfinishedEmailChange? unfinished;

  /// Whether a change can start now. After a failed read the list can be
  /// stale, so changes wait for a successful read.
  bool get canChange =>
      change == null && !reading && readFailure == null && methods != null;

  /// Whether the screen can close now.
  bool get canClose => change == null;
}

/// Runs the sign-in methods screens over the auth session.
///
/// It starts one call at a time and never repeats a change on its own. After
/// each change it reads the list again, and it reports only what that read
/// shows.
final class SignInMethodsController extends Notifier<SignInMethodsState> {
  @override
  SignInMethodsState build() {
    scheduleMicrotask(() => unawaited(_read()));
    // Clerk finishes a link before the browser returns. So a player who left
    // the browser and finished there later has a new method (#571).
    // The read after that cancel can also have failed.
    ref.listen(foregroundSignalProvider, (_, _) {
      if (state.draft != null) {
        return;
      }
      if (state.canChange) {
        unawaited(_read(unfinished: state.unfinished));
      } else {
        unawaited(retryRead());
      }
    });
    return const SignInMethodsState(reading: true);
  }

  /// Reads the list again after a failed read.
  Future<void> retryRead() async {
    if (state.reading || state.change != null || state.readFailure == null) {
      return;
    }
    // A failed read after an unknown outcome still has to report it.
    final unconfirmed = state.notice == SignInMethodsNotice.unconfirmed;
    await _read(
      notice: unconfirmed ? (_) => SignInMethodsNotice.unconfirmed : null,
      unfinished: state.unfinished,
    );
  }

  /// Opens email entry, to add an address or to replace [replacing].
  void startEmail({EmailMethod? replacing}) {
    if (state.canChange) {
      state = SignInMethodsState(
        methods: state.methods,
        draft: EmailDraft(replacing: replacing),
        unfinished: state.unfinished,
      );
    }
  }

  /// Goes back one step: from code entry to email entry, or to the list.
  void backFromEmail() {
    final draft = state.draft;
    if (draft == null || state.change != null) {
      return;
    }
    state = SignInMethodsState(
      methods: state.methods,
      draft: draft.codeSent
          ? EmailDraft(replacing: draft.replacing, address: draft.address)
          : null,
      unfinished: state.unfinished,
    );
  }

  /// Sends a code to [address]. No sign-in method changes.
  Future<void> sendCode(String address) async {
    final draft = state.draft;
    if (draft == null || draft.codeSent || state.change != null) {
      return;
    }
    final entered = EmailDraft(
      replacing: draft.replacing,
      address: address.trim(),
    );
    await _emailStep(
      SignInMethodsChange.sendCode,
      entered,
      () => ref.read(authSessionProvider).startNewEmail(entered.address),
      EmailDraft(
        replacing: entered.replacing,
        address: entered.address,
        codeSent: true,
      ),
    );
  }

  /// Sends another code to the same address.
  Future<void> resendCode() async {
    final draft = state.draft;
    if (draft == null || !draft.codeSent || state.change != null) {
      return;
    }
    await _emailStep(
      SignInMethodsChange.resendCode,
      draft,
      ref.read(authSessionProvider).resendNewEmailCode,
      draft,
    );
  }

  Future<void> _emailStep(
    SignInMethodsChange change,
    EmailDraft draft,
    Future<void> Function() call,
    EmailDraft next,
  ) async {
    _start(change, draft: draft);
    try {
      await call();
    } on AuthFailure catch (failure) {
      _refuse(change, failure, draft: draft);
      return;
    }
    if (ref.mounted) {
      state = SignInMethodsState(
        methods: state.methods,
        draft: next,
        codeResent: change == SignInMethodsChange.resendCode,
        unfinished: state.unfinished,
      );
    }
  }

  /// Verifies [code], and for a change also removes the old address.
  Future<void> verifyCode(String code) async {
    const change = SignInMethodsChange.verifyCode;
    final draft = state.draft;
    if (draft == null || !draft.codeSent || state.change != null) {
      return;
    }
    final old = draft.replacing;
    _start(change, draft: draft);
    final EmailAdditionResult result;
    try {
      result = await ref
          .read(authSessionProvider)
          .verifyNewEmail(code, replacing: old?.id);
    } on AuthFailure catch (failure) {
      if (_isUnknownOutcome(failure)) {
        // The code can be used up, so the list decides what happened.
        await _readUnconfirmed(change);
      } else {
        _refuse(change, failure, draft: draft);
      }
      return;
    }
    final failure = result.oldAddressFailure;
    await _readAfterEmail(
      change,
      old: old,
      newEmailId: result.emailId,
      failure: failure,
    );
  }

  /// Tries again to remove the old address of an unfinished change.
  Future<void> finishEmailChange() async {
    const change = SignInMethodsChange.finishChange;
    final unfinished = state.unfinished;
    if (unfinished == null || !state.canChange) {
      return;
    }
    _start(change, unfinished: unfinished);
    AuthFailure? failure;
    try {
      await ref
          .read(authSessionProvider)
          .finishEmailChange(
            oldEmailId: unfinished.old.id,
            newEmailId: unfinished.newEmailId,
          );
    } on AuthFailure catch (error) {
      failure = error;
    }
    await _readAfterEmail(
      change,
      old: unfinished.old,
      newEmailId: unfinished.newEmailId,
      failure: failure,
    );
  }

  /// Links Google in the browser.
  Future<void> linkGoogle() => _link(
    SignInMethodsChange.google,
    LinkedProvider.google,
    SignInMethodsNotice.googleAdded,
    ref.read(authSessionProvider).linkGoogle,
  );

  /// Links Apple through the Apple sheet.
  Future<void> linkApple() => _link(
    SignInMethodsChange.apple,
    LinkedProvider.apple,
    SignInMethodsNotice.appleAdded,
    ref.read(authSessionProvider).linkApple,
  );

  Future<void> _link(
    SignInMethodsChange change,
    LinkedProvider provider,
    SignInMethodsNotice added,
    Future<AuthAttemptResult> Function() call,
  ) async {
    if (!state.canChange) {
      return;
    }
    _start(change, unfinished: state.unfinished);
    final AuthAttemptResult result;
    try {
      result = await call();
    } on AuthFailure catch (failure) {
      if (_isUnknownOutcome(failure)) {
        await _readUnconfirmed(change);
      } else {
        _refuse(change, failure);
      }
      return;
    }
    if (!ref.mounted) {
      return;
    }
    // The app can miss a link that Clerk finished, for example when the
    // player left the browser early. So a cancel also needs a fresh read.
    final cancelled = result is AuthAttemptCancelled;
    await _read(
      change: change,
      unfinished: state.unfinished,
      notice: (methods) =>
          methods.accounts.any((account) => account.provider == provider)
          ? added
          : cancelled
          ? null
          : SignInMethodsNotice.unconfirmed,
    );
  }

  /// Removes the method [id] after the player confirmed it.
  Future<void> remove(String id) async {
    const change = SignInMethodsChange.remove;
    if (!state.canChange) {
      return;
    }
    final isApple = state.methods!.accounts.any(
      (account) => account.id == id && account.provider == LinkedProvider.apple,
    );
    _start(change, unfinished: state.unfinished);
    try {
      await ref.read(authSessionProvider).removeSignInMethod(id);
    } on AuthFailure catch (failure) {
      // A method that another device removed also reports an ended session.
      // The fresh read shows which one it is.
      if (_isUnknownOutcome(failure) || failure is AuthSessionEndedFailure) {
        await _readUnconfirmed(change);
      } else if (ref.mounted) {
        // The main address can have changed before the refusal.
        await _read(
          change: change,
          unfinished: state.unfinished,
          failure: failure,
        );
      }
      return;
    }
    if (!ref.mounted) {
      return;
    }
    await _read(
      change: change,
      unfinished: state.unfinished,
      notice: (methods) =>
          methods.emails.any((email) => email.id == id) ||
              methods.accounts.any((account) => account.id == id)
          ? SignInMethodsNotice.unconfirmed
          : isApple
          ? SignInMethodsNotice.appleRemoved
          : SignInMethodsNotice.removed,
    );
  }

  /// A connectivity or unexpected failure leaves the outcome unknown. Every
  /// other failure is a clear refusal.
  static bool _isUnknownOutcome(AuthFailure failure) =>
      failure is AuthConnectivityFailure || failure is AuthUnexpectedFailure;

  void _start(
    SignInMethodsChange change, {
    EmailDraft? draft,
    UnfinishedEmailChange? unfinished,
  }) {
    state = SignInMethodsState(
      methods: state.methods,
      change: change,
      draft: draft,
      unfinished: unfinished ?? state.unfinished,
    );
  }

  void _refuse(
    SignInMethodsChange change,
    AuthFailure failure, {
    EmailDraft? draft,
  }) {
    if (ref.mounted) {
      state = SignInMethodsState(
        methods: state.methods,
        failedChange: change,
        failure: failure,
        draft: draft,
        unfinished: state.unfinished,
      );
    }
  }

  Future<void> _readUnconfirmed(SignInMethodsChange change) => _read(
    change: change,
    unfinished: ref.mounted ? state.unfinished : null,
    notice: (_) => SignInMethodsNotice.unconfirmed,
  );

  /// Reads the list after an email addition or change. The old address
  /// decides whether a change finished, also after a lost response. An
  /// addition keeps an earlier unfinished change.
  Future<void> _readAfterEmail(
    SignInMethodsChange change, {
    required EmailMethod? old,
    required String newEmailId,
    required AuthFailure? failure,
  }) => _read(
    change: change,
    unfinished: old == null
        ? (ref.mounted ? state.unfinished : null)
        : UnfinishedEmailChange(
            old: old,
            newEmailId: newEmailId,
            failure: failure ?? const AuthUnexpectedFailure(),
          ),
    notice: (methods) {
      if (!methods.emails.any((email) => email.id == newEmailId)) {
        return SignInMethodsNotice.unconfirmed;
      }
      if (old == null) {
        return SignInMethodsNotice.emailAdded;
      }
      return methods.emails.any((email) => email.id == old.id)
          ? null
          : SignInMethodsNotice.emailChanged;
    },
  );

  /// Reads the list and shows [notice] for it. On failure it keeps the last
  /// list and allows no change. [unfinished] stays only while the fresh list
  /// still shows its old address. [failure] is a refusal of [change] to show
  /// with the fresh list.
  Future<void> _read({
    SignInMethodsChange? change,
    SignInMethodsNotice? Function(SignInMethods methods)? notice,
    UnfinishedEmailChange? unfinished,
    AuthFailure? failure,
  }) async {
    if (!ref.mounted) {
      return;
    }
    state = SignInMethodsState(
      methods: state.methods,
      reading: true,
      change: change,
      unfinished: unfinished,
    );
    final SignInMethods methods;
    try {
      methods = await ref.read(authSessionProvider).signInMethods();
    } on AuthFailure catch (readFailure) {
      if (ref.mounted) {
        state = SignInMethodsState(
          methods: state.methods,
          readFailure: readFailure,
          notice: notice == null ? null : SignInMethodsNotice.unconfirmed,
          unfinished: unfinished,
        );
      }
      return;
    }
    if (ref.mounted) {
      final stays =
          unfinished != null &&
          methods.emails.any((email) => email.id == unfinished.old.id) &&
          methods.emails.any((email) => email.id == unfinished.newEmailId);
      state = SignInMethodsState(
        methods: methods,
        failedChange: failure == null ? null : change,
        failure: failure,
        notice: notice?.call(methods),
        unfinished: stays ? unfinished : null,
      );
    }
  }
}

/// The sign-in methods state. It ends when the screen leaves.
final NotifierProvider<SignInMethodsController, SignInMethodsState>
signInMethodsControllerProvider =
    NotifierProvider.autoDispose<SignInMethodsController, SignInMethodsState>(
      SignInMethodsController.new,
    );
