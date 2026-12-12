import "package:flutter_test/flutter_test.dart";
import "package:material_ui/material_ui.dart";
import "package:tailtag_mobile/core/auth/auth_state.dart";
import "package:tailtag_mobile/core/privacy/privacy_policy.dart";

import "../../support/app_test_support.dart";
import "../../support/auth_test_support.dart";

final Uri _policy = Uri.parse("https://api.tailtag.test/privacy/");

void main() {
  group("privacyPolicyUrlFor", () {
    test("a base with a trailing slash keeps one slash", () {
      expect(
        privacyPolicyUrlFor(Uri.parse("https://api.tailtag.test/")).toString(),
        "https://api.tailtag.test/privacy/",
      );
    });
  });

  group("privacy policy links (#562)", () {
    testWidgets("the account screen opens the policy before sign-up", (
      tester,
    ) async {
      final browser = FakeLinkOpener();
      final app = await pumpApp(
        tester,
        session: FakeAuthSession(),
        linkOpener: browser,
      );

      await app.tap("access-privacy-policy");

      expect(browser.opened, [_policy]);
    });

    // #581: the account menu shows the report code when diagnostics are on.
    testWidgets("the account menu shows the report code", (tester) async {
      final app = await pumpApp(
        tester,
        session: FakeAuthSession(initial: const AuthSignedIn()),
        network: ScriptedNetwork(const [200]),
        reportCode: "AB12-CD34",
      );

      await app.tap("account-menu");

      expect(find.text("Report code: AB12-CD34"), findsOneWidget);
      expect(find.text("Send test error"), findsNothing);
    });

    testWidgets("the account menu opens the policy", (tester) async {
      final browser = FakeLinkOpener();
      final app = await pumpApp(
        tester,
        session: FakeAuthSession(initial: const AuthSignedIn()),
        network: ScriptedNetwork(const [200]),
        linkOpener: browser,
      );

      await app.tap("account-menu");
      await app.tap("entry-privacy-policy");

      expect(browser.opened, [_policy]);
    });

    testWidgets("the deletion screen opens the policy", (tester) async {
      final browser = FakeLinkOpener();
      final app = await pumpApp(
        tester,
        session: FakeAuthSession(initial: const AuthSignedIn()),
        network: ScriptedNetwork(const [200]),
        linkOpener: browser,
      );
      await app.tap("account-menu");
      await app.tap("entry-delete-account");

      await app.tap("account-deletion-privacy-policy");

      expect(browser.opened, [_policy]);
    });

    testWidgets("when the browser does not open, a dialog shows the address", (
      tester,
    ) async {
      final browser = FakeLinkOpener()..opens = false;
      final app = await pumpApp(
        tester,
        session: FakeAuthSession(),
        linkOpener: browser,
      );

      await app.tap("access-privacy-policy");

      expect(find.text(PrivacyPolicyStrings.fallbackTitle), findsOneWidget);
      final address = tester.widget<SelectableText>(
        find.byKey(const Key("privacy-policy-fallback-url")),
      );
      expect(address.data, _policy.toString());

      await app.tap("privacy-policy-fallback-close");

      expect(find.text(PrivacyPolicyStrings.fallbackTitle), findsNothing);
    });
  });
}
