import "dart:async";

import "package:flutter_test/flutter_test.dart";
import "package:material_ui/material_ui.dart";
import "package:tailtag_mobile/app/router.dart";
import "package:tailtag_mobile/core/auth/apple_authorization.dart";
import "package:tailtag_mobile/core/auth/auth_failure.dart";
import "package:tailtag_mobile/core/auth/auth_state.dart";
import "package:tailtag_mobile/features/account_deletion/account_deletion_strings.dart";

import "../../support/app_test_support.dart";
import "../../support/auth_test_support.dart";
import "../../support/image_cache_test_support.dart";

const _deleteRequest = "DELETE /api/account/";
const _revokeRequest = "POST /api/account/apple-revocation/";
const _noContent = ConventionReply(status: 204, body: "");
const _unavailable = ConventionReply(status: 503, body: '{"code": "x"}');
final _ios = TargetPlatformVariant.only(TargetPlatform.iOS);
const _bothPlatforms = TargetPlatformVariant({
  TargetPlatform.android,
  TargetPlatform.iOS,
});

Finder _key(String key) => find.byKey(Key(key));

bool _enabled(WidgetTester tester, String key) {
  final button = find.descendant(
    of: _key(key),
    matching: find.byWidgetPredicate((widget) => widget is ButtonStyleButton),
  );
  return tester.widget<ButtonStyleButton>(button).onPressed != null;
}

/// The signed-in app on the account deletion screen, opened from the home.
Future<AppHarness> _onDeletion(
  WidgetTester tester, {
  void Function(FakeAuthSession session)? setUp,
}) async {
  final session = FakeAuthSession(initial: const AuthSignedIn());
  setUp?.call(session);
  final app = await pumpApp(
    tester,
    session: session,
    network: ScriptedNetwork(const [200]),
  );
  expect(app.path, AppPaths.home);
  await app.tap("account-menu");
  await app.tap("entry-delete-account");
  expect(app.path, AppPaths.accountDeletion);
  return app;
}

/// Taps delete, then [confirm] or cancel in the dialog.
Future<void> _delete(AppHarness app, {bool confirm = true}) async {
  await app.tap("account-deletion-delete");
  await app.tap(
    confirm ? "account-deletion-confirm" : "account-deletion-cancel",
  );
}

void main() {
  group("account deletion", () {
    testWidgets("opens from the home and Close returns to it", (tester) async {
      final app = await _onDeletion(tester);

      app.network.enqueue(200);
      await app.tap("account-deletion-close");

      expect(app.path, AppPaths.home);
      expect(app.network.count(_deleteRequest), 0);
    });

    testWidgets("opens before onboarding too", (tester) async {
      final app = await pumpApp(
        tester,
        session: FakeAuthSession(initial: const AuthSignedIn()),
        network: ScriptedNetwork(const [200], const [ProfileReply.incomplete]),
      );
      expect(app.path, AppPaths.onboarding);

      await app.tap("account-menu");
      await app.tap("entry-delete-account");

      expect(app.path, AppPaths.accountDeletion);
    });

    testWidgets("cancel in the dialog sends nothing", (tester) async {
      final app = await _onDeletion(tester);

      await _delete(app, confirm: false);

      expect(app.network.count(_deleteRequest), 0);
      expect(app.path, AppPaths.accountDeletion);
    });

    for (final (name, reply) in [
      ("a 204", const ConventionReply(status: 204, body: "")),
      (
        "a deleted-account 401",
        const ConventionReply(
          status: 401,
          body: '{"detail": "x", "code": "account_deleted"}',
        ),
      ),
    ]) {
      testWidgets("$name signs out and shows the account screen", (
        tester,
      ) async {
        final app = await _onDeletion(tester);
        await seedTestImage();
        app.network.enqueueAccount(reply);

        await _delete(app);

        expect(app.network.count(_deleteRequest), 1);
        expect(app.session.signOutCalls, 1);
        expect(app.path, AppPaths.access);
        expect(testImageCache.keys, isEmpty);
        expect(find.text(AccountDeletionStrings.retry), findsNothing);
      });
    }

    testWidgets("a failed native sign-out after deletion still shows the "
        "account screen", (tester) async {
      final app = await _onDeletion(
        tester,
        setUp: (session) => session
          ..signOutFailure = const AuthUnexpectedFailure()
          ..sessionEndsOnRecheck = false,
      );
      await seedTestImage();
      app.network.enqueueAccount(const ConventionReply(status: 204, body: ""));

      await _delete(app);

      expect(app.session.recheckCalls, 1);
      expect(app.path, AppPaths.access);
      expect(testImageCache.keys, isEmpty);
    });

    testWidgets("a blocked account explains it and cannot retry", (
      tester,
    ) async {
      final app = await _onDeletion(tester);
      app.network.enqueueAccount(
        const ConventionReply(
          status: 409,
          body: '{"code": "account_deletion_blocked", "detail": "x"}',
        ),
      );

      await _delete(app);

      expect(find.text(AccountDeletionStrings.blocked), findsOneWidget);
      expect(_enabled(tester, "account-deletion-delete"), isFalse);
      expect(app.session.signOutCalls, 0);
      expect(app.path, AppPaths.accountDeletion);
    });

    for (final (name, reply) in [
      (
        "503",
        const ConventionReply(
          status: 503,
          body: '{"code": "account_deletion_unavailable", "detail": "x"}',
        ),
      ),
      ("a broken connection", ConventionReply.brokenConnection),
      // #555 F1: an expired or missing token deleted nothing.
      (
        "a 401 without the deleted-account code",
        const ConventionReply(status: 401, body: '{"detail": "x"}'),
      ),
    ]) {
      testWidgets("$name shows a retry message and keeps the session", (
        tester,
      ) async {
        final app = await _onDeletion(tester);
        app.network.enqueueAccount(reply);

        await _delete(app);

        expect(find.text(AccountDeletionStrings.retry), findsOneWidget);
        expect(_enabled(tester, "account-deletion-delete"), isTrue);
        expect(app.session.signOutCalls, 0);
        expect(app.path, AppPaths.accountDeletion);
      });
    }
  });

  group("a linked Apple account", () {
    void linked(FakeAuthSession session) => session.appleLinked = true;

    testWidgets("on iOS is revoked before the deletion", (tester) async {
      final app = await _onDeletion(tester, setUp: linked);
      expect(find.text(AccountDeletionStrings.appleConfirm), findsOneWidget);
      expect(find.text(AccountDeletionStrings.appleUrl), findsNothing);
      app.network
        ..enqueueAppleRevocation(_noContent)
        ..enqueueAccount(_noContent);

      await _delete(app);

      expect(app.network.appleRevocations, [
        {"authorization_code": "code-1"},
      ]);
      expect(app.network.log.where((item) => item.contains("/api/account/")), [
        _revokeRequest,
        _deleteRequest,
      ]);
      expect(app.path, AppPaths.access);
    }, variant: _ios);

    // AC22, AC23: whatever stops the revocation, the player decides.
    for (final (name, authorization, reply) in <(String, Object?, Object?)>[
      ("a cancelled sheet", const AppleAuthorizationCancelled(), null),
      // The session maps an account mismatch to this failure too.
      ("a failed sheet", const AuthUnexpectedFailure(), null),
      ("a failed revocation", null, _unavailable),
      ("a broken connection", null, ConventionReply.brokenConnection),
    ]) {
      testWidgets("$name deletes nothing until Delete anyway", (tester) async {
        final app = await _onDeletion(tester, setUp: linked);
        if (authorization != null) {
          app.session.appleAuthorizations.add(authorization);
        }
        if (reply is ConventionReply) {
          app.network.enqueueAppleRevocation(reply);
        }

        await _delete(app);

        expect(find.text(AccountDeletionStrings.appleFailedBody), findsOne);
        expect(find.text(AccountDeletionStrings.appleUrl), findsOne);
        expect(app.network.count(_deleteRequest), 0);

        app.network.enqueueAccount(_noContent);
        await app.tap("account-deletion-apple-anyway");

        expect(app.session.appleAuthorizationCalls, 1);
        expect(app.network.count(_deleteRequest), 1);
        expect(app.path, AppPaths.access);
      }, variant: _ios);
    }

    testWidgets("Try again asks Apple for a new code", (tester) async {
      final app = await _onDeletion(tester, setUp: linked);
      app.network
        ..enqueueAppleRevocation(_unavailable)
        ..enqueueAppleRevocation(_noContent)
        ..enqueueAccount(_noContent);

      await _delete(app);
      await app.tap("account-deletion-apple-retry");

      expect(app.network.appleRevocations, [
        {"authorization_code": "code-1"},
        {"authorization_code": "code-2"},
      ]);
      expect(app.path, AppPaths.access);
    }, variant: _ios);

    testWidgets("closing the choice keeps the account", (tester) async {
      final app = await _onDeletion(tester, setUp: linked);
      app.session.appleAuthorizations.add(const AppleAuthorizationCancelled());

      await _delete(app);
      await app.tap("account-deletion-apple-cancel");

      expect(app.network.count(_deleteRequest), 0);
      expect(app.session.signOutCalls, 0);
      expect(app.path, AppPaths.accountDeletion);
      expect(_enabled(tester, "account-deletion-delete"), isTrue);
    }, variant: _ios);

    testWidgets("a retry after a failed deletion skips Apple", (tester) async {
      final app = await _onDeletion(tester, setUp: linked);
      app.network
        ..enqueueAppleRevocation(_noContent)
        ..enqueueAccount(_unavailable)
        ..enqueueAccount(_noContent);

      await _delete(app);
      expect(find.text(AccountDeletionStrings.retry), findsOneWidget);
      await _delete(app);

      expect(app.session.appleAuthorizationCalls, 1);
      expect(app.network.count(_deleteRequest), 2);
      expect(app.path, AppPaths.access);
    }, variant: _ios);

    testWidgets("a retry after Delete anyway never asks Apple again", (
      tester,
    ) async {
      final app = await _onDeletion(tester, setUp: linked);
      app.session.appleAuthorizations.add(const AppleAuthorizationCancelled());
      app.network
        ..enqueueAccount(ConventionReply.brokenConnection)
        ..enqueueAccount(_noContent);

      await _delete(app);
      await app.tap("account-deletion-apple-anyway");
      expect(find.text(AccountDeletionStrings.retry), findsOneWidget);
      await _delete(app);

      expect(app.session.appleAuthorizationCalls, 1);
      expect(app.network.count(_deleteRequest), 2);
      expect(app.path, AppPaths.access);
    }, variant: _ios);

    testWidgets("a blocked account shows the blocked message", (tester) async {
      final app = await _onDeletion(tester, setUp: linked);
      app.network.enqueueAppleRevocation(
        const ConventionReply(
          status: 409,
          body: '{"code": "account_deletion_blocked", "detail": "x"}',
        ),
      );

      await _delete(app);

      expect(find.text(AccountDeletionStrings.blocked), findsOneWidget);
      expect(app.network.count(_deleteRequest), 0);
    }, variant: _ios);

    testWidgets("on Android keeps the manual steps and no sheet", (
      tester,
    ) async {
      final app = await _onDeletion(tester, setUp: linked);
      expect(find.text(AccountDeletionStrings.appleNote), findsOneWidget);
      expect(find.text(AccountDeletionStrings.appleUrl), findsOneWidget);
      app.network.enqueueAccount(_noContent);

      await _delete(app);

      expect(app.session.appleAuthorizationCalls, 0);
      expect(app.network.count(_revokeRequest), 0);
      expect(app.path, AppPaths.access);
    });
  });

  // A player who removed Apple can still have the grant (#571).
  testWidgets("no linked Apple account shows Apple's steps and no sheet", (
    tester,
  ) async {
    final app = await _onDeletion(tester);
    expect(find.text(AccountDeletionStrings.appleConfirm), findsNothing);
    expect(find.text(AccountDeletionStrings.appleNote), findsOneWidget);
    expect(find.text(AccountDeletionStrings.appleUrl), findsOneWidget);
    app.network.enqueueAccount(_noContent);

    await _delete(app);

    expect(app.network.count(_revokeRequest), 0);
    expect(app.network.count(_deleteRequest), 1);
    expect(app.path, AppPaths.access);
  }, variant: _bothPlatforms);

  testWidgets("an unknown answer shows Apple's steps", (tester) async {
    await _onDeletion(tester, setUp: (session) => session.appleLinked = null);

    expect(find.text(AccountDeletionStrings.appleConfirm), findsNothing);
    expect(find.text(AccountDeletionStrings.appleNote), findsOneWidget);
  }, variant: _bothPlatforms);

  testWidgets("on iOS, no note shows until the answer is known", (
    tester,
  ) async {
    final lookup = Completer<void>();
    await _onDeletion(
      tester,
      setUp: (session) => session
        ..appleLinked = true
        ..appleLookup = lookup.future,
    );
    expect(find.text(AccountDeletionStrings.appleNote), findsNothing);
    expect(find.text(AccountDeletionStrings.appleConfirm), findsNothing);

    lookup.complete();
    await tester.pumpAndSettle();

    expect(find.text(AccountDeletionStrings.appleConfirm), findsOneWidget);
    expect(find.text(AccountDeletionStrings.appleNote), findsNothing);
  }, variant: _ios);
}
