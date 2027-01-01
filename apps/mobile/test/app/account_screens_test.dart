import "package:flutter/services.dart";
import "package:flutter_test/flutter_test.dart";
import "package:material_ui/material_ui.dart";
import "package:tailtag_mobile/app/entry/entry_screens.dart";
import "package:tailtag_mobile/app/router.dart";
import "package:tailtag_mobile/core/auth/auth_state.dart";
import "package:tailtag_mobile/core/auth/passkey.dart";
import "package:tailtag_mobile/core/ui/widgets/focus_ring.dart";
import "package:tailtag_mobile/core/ui/widgets/grouped_list_card.dart";
import "package:tailtag_mobile/core/ui/widgets/section_header.dart";
import "package:tailtag_mobile/features/account_deletion/account_deletion_strings.dart";
import "package:tailtag_mobile/features/passkeys/passkey_strings.dart";
import "package:tailtag_mobile/features/sign_in_methods/sign_in_methods_strings.dart";

import "../support/app_test_support.dart";
import "../support/auth_test_support.dart";

// The account sheet and the look of the signed-in account screens (#641).

Finder _key(String key) => find.byKey(Key(key));

const _reportCode = "AB12-CD34";

const List<String> _headings = [
  EntryStrings.accountGroup,
  EntryStrings.aboutGroup,
];

/// The items of the sheet, from top to bottom.
List<String> _sheetItems(WidgetTester tester) {
  final rows = find.descendant(
    of: find.byType(BottomSheet),
    matching: find.byType(ListTile),
  );
  return [
    for (final element in rows.evaluate())
      (element.widget.key! as ValueKey<String>).value,
  ];
}

Future<AppHarness> _signedIn(WidgetTester tester, {ScriptedNetwork? network}) =>
    pumpApp(
      tester,
      session: FakeAuthSession(initial: const AuthSignedIn())
        ..passkeys.addAll([
          PasskeyInfo(
            id: "pk_1",
            name: "iCloud Keychain",
            createdAt: DateTime(2026, 11),
          ),
          PasskeyInfo(
            id: "pk_2",
            name: "Google Password Manager",
            createdAt: DateTime(2026, 11, 2),
          ),
        ]),
      network: network ?? ScriptedNetwork(const [200], [ProfileReply.complete]),
      reportCode: _reportCode,
    );

void _usePhone(WidgetTester tester, Size size) {
  tester.view
    ..devicePixelRatio = 1
    ..physicalSize = size;
  addTearDown(tester.view.reset);
}

void main() {
  group("the account sheet shows only the items of its stage", () {
    const always = [
      "entry-sign-in-methods",
      "entry-privacy-policy",
      "entry-report-code",
    ];
    const last = ["entry-sign-out", "entry-delete-account"];
    // Debug builds, such as this test, also show the Clerk proof item.
    const ready = [
      "account-sheet-identity",
      "entry-profile-photo",
      ...always,
      "entry-auth-proof",
      ...last,
    ];
    final stages =
        <
          ({
            String label,
            ScriptedNetwork Function() network,
            String path,
            String? open,
            List<String> items,
          })
        >[
          (
            label: "before profile setup",
            network: () => ScriptedNetwork([200], [ProfileReply.incomplete]),
            path: AppPaths.onboarding,
            open: null,
            items: [...always, ...last],
          ),
          (
            label: "a disabled profile",
            network: () => ScriptedNetwork([200], [ProfileReply.disabled]),
            path: AppPaths.accountUnavailable,
            open: null,
            items: [...always, ...last],
          ),
          (
            label: "recovery",
            network: () => ScriptedNetwork([500]),
            path: AppPaths.identityFailed,
            open: null,
            items: [...always, ...last],
          ),
          (
            label: "the picker",
            network: () => ScriptedNetwork.withConventions(
              [200],
              [ProfileReply.complete],
              selections: [ConventionReply.selection(null)],
            ),
            path: AppPaths.conventionPicker,
            open: "convention-choose",
            items: ready,
          ),
          (
            label: "the home with no convention",
            network: () => ScriptedNetwork.withConventions(
              [200],
              [ProfileReply.complete],
              selections: [ConventionReply.selection(null)],
            ),
            path: AppPaths.home,
            open: null,
            items: ready,
          ),
          (
            label: "the home",
            network: () => ScriptedNetwork([200], [ProfileReply.complete]),
            path: AppPaths.home,
            open: null,
            items: ready,
          ),
        ];
    for (final stage in stages) {
      testWidgets(stage.label, (tester) async {
        final app = await _signedIn(tester, network: stage.network());
        if (stage.open case final key?) {
          await app.tap(key);
        }
        expect(app.path, stage.path);

        await app.tap("account-menu");

        expect(_sheetItems(tester), stage.items);
        for (final heading in _headings) {
          expect(find.text(heading), findsOneWidget);
        }
        expect(find.text("Preferences"), findsNothing);
      });
    }
  });

  testWidgets("the screen reader reads the group labels as headers and the "
      "player row as one edit button", (tester) async {
    final semantics = tester.ensureSemantics();
    final app = await _signedIn(tester);

    await app.tap("account-menu");

    for (final heading in _headings) {
      expect(
        tester.getSemantics(find.text(heading)),
        isSemantics(isHeader: true, label: heading),
      );
    }
    expect(
      tester.getSemantics(_key("account-sheet-identity")),
      isSemantics(
        label: "Finn\n@finn_42\nEdit profile",
        isButton: true,
        hasTapAction: true,
      ),
    );
    semantics.dispose();
  });

  testWidgets("keyboard focus shows the ring on the player row, and Enter "
      "opens Edit profile", (tester) async {
    final app = await _signedIn(tester);
    await app.tap("account-menu");
    bool ringShows() =>
        tester
                .widget<DecoratedBox>(
                  find
                      .descendant(
                        of: find.ancestor(
                          of: _key("account-sheet-identity"),
                          matching: find.byType(FocusRing),
                        ),
                        matching: find.byType(DecoratedBox),
                      )
                      .first,
                )
                .decoration
            is ShapeDecoration;
    expect(ringShows(), isFalse);

    for (var i = 0; i < 10 && !ringShows(); i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
    }
    expect(ringShows(), isTrue);

    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await app.settle();
    expect(_key("edit-profile-photo"), findsOneWidget);
  });

  testWidgets("the passkeys sit in one grouped card, each with its own remove "
      "action", (tester) async {
    final semantics = tester.ensureSemantics();
    final app = await _signedIn(tester);
    await _openPasskeys(app);

    final card = find.byType(GroupedListCard);
    expect(card, findsOneWidget);
    for (final name in ["iCloud Keychain", "Google Password Manager"]) {
      expect(
        find.descendant(
          of: card,
          matching: find.byTooltip(PasskeyStrings.removeLabel(name)),
        ),
        findsOneWidget,
      );
    }
    _expectHeader(tester, PasskeyStrings.listHeading);
    // The title, each passkey, and each remove action are separate stops.
    final spoken = [
      for (final node in tester.semantics.simulatedAccessibilityTraversal())
        if (node.getSemanticsData() case final data)
          if (data.label.isEmpty) data.tooltip else data.label,
    ];
    expect(spoken.skipWhile((text) => text != PasskeyStrings.listHeading), [
      PasskeyStrings.listHeading,
      "iCloud Keychain\nAdded Nov 1, 2026. Not used yet.",
      PasskeyStrings.removeLabel("iCloud Keychain"),
      "Google Password Manager\nAdded Nov 2, 2026. Not used yet.",
      PasskeyStrings.removeLabel("Google Password Manager"),
    ]);
    semantics.dispose();
  });

  testWidgets("the group titles of the sign-in methods and the deletion are "
      "section headers", (tester) async {
    _usePhone(tester, const Size(800, 1600));
    final semantics = tester.ensureSemantics();
    final app = await _signedIn(tester);
    await app.tap("account-menu");
    await app.tap("entry-sign-in-methods");
    for (final title in [
      SignInMethodsStrings.emailHeading,
      SignInMethodsStrings.googleHeading,
      SignInMethodsStrings.appleHeading,
      SignInMethodsStrings.passkeyHeading,
    ]) {
      _expectHeader(tester, title);
    }
    app.network.enqueue(200);
    await app.tap("sign-in-methods-close");

    await app.tap("account-menu");
    await app.tap("entry-delete-account");
    _expectHeader(tester, AccountDeletionStrings.deletesHeading);
    semantics.dispose();
  });

  group("on a 375 x 667 screen at 200% text, the accessibility rules pass", () {
    final screens = <String, Future<void> Function(AppHarness)>{
      "account sheet": (app) => app.tap("account-menu"),
      "edit profile": (app) async {
        await app.tap("account-menu");
        await app.tap("entry-edit-profile");
      },
      "passkeys": _openPasskeys,
      "sign-in methods": (app) async {
        await app.tap("account-menu");
        await app.tap("entry-sign-in-methods");
      },
      "account deletion": (app) async {
        await app.tap("account-menu");
        await app.tap("entry-delete-account");
      },
    };
    for (final MapEntry(key: label, value: open) in screens.entries) {
      for (final brightness in Brightness.values) {
        testWidgets("$label, ${brightness.name}", (tester) async {
          _usePhone(tester, const Size(375, 667));
          tester.platformDispatcher
            ..textScaleFactorTestValue = 2
            ..platformBrightnessTestValue = brightness;
          addTearDown(tester.platformDispatcher.clearAllTestValues);
          final semantics = tester.ensureSemantics();
          final app = await _signedIn(tester);

          await open(app);

          expect(tester.takeException(), isNull, reason: "no overflow");
          for (final guideline in [
            androidTapTargetGuideline,
            iOSTapTargetGuideline,
            labeledTapTargetGuideline,
            textContrastGuideline,
          ]) {
            await expectLater(tester, meetsGuideline(guideline));
          }
          semantics.dispose();
        });
      }
    }
  });
}

Future<void> _openPasskeys(AppHarness app) async {
  await app.tap("account-menu");
  await app.tap("entry-sign-in-methods");
  await app.tester.scrollUntilVisible(
    _key("sign-in-methods-passkeys"),
    200,
    scrollable: find.byType(Scrollable).first,
  );
  await app.tap("sign-in-methods-passkeys");
}

void _expectHeader(WidgetTester tester, String title) {
  final text = find.descendant(
    of: find.byType(SectionHeader),
    matching: find.text(title),
  );
  expect(tester.getSemantics(text), isSemantics(isHeader: true, label: title));
}
