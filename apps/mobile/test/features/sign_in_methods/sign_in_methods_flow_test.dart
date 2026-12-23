import "dart:async";

import "package:flutter_riverpod/flutter_riverpod.dart";
import "package:flutter_test/flutter_test.dart";
import "package:material_ui/material_ui.dart";
import "package:tailtag_mobile/app/router.dart";
import "package:tailtag_mobile/core/auth/auth_attempt_result.dart";
import "package:tailtag_mobile/core/auth/auth_failure.dart";
import "package:tailtag_mobile/core/auth/auth_providers.dart";
import "package:tailtag_mobile/core/auth/auth_state.dart";
import "package:tailtag_mobile/core/auth/sign_in_methods.dart";
import "package:tailtag_mobile/core/session/foreground_signal.dart";
import "package:tailtag_mobile/features/account_access/account_access_strings.dart";
import "package:tailtag_mobile/features/sign_in_methods/sign_in_methods_controller.dart";
import "package:tailtag_mobile/features/sign_in_methods/sign_in_methods_strings.dart";

import "../../support/app_test_support.dart";
import "../../support/auth_test_support.dart";

const _google = LinkedAccount(
  id: "google_1",
  provider: LinkedProvider.google,
  address: "g@example.com",
);
const _apple = LinkedAccount(id: "apple_1", provider: LinkedProvider.apple);
const _second = EmailMethod(id: "em_9", address: "second@example.com");

Finder _key(String key) => find.byKey(Key(key));

/// The signed-in app on the sign-in methods screen, in a tall window.
Future<AppHarness> _open(
  WidgetTester tester, {
  void Function(FakeAuthSession session)? setUp,
}) async {
  tester.view.physicalSize = const Size(1200, 5400);
  addTearDown(tester.view.resetPhysicalSize);
  final session = FakeAuthSession(initial: const AuthSignedIn());
  setUp?.call(session);
  final app = await pumpApp(
    tester,
    session: session,
    network: ScriptedNetwork([200]),
  );
  await app.tap("account-menu");
  await app.tap("entry-sign-in-methods");
  expect(app.path, AppPaths.signInMethods);
  return app;
}

Future<void> _emailAction(AppHarness app, String address, String key) async {
  await app.tester.tap(
    find.byTooltip(SignInMethodsStrings.emailActions(address)),
  );
  await app.settle();
  await app.tap(key);
}

/// Enters [address] and sends the code.
Future<void> _send(AppHarness app, String address) async {
  await app.tester.enterText(_key("new-email-address"), address);
  await app.settle();
  await app.tap("new-email-send");
}

Future<void> _verify(AppHarness app) async {
  await app.tester.enterText(_key("new-email-code"), "000000");
  await app.settle();
  await app.tap("new-email-verify");
}

Future<void> _startChange(AppHarness app) =>
    _emailAction(app, "old@example.com", "sign-in-methods-email-change");

String _message(SignInMethodsChange change, AuthFailure failure) =>
    SignInMethodsStrings.failureMessage(change, failure);

void main() {
  group("the list", () {
    testWidgets("shows each verified method, and Close derives the stage", (
      tester,
    ) async {
      final app = await _open(
        tester,
        setUp: (session) => session
          ..emails.add(_second)
          ..accounts.add(_google),
      );
      expect(find.text("old@example.com"), findsOneWidget);
      expect(find.text(SignInMethodsStrings.mainAddress), findsOneWidget);
      expect(find.text("second@example.com"), findsOneWidget);
      expect(find.text("g@example.com"), findsOneWidget);
      expect(_key("sign-in-methods-add-google"), findsNothing);
      expect(_key("sign-in-methods-passkeys"), findsOneWidget);
      expect(find.textContaining("em_"), findsNothing);

      app.network.enqueue(200);
      await app.tap("sign-in-methods-close");
      expect(app.network.requests, 2);
      expect(app.path, AppPaths.home);
    });

    testWidgets("a single address has no main note", (tester) async {
      await _open(tester);
      expect(find.text(SignInMethodsStrings.mainAddress), findsNothing);
    });

    testWidgets("Android shows a linked Apple account and no Add", (
      tester,
    ) async {
      await _open(
        tester,
        setUp: (session) => session
          ..appleEnabled = false
          ..accounts.add(_apple),
      );
      expect(find.text(SignInMethodsStrings.appleOnlyOnIphone), findsOneWidget);
      expect(_key("sign-in-methods-remove-apple"), findsOneWidget);
      expect(_key("sign-in-methods-add-apple"), findsNothing);
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));

    testWidgets("Android without a linked Apple account hides Apple", (
      tester,
    ) async {
      await _open(tester, setUp: (session) => session.appleEnabled = false);
      expect(find.text(SignInMethodsStrings.appleHeading), findsNothing);
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));

    testWidgets("iOS shows a linked Apple account without the Android note", (
      tester,
    ) async {
      await _open(tester, setUp: (session) => session.accounts.add(_apple));
      expect(find.text(SignInMethodsStrings.connected), findsOneWidget);
      expect(find.text(SignInMethodsStrings.appleOnlyOnIphone), findsNothing);
    }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

    testWidgets("a failed read allows no change until a read succeeds", (
      tester,
    ) async {
      final app = await _open(
        tester,
        setUp: (session) =>
            session.methodReadFailures.add(const AuthConnectivityFailure()),
      );
      expect(_key("sign-in-methods-read-failure"), findsOneWidget);
      expect(_key("sign-in-methods-add-email"), findsNothing);

      await app.tap("sign-in-methods-retry");
      expect(app.session.methodReads, 2);
      expect(find.text("old@example.com"), findsOneWidget);
    });

    testWidgets("a session end leaves the screen", (tester) async {
      final app = await _open(tester);
      app.session.emit(const AuthSignedOut());
      await app.settle();
      expect(app.path, AppPaths.access);
    });

    testWidgets("fits large text with labeled targets", (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final semantics = tester.ensureSemantics();
      await _open(
        tester,
        setUp: (session) => session.accounts.addAll([_google, _apple]),
      );
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      expect(tester.takeException(), isNull);
      semantics.dispose();
    });
  });

  group("email", () {
    testWidgets("adding keeps the other address", (tester) async {
      final app = await _open(tester);
      await app.tap("sign-in-methods-add-email");
      await _send(app, " new@example.com ");
      expect(app.session.emails, hasLength(1), reason: "no change yet");
      expect(
        find.text(AccountAccessStrings.codeBody("new@example.com")),
        findsOneWidget,
      );
      await _verify(app);

      expect(app.session.methodCalls, [
        "start new@example.com",
        "verify 000000 null",
      ]);
      expect(find.text("old@example.com"), findsOneWidget);
      expect(find.text("new@example.com"), findsOneWidget);
      expect(find.text("Email added"), findsOneWidget);
    });

    testWidgets("changing replaces the old address", (tester) async {
      final app = await _open(tester);
      await _startChange(app);
      expect(
        find.text(SignInMethodsStrings.changeBody("old@example.com")),
        findsOneWidget,
      );
      await _send(app, "new@example.com");
      await _verify(app);

      expect(app.session.methodCalls.last, "verify 000000 em_1");
      expect(find.text("old@example.com"), findsNothing);
      expect(find.text("new@example.com"), findsOneWidget);
      expect(find.text("Email changed"), findsOneWidget);
    });

    for (final (failure, linked) in [
      (const AuthConnectivityFailure(), false),
      (const AuthEmailLinkedFailure(), true),
    ]) {
      testWidgets("an old address that stays (${failure.name}) offers its "
          "removal only", (tester) async {
        final app = await _open(
          tester,
          setUp: (session) => session.oldAddressFailure = failure,
        );
        await _startChange(app);
        await _send(app, "new@example.com");
        await _verify(app);
        expect(
          find.text(
            SignInMethodsStrings.oldAddressStays(
              "old@example.com",
              linked: linked,
            ),
          ),
          findsOneWidget,
        );
        expect(find.text("Email changed"), findsNothing);

        await tester.tap(find.text(SignInMethodsStrings.removeOldAddress));
        await app.settle();
        expect(app.session.methodCalls.last, "finish em_1 em_2");
        expect(find.text("old@example.com"), findsNothing);
        expect(_key("sign-in-methods-old-address"), findsNothing);
        expect(find.text("Email changed"), findsOneWidget);
      });
    }

    testWidgets("adding another address keeps the offer", (tester) async {
      final app = await _open(
        tester,
        setUp: (session) =>
            session.oldAddressFailure = const AuthConnectivityFailure(),
      );
      await _startChange(app);
      await _send(app, "new@example.com");
      await _verify(app);
      await app.tap("sign-in-methods-add-email");
      await _send(app, "third@example.com");
      await _verify(app);
      expect(find.text("third@example.com"), findsOneWidget);
      expect(_key("sign-in-methods-old-address"), findsOneWidget);
    });

    testWidgets("a failed retry keeps the offer", (tester) async {
      final app = await _open(
        tester,
        setUp: (session) =>
            session.oldAddressFailure = const AuthConnectivityFailure(),
      );
      await _startChange(app);
      await _send(app, "new@example.com");
      await _verify(app);
      app.session.methodFailure = const AuthConnectivityFailure();
      await tester.tap(find.text(SignInMethodsStrings.removeOldAddress));
      await app.settle();
      expect(_key("sign-in-methods-old-address"), findsOneWidget);
      expect(find.text("Email changed"), findsNothing);
    });

    testWidgets("an invalid address and an own address send nothing", (
      tester,
    ) async {
      final app = await _open(tester);
      await app.tap("sign-in-methods-add-email");
      await _send(app, "nope");
      expect(find.text(AccountAccessStrings.emailInvalid), findsOneWidget);
      await _send(app, "OLD@example.com");
      expect(find.text(SignInMethodsStrings.alreadyYours), findsOneWidget);
      expect(app.session.methodCalls, isEmpty);
    });

    testWidgets("an address of another account changes nothing", (
      tester,
    ) async {
      final app = await _open(
        tester,
        setUp: (session) =>
            session.methodFailure = const AuthAccountExistsFailure(),
      );
      await app.tap("sign-in-methods-add-email");
      await _send(app, "taken@example.com");
      expect(
        find.text(
          _message(
            SignInMethodsChange.sendCode,
            const AuthAccountExistsFailure(),
          ),
        ),
        findsOneWidget,
      );
      expect(_key("new-email-address"), findsOneWidget);
    });

    testWidgets("a wrong code, a rate limit, and a resend stay on the code", (
      tester,
    ) async {
      final app = await _open(tester);
      await app.tap("sign-in-methods-add-email");
      await _send(app, "new@example.com");
      app.session.methodFailure = const AuthInvalidCodeFailure();
      await _verify(app);
      expect(_key("new-email-failure"), findsOneWidget);
      expect(_key("new-email-code"), findsOneWidget);

      app.session.methodFailure = const AuthRateLimitedFailure();
      await app.tap("new-email-resend");
      expect(_key("new-email-failure"), findsOneWidget);

      await app.tap("new-email-resend");
      expect(find.text(AccountAccessStrings.codeResent), findsOneWidget);
      await _verify(app);
      expect(find.text("Email added"), findsOneWidget);
    });

    testWidgets("Back goes one step at a time and changes nothing", (
      tester,
    ) async {
      final app = await _open(tester);
      await app.tap("sign-in-methods-add-email");
      await _send(app, "new@example.com");
      await tester.binding.handlePopRoute();
      await app.settle();
      expect(find.text("new@example.com"), findsOneWidget);
      expect(_key("new-email-address"), findsOneWidget);
      await app.tap("new-email-back");
      expect(_key("sign-in-methods-add-email"), findsOneWidget);
      expect(app.path, AppPaths.signInMethods);
      expect(app.session.emails, hasLength(1));
    });

    testWidgets("a lost verify response shows the fresh list, not success", (
      tester,
    ) async {
      final app = await _open(tester);
      await app.tap("sign-in-methods-add-email");
      await _send(app, "new@example.com");
      app.session
        ..methodFailure = const AuthConnectivityFailure()
        ..methodAppliesDespiteFailure = true;
      await _verify(app);
      expect(_key("sign-in-methods-unconfirmed"), findsOneWidget);
      expect(find.text("new@example.com"), findsOneWidget);
      expect(find.text("Email added"), findsNothing);
    });
  });

  group("Google and Apple", () {
    for (final (name, notice) in [
      ("google", "Google added"),
      ("apple", "Apple added"),
    ]) {
      testWidgets("adding $name shows it", (tester) async {
        final app = await _open(tester);
        await app.tap("sign-in-methods-add-$name");
        expect(app.session.methodCalls, ["link $name"]);
        expect(find.text(notice), findsOneWidget);
        expect(_key("sign-in-methods-remove-$name"), findsOneWidget);
        expect(_key("sign-in-methods-add-$name"), findsNothing);
      });
    }

    testWidgets("a cancel shows nothing after a fresh read", (tester) async {
      final app = await _open(
        tester,
        setUp: (session) => session.linkResult = const AuthAttemptCancelled(),
      );
      await app.tap("sign-in-methods-add-google");
      expect(app.session.methodReads, 2);
      expect(_key("sign-in-methods-failure"), findsNothing);
      expect(_key("sign-in-methods-unconfirmed"), findsNothing);
    });

    testWidgets("a cancel of a link that Clerk finished still shows it", (
      tester,
    ) async {
      final app = await _open(
        tester,
        setUp: (session) => session.linkResult = const AuthAttemptCancelled(),
      );
      final gate = app.session.gate = Completer<void>();
      await tester.tap(_key("sign-in-methods-add-google"));
      await tester.pump();
      app.session.accounts.add(_google);
      app.session.gate = null;
      gate.complete();
      await app.settle();
      expect(find.text("g@example.com"), findsOneWidget);
      expect(find.text("Google added"), findsOneWidget);
    });

    testWidgets("a return to the app shows a link that finished later", (
      tester,
    ) async {
      final app = await _open(tester);
      app.session.accounts.add(_google);
      app.container.read(foregroundSignalProvider.notifier).fire();
      await app.settle();
      expect(find.text("g@example.com"), findsOneWidget);
    });

    testWidgets("a return to the app reads again after a failed read", (
      tester,
    ) async {
      final app = await _open(
        tester,
        setUp: (session) => session.linkResult = const AuthAttemptCancelled(),
      );
      app.session.methodReadFailures.add(const AuthConnectivityFailure());
      await app.tap("sign-in-methods-add-google");
      expect(find.text("g@example.com"), findsNothing);
      app.session.accounts.add(_google);
      app.container.read(foregroundSignalProvider.notifier).fire();
      await app.settle();
      expect(find.text("g@example.com"), findsOneWidget);
    });

    testWidgets("a return to the app keeps the code entry", (tester) async {
      final app = await _open(tester);
      await app.tap("sign-in-methods-add-email");
      await _send(app, "new@example.com");
      app.container.read(foregroundSignalProvider.notifier).fire();
      await app.settle();
      expect(app.session.methodReads, 1);
      expect(_key("new-email-code"), findsOneWidget);
    });

    testWidgets("an account of another player is refused", (tester) async {
      final app = await _open(
        tester,
        setUp: (session) =>
            session.methodFailure = const AuthAccountExistsFailure(),
      );
      await app.tap("sign-in-methods-add-google");
      expect(
        find.text(
          _message(
            SignInMethodsChange.google,
            const AuthAccountExistsFailure(),
          ),
        ),
        findsOneWidget,
      );
      expect(app.session.accounts, isEmpty);
    });

    testWidgets("reverification warns and never signs out", (tester) async {
      final app = await _open(
        tester,
        setUp: (session) =>
            session.methodFailure = const AuthReverificationRequiredFailure(),
      );
      await app.tap("sign-in-methods-add-google");
      expect(find.text(SignInMethodsStrings.reverification), findsOneWidget);
      expect(app.session.signOutCalls, 0);
      expect(app.path, AppPaths.signInMethods);
    });

    testWidgets("after an unknown outcome, changes wait for a read", (
      tester,
    ) async {
      final app = await _open(
        tester,
        setUp: (session) =>
            session.methodFailure = const AuthUnexpectedFailure(),
      );
      app.session.methodReadFailures.add(const AuthConnectivityFailure());
      await app.tap("sign-in-methods-add-google");
      expect(_key("sign-in-methods-read-failure"), findsOneWidget);
      await app.tap("sign-in-methods-add-google");
      expect(app.session.methodCalls, hasLength(1));

      await app.tap("sign-in-methods-retry");
      expect(_key("sign-in-methods-unconfirmed"), findsOneWidget);
      await app.tap("sign-in-methods-add-google");
      expect(app.session.methodCalls, hasLength(2));
    });

    testWidgets("Close and Back wait while a change runs", (tester) async {
      final app = await _open(tester);
      final gate = app.session.gate = Completer<void>();
      await tester.tap(_key("sign-in-methods-add-google"));
      await tester.pump();
      await tester.tap(_key("sign-in-methods-close"), warnIfMissed: false);
      await tester.binding.handlePopRoute();
      await tester.pump();
      expect(app.path, AppPaths.signInMethods);
      app.session.gate = null;
      gate.complete();
      await app.settle();
      expect(find.text("Google added"), findsOneWidget);
    });
  });

  group("removal", () {
    testWidgets("Cancel sends nothing, and Remove removes", (tester) async {
      final app = await _open(
        tester,
        setUp: (session) => session.accounts.add(_google),
      );
      await app.tap("sign-in-methods-remove-google");
      await app.tap("sign-in-methods-remove-cancel");
      expect(app.session.methodCalls, isEmpty);
      await app.tap("sign-in-methods-remove-google");
      await app.tap("sign-in-methods-remove-confirm");
      expect(app.session.methodCalls, ["remove google_1"]);
      expect(find.text("Sign-in method removed"), findsOneWidget);
      expect(find.text("g@example.com"), findsNothing);
    });

    testWidgets("the dialog says when the address still lets the account in", (
      tester,
    ) async {
      final app = await _open(
        tester,
        setUp: (session) => session
          ..accounts.add(_google)
          ..emails.add(const EmailMethod(id: "em_8", address: "G@example.com")),
      );
      await app.tap("sign-in-methods-remove-google");
      expect(
        find.text(
          SignInMethodsStrings.removeAccountBody(
            LinkedProvider.google,
            address: "g@example.com",
          ),
        ),
        findsOneWidget,
      );
    });

    testWidgets("an ended session during a removal shows the fresh list", (
      tester,
    ) async {
      final app = await _open(
        tester,
        setUp: (session) => session
          ..accounts.add(_google)
          ..methodFailure = const AuthSessionEndedFailure(),
      );
      await app.tap("sign-in-methods-remove-google");
      await app.tap("sign-in-methods-remove-confirm");
      expect(_key("sign-in-methods-unconfirmed"), findsOneWidget);
      expect(app.session.methodReads, 2);
    });

    test("a removal that ends after the screen left does not throw", () async {
      final session = FakeAuthSession(initial: const AuthSignedIn())
        ..accounts.add(_google);
      final container = ProviderContainer(
        overrides: [authSessionProvider.overrideWithValue(session)],
      );
      final screen = container.listen(
        signInMethodsControllerProvider,
        (_, _) {},
      );
      await pumpEventQueue();
      expect(screen.read().canChange, isTrue);
      final gate = session.gate = Completer<void>();
      final removal = container
          .read(signInMethodsControllerProvider.notifier)
          .remove("google_1");
      container.dispose();
      gate.complete();
      await expectLater(removal, completes);
      expect(session.accounts, isEmpty);
    });

    testWidgets("removing Apple shows Apple's steps", (tester) async {
      final app = await _open(
        tester,
        setUp: (session) => session.accounts.add(_apple),
      );
      await app.tap("sign-in-methods-remove-apple");
      await app.tap("sign-in-methods-remove-confirm");
      expect(_key("sign-in-methods-apple-steps"), findsOneWidget);
      await app.tap("sign-in-methods-apple-steps-done");
      expect(_key("sign-in-methods-apple-steps"), findsNothing);
    });

    for (final failure in [
      const AuthLastMethodRequiredFailure(),
      const AuthEmailLinkedFailure(),
    ]) {
      testWidgets("${failure.name} explains and keeps the address", (
        tester,
      ) async {
        final app = await _open(
          tester,
          setUp: (session) => session.methodFailure = failure,
        );
        await _emailAction(
          app,
          "old@example.com",
          "sign-in-methods-email-remove",
        );
        await app.tap("sign-in-methods-remove-confirm");
        expect(
          find.text(_message(SignInMethodsChange.remove, failure)),
          findsOneWidget,
        );
        expect(find.text("old@example.com"), findsOneWidget);
        expect(app.session.methodReads, 2);
      });
    }
  });
}
