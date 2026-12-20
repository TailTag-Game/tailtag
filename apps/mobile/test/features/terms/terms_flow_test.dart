import "package:flutter_test/flutter_test.dart";
import "package:tailtag_mobile/app/router.dart";
import "package:tailtag_mobile/core/auth/auth_state.dart";
import "package:tailtag_mobile/core/ui/generic_error.dart";
import "package:tailtag_mobile/features/terms/terms_strings.dart";

import "../../support/app_test_support.dart";
import "../../support/auth_test_support.dart";

Future<AppHarness> _pump(WidgetTester tester, List<ProfileReply> profiles) =>
    pumpApp(
      tester,
      session: FakeAuthSession(initial: const AuthSignedIn()),
      network: ScriptedNetwork([200], profiles),
    );

void main() {
  testWidgets("an onboarded player who has not accepted the terms sees only "
      "the terms screen, and Accept opens the app", (tester) async {
    final app = await _pump(tester, [
      ProfileReply.termsRequired,
      ProfileReply.complete,
    ]);
    expect(app.path, AppPaths.termsAcceptance);

    app.container.read(routerProvider).go(AppPaths.conventionPicker);
    await app.settle();
    expect(app.path, AppPaths.termsAcceptance);

    await app.tap("terms-accept");

    expect(app.network.termsAccepts, [
      {"terms_version": 2},
    ]);
    expect(app.path, AppPaths.home);
  });

  testWidgets("a disabled player sees the account-unavailable screen, not the "
      "terms screen", (tester) async {
    final app = await _pump(tester, const [
      ProfileReply(
        body:
            '{"handle": "finn_42", "display_name": "Finn", "avatar_url": null, '
            '"onboarding_complete": true, "is_enabled": false, '
            '"handle_change_available_at": null, '
            '"terms_acceptance_required": true}',
      ),
    ]);

    expect(app.path, AppPaths.accountUnavailable);
  });

  final failures = {
    "newer terms on the server": (
      reply: const ProfileReply(
        status: 400,
        body: '{"terms_version": ["Accept the current terms of use."]}',
      ),
      banner: TermsStrings.outdated,
    ),
    "a server error": (
      reply: const ProfileReply(status: 500, body: "{}"),
      banner: GenericError.unknown.message,
    ),
  };
  for (final MapEntry(key: name, value: c) in failures.entries) {
    testWidgets("$name shows its banner and keeps the screen", (tester) async {
      final app = await _pump(tester, [ProfileReply.termsRequired, c.reply]);

      await app.tap("terms-accept");

      expect(app.path, AppPaths.termsAcceptance);
      expect(find.text(c.banner), findsOneWidget);
      expect(app.network.termsAccepts, hasLength(1));
    });
  }

  testWidgets("a refusal reads the profile again and follows it", (
    tester,
  ) async {
    final app = await _pump(tester, [
      ProfileReply.termsRequired,
      const ProfileReply(
        status: 403,
        body: '{"code": "permission_denied", "detail": "Not allowed."}',
      ),
      ProfileReply.disabled,
    ]);

    await app.tap("terms-accept");

    expect(app.path, AppPaths.accountUnavailable);
  });

  testWidgets("a refusal whose read still needs the terms keeps the screen "
      "and lets the player retry", (tester) async {
    final app = await _pump(tester, [
      ProfileReply.termsRequired,
      const ProfileReply(
        status: 403,
        body: '{"code": "permission_denied", "detail": "Not allowed."}',
      ),
      ProfileReply.termsRequired,
      ProfileReply.complete,
    ]);

    await app.tap("terms-accept");
    expect(app.path, AppPaths.termsAcceptance);
    expect(find.text(GenericError.unknown.message), findsOneWidget);

    await app.tap("terms-accept");
    expect(app.path, AppPaths.home);
  });
}
