import "dart:async";

import "package:flutter_test/flutter_test.dart";
import "package:material_ui/material_ui.dart";
import "package:tailtag_mobile/app/router.dart";
import "package:tailtag_mobile/core/auth/auth_attempt_result.dart";
import "package:tailtag_mobile/core/auth/auth_failure.dart";
import "package:tailtag_mobile/core/auth/auth_state.dart";
import "package:tailtag_mobile/core/auth/passkey.dart";
import "package:tailtag_mobile/core/ui/tokens.dart";
import "package:tailtag_mobile/features/account_access/access_flow_controller.dart";
import "package:tailtag_mobile/features/account_access/account_access_strings.dart";
import "package:tailtag_mobile/features/account_access/apple_button.dart";
import "package:tailtag_mobile/features/account_access/google_button.dart";

import "../../support/app_test_support.dart";
import "../../support/auth_test_support.dart";

Finder _key(String key) => find.byKey(Key(key));

bool _enabled(WidgetTester tester, String key) {
  final button = find.descendant(
    of: _key(key),
    matching: find.byWidgetPredicate((widget) => widget is ButtonStyleButton),
  );
  return tester.widget<ButtonStyleButton>(button).onPressed != null;
}

/// One provider action as the account screen offers it.
typedef _Provider = ({
  String name,
  String key,
  TargetPlatform platform,
  void Function(FakeAuthSession, AuthAttemptResult) setResult,
  void Function(FakeAuthSession, AuthFailure?) setFailure,
  int Function(FakeAuthSession) calls,
  String unavailableText,
});

final _providers = <_Provider>[
  (
    name: "Google",
    key: "access-google",
    platform: TargetPlatform.android,
    setResult: (session, result) => session.googleResult = result,
    setFailure: (session, failure) => session.googleFailure = failure,
    calls: (session) => session.googleCalls,
    unavailableText:
        "Google sign-in is not available on this device. Add a Google "
        "account in Settings, or use email.",
  ),
  (
    name: "Apple",
    key: "access-apple",
    platform: TargetPlatform.iOS,
    setResult: (session, result) => session.appleResult = result,
    setFailure: (session, failure) => session.appleFailure = failure,
    calls: (session) => session.appleCalls,
    unavailableText:
        "Sign in with Apple is not available on this device. Sign in to "
        "your Apple Account in Settings, or use email.",
  ),
];

/// The account controls that a pending attempt disables on [platform].
List<String> _accessKeys(TargetPlatform platform) => [
  "access-create-account",
  "access-sign-in",
  if (platform == TargetPlatform.iOS) "access-apple",
  "access-google",
];

/// The controls of the sign-in screen that a pending passkey attempt disables.
const _signInKeys = [
  "access-send-code",
  "access-passkey",
  "access-switch-mode",
];

const _email = "player+clerk_test@example.invalid";

String _typedEmail(WidgetTester tester) => tester
    .widget<EditableText>(
      find.descendant(
        of: _key("access-email"),
        matching: find.byType(EditableText),
      ),
    )
    .controller
    .text;

/// Opens the sign-in screen with a typed address.
Future<AppHarness> _signInScreen(
  WidgetTester tester, {
  FakeAuthSession? session,
  ScriptedNetwork? network,
}) async {
  final app = await pumpApp(
    tester,
    session: session ?? FakeAuthSession(),
    network: network,
  );
  await app.tap("access-sign-in");
  await tester.enterText(_key("access-email"), _email);
  await tester.pump();
  expect(app.path, AppPaths.email);
  return app;
}

void main() {
  for (final p in _providers) {
    group("${p.name} on ${p.platform.name}", () {
      final variant = TargetPlatformVariant.only(p.platform);

      testWidgets("a completed attempt reaches the identity bootstrap", (
        tester,
      ) async {
        fakePlatformViews();
        final app = await pumpApp(
          tester,
          session: FakeAuthSession(),
          network: ScriptedNetwork([200]),
        );

        await app.tap(p.key);

        expect(p.calls(app.session), 1);
        expect(app.network.requests, 1, reason: "only GET /api/me/");
        expect(app.path, AppPaths.home);
      }, variant: variant);

      testWidgets("a cancelled attempt returns to the choices with no "
          "banner and no request", (tester) async {
        fakePlatformViews();
        final app = await pumpApp(tester, session: FakeAuthSession());
        p.setResult(app.session, const AuthAttemptCancelled());

        await app.tap(p.key);

        expect(app.path, AppPaths.access);
        expect(app.session.state, isA<AuthSignedOut>());
        expect(_key("access-provider-failure"), findsNothing);
        expect(app.network.requests, 0);
        expect(_enabled(tester, p.key), isTrue);
      }, variant: variant);

      testWidgets("an unavailable provider shows its own banner and keeps "
          "every choice, and a new tap retries", (tester) async {
        fakePlatformViews();
        final app = await pumpApp(tester, session: FakeAuthSession());
        p.setFailure(app.session, const AuthProviderUnavailableFailure());

        await app.tap(p.key);

        expect(app.path, AppPaths.access);
        expect(find.text(p.unavailableText), findsOneWidget);
        for (final key in _accessKeys(p.platform)) {
          expect(_enabled(tester, key), isTrue, reason: key);
        }

        p.setFailure(app.session, null);
        app.network.enqueue(200);
        await app.tap(p.key);
        expect(p.calls(app.session), 2);
        expect(app.path, AppPaths.home);
      }, variant: variant);

      testWidgets("an attempt that needs an email code shows the provider "
          "code screen, and Back ends the attempt", (tester) async {
        fakePlatformViews();
        final app = await pumpApp(tester, session: FakeAuthSession());
        p.setResult(app.session, const AuthAttemptNeedsEmailCode());

        await app.tap(p.key);

        expect(app.path, AppPaths.providerCode);
        expect(
          find.text(AccountAccessStrings.codeBodyProvider),
          findsOneWidget,
        );
        expect(find.text(AccountAccessStrings.changeEmail), findsNothing);
        await tester.tap(find.text(AccountAccessStrings.back));
        await app.settle();
        expect(app.path, AppPaths.access);
        expect(app.container.read(accessFlowProvider).codeSent, isFalse);

        await app.tap(p.key);
        await tester.enterText(_key("access-code"), "123456");
        await tester.pump();
        app.network.enqueue(200);
        await app.tap("access-verify");
        expect(app.session.verifyCodeCalls, ["123456"]);
        expect(app.path, AppPaths.home);
      }, variant: variant);

      testWidgets("a pending attempt disables every access control and "
          "sends once", (tester) async {
        fakePlatformViews();
        final app = await pumpApp(tester, session: FakeAuthSession());
        p.setResult(app.session, const AuthAttemptCancelled());
        app.session.gate = Completer<void>();

        await tester.tap(_key(p.key));
        await tester.pump();
        await tester.tap(_key(p.key), warnIfMissed: false);
        await tester.pump();

        expect(app.session.accessCalls, 1);
        for (final key in _accessKeys(p.platform)) {
          expect(_enabled(tester, key), isFalse, reason: key);
        }
        app.session.gate!.complete();
        app.session.gate = null;
        await app.settle();
        expect(_enabled(tester, p.key), isTrue);
      }, variant: variant);
    });
  }

  group("the provider section depends on the platform", () {
    testWidgets("iOS shows Apple first, then Google", (tester) async {
      fakePlatformViews();
      await pumpApp(tester, session: FakeAuthSession());

      final apple = tester.getRect(_key("access-apple"));
      final google = tester.getRect(_key("access-google"));
      expect(apple.bottom, lessThanOrEqualTo(google.top));
      expect(apple.width, google.width);
      expect(apple.height, greaterThanOrEqualTo(google.height));
      expect(
        google.bottom,
        lessThanOrEqualTo(tester.getRect(_key("access-privacy-policy")).top),
      );
    }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

    testWidgets("on a 375 x 667 screen, the Apple and Google buttons and the "
        "passkey button show without scrolling", (tester) async {
      tester.view
        ..physicalSize = const Size(375, 667)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      fakePlatformViews();
      final app = await pumpApp(tester, session: FakeAuthSession());

      expect(
        tester.getRect(_key("access-apple")).bottom,
        lessThanOrEqualTo(667),
      );
      expect(
        tester.getRect(_key("access-google")).bottom,
        lessThanOrEqualTo(667),
      );

      await tester.tap(_key("access-sign-in"));
      await app.settle();
      expect(
        tester.getRect(_key("access-passkey")).bottom,
        lessThanOrEqualTo(667),
      );
    }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

    testWidgets("Android shows no Apple action", (tester) async {
      await pumpApp(tester, session: FakeAuthSession());

      expect(_key("access-apple"), findsNothing);
      expect(_key("access-google"), findsOneWidget);
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));
  });

  group("the Apple button uses the native button in the theme's style", () {
    // Apple's guidelines: black on light backgrounds, white on dark ones.
    final styles = <Brightness, String>{
      Brightness.light: "black",
      Brightness.dark: "white",
    };
    for (final MapEntry(key: brightness, value: style) in styles.entries) {
      testWidgets(brightness.name, (tester) async {
        fakePlatformViews();
        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData(brightness: brightness),
            home: Scaffold(body: AppleButton(onPressed: () {})),
          ),
        );

        final view = tester.widget<UiKitView>(find.byType(UiKitView));
        expect(view.viewType, appleButtonViewType);
        expect(view.creationParams, {"style": style});
        expect(
          tester.getSize(find.byType(AppleButton)).height,
          greaterThanOrEqualTo(TokenSize.minTarget),
        );
        expect(
          find.bySemanticsLabel(AccountAccessStrings.continueWithApple),
          findsOneWidget,
        );
      }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));
    }
  });

  group("the Google button follows Google's branding colors", () {
    // The values of Google's sign-in branding guidelines.
    final themes = <Brightness, (int, int, int, String)>{
      Brightness.light: (
        0xFFFFFFFF,
        0xFF747775,
        0xFF1F1F1F,
        "assets/images/google/google_g_light.png",
      ),
      Brightness.dark: (
        0xFF131314,
        0xFF8E918F,
        0xFFE3E3E3,
        "assets/images/google/google_g_dark.png",
      ),
    };
    for (final MapEntry(key: brightness, value: expected) in themes.entries) {
      testWidgets(brightness.name, (tester) async {
        final (fill, stroke, text, logoAsset) = expected;
        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData(brightness: brightness),
            home: Scaffold(
              body: GoogleButton(
                label: AccountAccessStrings.continueWithGoogle,
                onPressed: () {},
              ),
            ),
          ),
        );

        final style = tester
            .widget<OutlinedButton>(find.byType(OutlinedButton))
            .style!;
        expect(style.backgroundColor!.resolve(const {}), Color(fill));
        expect(style.side!.resolve(const {})!.color, Color(stroke));
        expect(style.foregroundColor!.resolve(const {}), Color(text));
        // Google sets the look of this button, so it takes no TailTag font.
        // Its size matches the buttons around it (#635 G12, G17).
        final labelStyle = style.textStyle!.resolve(const {})!;
        expect(labelStyle.fontFamily, isNull);
        expect(labelStyle.fontSize, TokenTypography.labelLarge.fontSize);
        expect(labelStyle.fontWeight, TokenTypography.labelLarge.fontWeight);
        expect(
          tester.getSize(find.byType(OutlinedButton)).height,
          greaterThanOrEqualTo(TokenSize.minTarget),
        );
        final logo = tester.widget<Image>(find.byType(Image));
        expect((logo.image as AssetImage).assetName, logoAsset);
        expect(
          find.bySemanticsLabel(AccountAccessStrings.continueWithGoogle),
          findsOneWidget,
        );
      });
    }
  });

  testWidgets("the account screen has no passkey control and no paw icon, and "
      "it links both documents", (tester) async {
    final browser = FakeLinkOpener();
    final app = await pumpApp(
      tester,
      session: FakeAuthSession(),
      linkOpener: browser,
    );

    expect(_key("access-passkey"), findsNothing);
    expect(find.textContaining("asskey"), findsNothing);
    expect(find.byIcon(Icons.pets_outlined), findsNothing);
    // The same bold style as the headings of the email screens.
    expect(
      tester.widget<Text>(find.text(AccountAccessStrings.welcomeTitle)).style,
      isA<TextStyle>()
          .having((s) => s.fontSize, "size", 24)
          .having((s) => s.fontWeight, "weight", FontWeight.w700),
    );

    await app.tap("access-terms");
    await app.tap("access-privacy-policy");
    expect(browser.opened.map((url) => url.path), ["/terms/", "/privacy/"]);
  });

  group("passkey sign-in", () {
    final android = TargetPlatformVariant.only(TargetPlatform.android);

    testWidgets("sits below Send code on the sign-in screen only, and a "
        "completed sign-in reaches the identity bootstrap", (tester) async {
      final app = await _signInScreen(tester, network: ScriptedNetwork([200]));
      expect(
        tester.getRect(_key("access-send-code")).bottom,
        lessThanOrEqualTo(tester.getRect(_key("access-passkey")).top),
      );
      await app.tap("access-switch-mode");
      expect(_key("access-passkey"), findsNothing);
      await app.tap("access-switch-mode");

      await app.tap("access-passkey");

      expect(app.session.passkeySignInCalls, 1);
      expect(app.path, AppPaths.home);
    }, variant: android);

    testWidgets("a cancelled sheet stays on the sign-in screen with no banner "
        "and keeps the typed address", (tester) async {
      final app = await _signInScreen(tester);
      app.session.passkeySignInResult = const AuthAttemptCancelled();

      await app.tap("access-passkey");

      expect(app.path, AppPaths.email);
      expect(_key("access-failure"), findsNothing);
      expect(_typedEmail(tester), _email);
      expect(app.network.requests, 0);

      await app.tap("access-send-code");
      expect(app.session.startEmailSignInCalls, [_email]);
    }, variant: android);

    testWidgets("a pending attempt disables every control, sends once, and "
        "blocks Back", (tester) async {
      final app = await _signInScreen(tester);
      app.session
        ..passkeySignInResult = const AuthAttemptCancelled()
        ..gate = Completer<void>();

      await tester.tap(_key("access-passkey"));
      await tester.pump();
      await tester.tap(_key("access-passkey"), warnIfMissed: false);
      await tester.binding.handlePopRoute();
      await tester.pump();

      expect(app.session.accessCalls, 1);
      expect(app.path, AppPaths.email);
      for (final key in _signInKeys) {
        expect(_enabled(tester, key), isFalse, reason: key);
      }
      app.session.gate!.complete();
      app.session.gate = null;
      await app.settle();
      for (final key in _signInKeys) {
        expect(_enabled(tester, key), isTrue, reason: key);
      }
    }, variant: android);

    testWidgets("an attempt that needs an email code opens code entry, and "
        "Back returns to the typed address", (tester) async {
      final app = await _signInScreen(tester);
      app.session.passkeySignInResult = const AuthAttemptNeedsEmailCode();

      await app.tap("access-passkey");

      expect(app.path, AppPaths.code);
      expect(find.text(AccountAccessStrings.codeBodyProvider), findsOneWidget);
      expect(find.text(AccountAccessStrings.changeEmail), findsNothing);
      await tester.tap(find.text(AccountAccessStrings.back));
      await app.settle();
      expect(app.path, AppPaths.email);
      expect(app.container.read(accessFlowProvider).codeSent, isFalse);
      expect(_typedEmail(tester), _email);

      await app.tap("access-passkey");
      await tester.enterText(_key("access-code"), "123456");
      await tester.pump();
      app.network.enqueue(200);
      await app.tap("access-verify");
      expect(app.session.verifyCodeCalls, ["123456"]);
      expect(app.path, AppPaths.home);
    }, variant: android);

    final failures = <({AuthFailure failure, String text})>[
      (
        failure: const AuthPasskeyUnavailableFailure(),
        text:
            "This device cannot use a passkey right now. Sign in another "
            "way.",
      ),
      (
        failure: const AuthAccountNotFoundFailure(),
        text: "No TailTag account uses that passkey. Sign in another way.",
      ),
    ];
    for (final f in failures) {
      testWidgets("${f.failure.name} explains it on the sign-in screen and "
          "keeps every choice", (tester) async {
        final app = await _signInScreen(tester);
        app.session.passkeySignInFailure = f.failure;

        await app.tap("access-passkey");

        expect(app.path, AppPaths.email);
        expect(find.text(f.text), findsOneWidget);
        // The typed address did not fail, so the banner offers no new account.
        expect(find.text(AccountAccessStrings.createInstead), findsNothing);
        expect(_typedEmail(tester), _email);
        for (final key in _signInKeys) {
          expect(_enabled(tester, key), isTrue, reason: key);
        }
        expect(app.session.passkeySignInCalls, 1, reason: "no retry");

        await tester.pageBack();
        await app.settle();
        expect(app.path, AppPaths.access);
        expect(_key("access-provider-failure"), findsNothing);
        for (final key in _accessKeys(TargetPlatform.android)) {
          expect(_enabled(tester, key), isTrue, reason: key);
        }
      }, variant: android);
    }

    testWidgets("when passkeys are unavailable, the sign-in screen shows no "
        "passkey button or note, and email stays", (tester) async {
      await _signInScreen(
        tester,
        session: FakeAuthSession()
          ..availability = PasskeyAvailability.unavailable,
      );

      expect(_key("access-passkey"), findsNothing);
      expect(find.textContaining("asskey"), findsNothing);
      expect(_enabled(tester, "access-send-code"), isTrue);
    }, variant: android);
  });
}
