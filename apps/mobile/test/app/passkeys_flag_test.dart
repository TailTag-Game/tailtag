import "package:flutter_test/flutter_test.dart";
import "package:material_ui/material_ui.dart";
import "package:tailtag_mobile/app/entry/entry_controller.dart";
import "package:tailtag_mobile/app/router.dart";
import "package:tailtag_mobile/core/auth/auth_state.dart";
import "package:tailtag_mobile/core/auth/passkey.dart";

import "../support/app_test_support.dart";
import "../support/auth_test_support.dart";

// The server passkey flag (#548): the app reads it at start and on each
// return to the foreground, and any answer but a stored `true` hides every
// passkey entry point.

const _on = ConventionReply(
  body:
      '{"passkeys_enabled": true, "terms_required": false, '
      '"notifications_enabled": false}',
);

final Finder _button = find.byKey(const Key("access-passkey"));
final Finder _anyText = find.textContaining("asskey");
final Finder _manage = find.byKey(const Key("sign-in-methods-passkeys"));

Future<void> _foreground(AppHarness app) async {
  app.tester.binding
    ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
    ..handleAppLifecycleStateChanged(AppLifecycleState.hidden)
    ..handleAppLifecycleStateChanged(AppLifecycleState.paused)
    ..handleAppLifecycleStateChanged(AppLifecycleState.hidden)
    ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
    ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  await app.settle();
}

void main() {
  const offAnswers = {
    "stored false": ConventionReply(
      body:
          '{"passkeys_enabled": false, "terms_required": false, '
          '"notifications_enabled": false}',
    ),
    "server error": ConventionReply(status: 500),
    "missing value": ConventionReply(),
  };

  for (final MapEntry(key: name, value: off) in offAnswers.entries) {
    testWidgets("$name on a foreground read hides the passkey sign-in, and "
        "a later true shows it again", (tester) async {
      final network = ScriptedNetwork()..flags = _on;
      final app = await pumpApp(
        tester,
        session: FakeAuthSession(),
        network: network,
      );
      expect(network.flagReads, 1, reason: "The app reads the flag at start.");
      await app.tap("access-sign-in");
      expect(_button, findsOneWidget);
      expect(network.flagReads, 1);

      network.flags = off;
      await _foreground(app);

      expect(network.flagReads, 2);
      expect(_button, findsNothing);
      expect(_anyText, findsNothing);

      network.flags = _on;
      await _foreground(app);

      expect(_button, findsOneWidget);
    });
  }

  testWidgets("a slow earlier read cannot undo a newer off answer", (
    tester,
  ) async {
    final network = ScriptedNetwork()..flags = ConventionReply.stalled;
    final app = await pumpApp(
      tester,
      session: FakeAuthSession(),
      network: network,
    );
    network.flags = const ConventionReply(
      body:
          '{"passkeys_enabled": false, "terms_required": false, '
          '"notifications_enabled": false}',
    );
    await _foreground(app);
    expect(network.flagReads, 2);

    network.releaseFlags(0, _on);
    await app.settle();
    await app.tap("access-sign-in");

    expect(_button, findsNothing);
  });

  testWidgets("a device with no passkey support shows no button and no note, "
      "with the flag off or on", (tester) async {
    final session = FakeAuthSession()
      ..availability = PasskeyAvailability.unavailable;
    final network = ScriptedNetwork()
      ..flags = const ConventionReply(status: 500);
    final app = await pumpApp(tester, session: session, network: network);
    await app.tap("access-sign-in");
    expect(network.flagReads, 1);
    expect(_anyText, findsNothing);
    expect(_button, findsNothing);

    network.flags = _on;
    await _foreground(app);

    expect(network.flagReads, 2);
    expect(_anyText, findsNothing);
    expect(_button, findsNothing);
  });

  testWidgets("the passkey sign-in stays hidden until a read succeeds", (
    tester,
  ) async {
    final network = ScriptedNetwork()
      ..flags = const ConventionReply(status: 500);
    final app = await pumpApp(
      tester,
      session: FakeAuthSession(),
      network: network,
    );
    await app.tap("access-sign-in");
    expect(_button, findsNothing);

    network.flags = _on;
    await _foreground(app);

    expect(_button, findsOneWidget);
  });

  testWidgets("with the flag off, the sign-in methods show no passkey text and "
      "the passkey screen cannot open, but an open screen stays open", (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 5400);
    addTearDown(tester.view.resetPhysicalSize);
    final network = ScriptedNetwork.withConventions(
      [200],
      [ProfileReply.complete],
      selections: [ConventionReply.selection(null)],
    )..flags = _on;
    final app = await pumpApp(
      tester,
      session: FakeAuthSession(initial: const AuthSignedIn()),
      network: network,
    );
    expect(app.path, AppPaths.home);
    await app.tap("account-menu");
    await app.tap("entry-sign-in-methods");
    await app.tap("sign-in-methods-passkeys");
    expect(app.path, AppPaths.passkeys);

    network.flags = const ConventionReply(
      body:
          '{"passkeys_enabled": false, "terms_required": false, '
          '"notifications_enabled": false}',
    );
    await _foreground(app);
    expect(network.flagReads, 2);
    expect(app.path, AppPaths.passkeys);

    await app.tap("passkeys-close");
    expect(app.path, AppPaths.signInMethods);
    expect(_manage, findsNothing);
    expect(find.textContaining("asskey"), findsNothing);
    expect(find.byKey(const Key("sign-in-methods-add-email")), findsOneWidget);

    app.container.read(entryControllerProvider.notifier).openPasskeys();
    await app.settle();
    expect(app.path, AppPaths.signInMethods);
  });
}
