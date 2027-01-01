import "package:flutter_test/flutter_test.dart";
import "package:material_ui/material_ui.dart";
import "package:tailtag_mobile/app/entry/entry_controller.dart";
import "package:tailtag_mobile/app/router.dart";
import "package:tailtag_mobile/core/auth/auth_state.dart";
import "package:tailtag_mobile/core/session/player_profile.dart";
import "package:tailtag_mobile/core/session/player_scope.dart";
import "package:tailtag_mobile/core/session/profile_field_strings.dart";
import "package:tailtag_mobile/core/ui/generic_error.dart";
import "package:tailtag_mobile/core/ui/ui_strings.dart";
import "package:tailtag_mobile/core/ui/widgets/status_banner.dart";
import "package:tailtag_mobile/core/ui/widgets/tailtag_avatar.dart";
import "package:tailtag_mobile/core/ui/widgets/tailtag_button.dart";
import "package:tailtag_mobile/core/ui/widgets/tailtag_text_field.dart";
import "package:tailtag_mobile/features/profile/edit_profile_strings.dart";

import "../../support/app_test_support.dart";
import "../../support/auth_test_support.dart";

Finder _key(String key) => find.byKey(Key(key));

String _profile({
  String handle = "finn_42",
  String displayName = "Finn",
  String? availableAt,
}) =>
    '{"handle": "$handle", "display_name": "$displayName", '
    '"avatar_url": null, "onboarding_complete": true, "is_enabled": true, '
    '"handle_change_available_at": '
    '${availableAt == null ? "null" : '"$availableAt"'}, '
    '"terms_acceptance_required": false}';

String _top(AppHarness app) => app.container
    .read(routerProvider)
    .routerDelegate
    .currentConfiguration
    .last
    .matchedLocation;

bool _buttonEnabled(WidgetTester tester, String key) =>
    tester.widget<TailTagButton>(_key(key)).onPressed != null;

Future<AppHarness> _signedIn(
  WidgetTester tester, {
  bool onPicker = false,
  String? profileBody,
  FakeAuthSession? session,
}) async {
  tester.view.physicalSize = const Size(1200, 3000);
  addTearDown(tester.view.resetPhysicalSize);
  final network = ScriptedNetwork(
    [200],
    [ProfileReply(body: profileBody ?? _profile())],
  );
  if (onPicker) {
    network.enqueueSelection(ConventionReply.selection(null));
  }
  final app = await pumpApp(
    tester,
    session: session ?? FakeAuthSession(initial: const AuthSignedIn()),
    network: network,
  );
  if (onPicker) {
    await app.tap("convention-choose");
  }
  expect(app.path, onPicker ? AppPaths.conventionPicker : AppPaths.home);
  return app;
}

Future<void> _type(WidgetTester tester, String key, String value) async {
  await tester.enterText(_key(key), value);
  await tester.pump();
}

Future<void> _openEditProfile(AppHarness app) async {
  await app.tap("account-menu");
  await app.tap("entry-edit-profile");
  expect(_top(app), AppPaths.editProfile);
}

void main() {
  group("account sheet", () {
    final hidden = <({String label, ScriptedNetwork network, String path})>[
      (
        label: "onboarding",
        network: ScriptedNetwork([200], [ProfileReply.incomplete]),
        path: AppPaths.onboarding,
      ),
      (
        label: "a disabled profile",
        network: ScriptedNetwork([200], [ProfileReply.disabled]),
        path: AppPaths.accountUnavailable,
      ),
      (
        label: "identity recovery",
        network: ScriptedNetwork([500]),
        path: AppPaths.identityFailed,
      ),
    ];

    for (final stage in hidden) {
      testWidgets("hides Edit profile in ${stage.label}", (tester) async {
        tester.view.physicalSize = const Size(1200, 3000);
        addTearDown(tester.view.resetPhysicalSize);
        final app = await pumpApp(
          tester,
          session: FakeAuthSession(initial: const AuthSignedIn()),
          network: stage.network,
        );
        expect(app.path, stage.path);

        await app.tap("account-menu");
        expect(_key("entry-edit-profile"), findsNothing);
      });
    }

    for (final onPicker in [false, true]) {
      testWidgets("the player row above Profile photo opens Edit profile on "
          "${onPicker ? "picker" : "home"}", (tester) async {
        final app = await _signedIn(tester, onPicker: onPicker);

        await app.tap("account-menu");
        final editRect = tester.getRect(_key("entry-edit-profile"));
        final photoRect = tester.getRect(_key("entry-profile-photo"));
        expect(editRect.top, lessThan(photoRect.top));
        expect(find.text(EditProfileStrings.editProfile), findsNothing);

        // The whole row opens the screen, not only the pencil.
        await tester.tap(find.text("@finn_42"));
        await app.settle();
        expect(_top(app), AppPaths.editProfile);
        expect(find.byType(NavigationBar), findsNothing);
      });
    }
  });

  group("Edit profile form", () {
    testWidgets("pre-fills values, gates Save, and discards unsaved edits", (
      tester,
    ) async {
      final app = await _signedIn(tester);
      await _openEditProfile(app);

      final handleField = tester.widget<TailTagTextField>(
        _key("edit-profile-handle"),
      );
      final nameField = tester.widget<TailTagTextField>(
        _key("edit-profile-display-name"),
      );
      expect(handleField.controller.text, "finn_42");
      expect(nameField.controller.text, "Finn");
      expect(find.text(ProfileFieldStrings.handleHelper), findsOneWidget);
      expect(_buttonEnabled(tester, "edit-profile-save"), isFalse);

      // Clearing display name disables Save and shows the shared empty error.
      await _type(tester, "edit-profile-display-name", "   ");
      expect(_buttonEnabled(tester, "edit-profile-save"), isFalse);
      expect(find.text(ProfileFieldStrings.displayNameEmpty), findsOneWidget);

      // Restoring the original value keeps Save disabled.
      await _type(tester, "edit-profile-display-name", "Finn");
      expect(_buttonEnabled(tester, "edit-profile-save"), isFalse);

      // Editing to a new value enables Save; Back discards with no dialog.
      await _type(tester, "edit-profile-display-name", "Unsaved");
      expect(_buttonEnabled(tester, "edit-profile-save"), isTrue);
      await tester.pageBack();
      await app.settle();

      expect(_top(app), AppPaths.home);
      expect(app.network.profilePatches, isEmpty);
    });

    testWidgets("shows the photo, the display name, and the handle in order, "
        "and Change photo keeps the typed text", (tester) async {
      final app = await _signedIn(tester);
      await _openEditProfile(app);
      final tops = [
        for (final key in [
          "edit-profile-photo",
          "edit-profile-change-photo",
          "edit-profile-display-name",
          "edit-profile-handle",
          "edit-profile-save",
        ])
          tester.getRect(_key(key)).top,
      ];
      expect(tops, [...tops]..sort());

      await _type(tester, "edit-profile-display-name", "Unsaved");
      await _type(tester, "edit-profile-handle", "unsaved_1");
      await app.tap("edit-profile-change-photo");
      expect(_top(app), AppPaths.profilePhoto);

      // A saved photo updates the profile under the form.
      const url = "https://media.tailtag.test/new.jpg";
      app.container
          .read(entryControllerProvider.notifier)
          .acceptProfileUpdate(
            app.container.read(playerScopeProvider),
            PlayerProfile(
              handle: "finn_42",
              displayName: "Finn",
              avatarUrl: Uri.parse(url),
              onboardingComplete: true,
              isEnabled: true,
            ),
          );
      await app.settle();
      await tester.pageBack();
      await app.settle();

      expect(_top(app), AppPaths.editProfile);
      expect(
        tester.widget<TailTagAvatar>(_key("edit-profile-photo")).imageUrl,
        url,
      );
      for (final (key, text) in [
        ("edit-profile-display-name", "Unsaved"),
        ("edit-profile-handle", "unsaved_1"),
      ]) {
        expect(
          tester.widget<TailTagTextField>(_key(key)).controller.text,
          text,
        );
      }
    });

    testWidgets(
      "saves only changed fields, updates menu, pops, and shows snackbar",
      (tester) async {
        final app = await _signedIn(tester);
        await _openEditProfile(app);

        final nextAvailable = DateTime.now()
            .toUtc()
            .add(const Duration(days: 30))
            .toIso8601String();
        app.network.enqueueProfile(
          ProfileReply(
            body: _profile(
              handle: "panther_9",
              displayName: "Panther",
              availableAt: nextAvailable,
            ),
          ),
        );

        await _type(tester, "edit-profile-handle", "panther_9");
        await _type(tester, "edit-profile-display-name", "Panther");
        await app.tap("edit-profile-save");

        expect(app.network.profilePatches, [
          {"handle": "panther_9", "display_name": "Panther"},
        ]);
        expect(_top(app), AppPaths.home);
        expect(find.text(EditProfileStrings.profileSaved), findsOneWidget);

        await app.tap("account-menu");
        expect(find.text("Panther"), findsOneWidget);
        expect(find.text("@panther_9"), findsOneWidget);
      },
    );

    testWidgets("blocks leaving while a save is running", (tester) async {
      final app = await _signedIn(tester);
      await _openEditProfile(app);

      app.network.enqueueProfile(ProfileReply.stalled);
      await _type(tester, "edit-profile-display-name", "Busy");
      await tester.tap(_key("edit-profile-save"));
      await tester.pump();

      await tester.binding.handlePopRoute();
      await tester.pump();
      expect(_top(app), AppPaths.editProfile);

      app.network.releaseProfile(
        0,
        ProfileReply(body: _profile(displayName: "Busy")),
      );
      await app.settle();
      expect(_top(app), AppPaths.home);
    });

    testWidgets(
      "locks handle during cooldown while keeping display name editable",
      (tester) async {
        final lockedUntil = DateTime.now().toUtc().add(
          const Duration(days: 15),
        );
        final app = await _signedIn(
          tester,
          profileBody: _profile(availableAt: lockedUntil.toIso8601String()),
        );
        await _openEditProfile(app);

        final handleField = tester.widget<TailTagTextField>(
          _key("edit-profile-handle"),
        );
        expect(handleField.enabled, isFalse);
        expect(
          find.textContaining("You can change your handle again on"),
          findsOneWidget,
        );

        app.network.enqueueProfile(
          ProfileReply(
            body: _profile(
              displayName: "New Display",
              availableAt: lockedUntil.toIso8601String(),
            ),
          ),
        );
        await _type(tester, "edit-profile-display-name", "New Display");
        await app.tap("edit-profile-save");

        expect(app.network.profilePatches, [
          {"display_name": "New Display"},
        ]);
        expect(_top(app), AppPaths.home);
        await app.tap("account-menu");
        expect(find.text("New Display"), findsOneWidget);
        expect(find.text("@finn_42"), findsOneWidget);
      },
    );
  });

  group("Edit profile errors", () {
    testWidgets(
      "shows server 400 taken-handle and cooldown errors and clears on edit",
      (tester) async {
        final app = await _signedIn(tester);
        await _openEditProfile(app);

        app.network.enqueueProfile(
          const ProfileReply(
            status: 400,
            body: '{"handle": ["This handle is already in use."]}',
          ),
        );
        await _type(tester, "edit-profile-handle", "taken_1");
        await app.tap("edit-profile-save");

        expect(_top(app), AppPaths.editProfile);
        expect(find.text("This handle is already in use."), findsOneWidget);

        // Editing clears the server error; cooldown error renders on handle.
        app.network.enqueueProfile(
          const ProfileReply(
            status: 400,
            body:
                '{"handle": '
                '["You can change your handle once every 30 days."]}',
          ),
        );
        await _type(tester, "edit-profile-handle", "another_1");
        await app.settle();
        expect(find.text("This handle is already in use."), findsNothing);

        await app.tap("edit-profile-save");
        expect(
          find.text("You can change your handle once every 30 days."),
          findsOneWidget,
        );
      },
    );

    testWidgets("shows disabled banner on 403", (tester) async {
      final app = await _signedIn(tester);
      await _openEditProfile(app);

      app.network.enqueueProfile(const ProfileReply(status: 403, body: "{}"));
      await _type(tester, "edit-profile-display-name", "Nope");
      await app.tap("edit-profile-save");

      expect(_top(app), AppPaths.editProfile);
      expect(find.text(EditProfileStrings.profileDisabled), findsOneWidget);
    });

    testWidgets("rechecks native session on 401 when session stays active", (
      tester,
    ) async {
      final session = FakeAuthSession(
        initial: const AuthSignedIn(),
        sessionEndsOnRecheck: false,
      );
      final app = await _signedIn(tester, session: session);
      await _openEditProfile(app);

      app.network.enqueueProfile(const ProfileReply(status: 401, body: "{}"));
      await _type(tester, "edit-profile-display-name", "Auth check");
      await app.tap("edit-profile-save");

      expect(session.recheckCalls, 1);
      expect(find.text(EditProfileStrings.apiAccess), findsOneWidget);
    });

    testWidgets("signs out on 401 when native session ended", (tester) async {
      final session = FakeAuthSession(initial: const AuthSignedIn());
      final app = await _signedIn(tester, session: session);
      await _openEditProfile(app);

      app.network.enqueueProfile(const ProfileReply(status: 401, body: "{}"));
      await _type(tester, "edit-profile-display-name", "Auth check");
      await app.tap("edit-profile-save");

      expect(session.recheckCalls, 1);
      expect(app.path, AppPaths.access);
    });

    testWidgets("shows retry banner on connection failure and resends PATCH", (
      tester,
    ) async {
      final app = await _signedIn(tester);
      await _openEditProfile(app);

      app.network
        ..enqueueProfile(ProfileReply.brokenConnection)
        ..enqueueProfile(ProfileReply(body: _profile(displayName: "Retried")));

      await _type(tester, "edit-profile-display-name", "Retried");
      await app.tap("edit-profile-save");

      expect(_top(app), AppPaths.editProfile);
      expect(_key("edit-profile-banner"), findsOneWidget);
      final banner = tester.widget<StatusBanner>(_key("edit-profile-banner"));
      expect(banner.message, GenericError.noConnection.message);
      expect(banner.actionLabel, UiStrings.tryAgain);

      await tester.tap(find.text(UiStrings.tryAgain));
      await app.settle();

      expect(app.network.profilePatches, [
        {"display_name": "Retried"},
        {"display_name": "Retried"},
      ]);
      expect(_top(app), AppPaths.home);
      expect(find.text(EditProfileStrings.profileSaved), findsOneWidget);
    });

    testWidgets(
      "editing a field after failure clears stale retry and saves new value",
      (tester) async {
        final app = await _signedIn(tester);
        await _openEditProfile(app);

        app.network
          ..enqueueProfile(ProfileReply.brokenConnection)
          ..enqueueProfile(ProfileReply(body: _profile(handle: "lynx_7")));

        await _type(tester, "edit-profile-handle", "panther_9");
        await app.tap("edit-profile-save");
        expect(_key("edit-profile-banner"), findsOneWidget);
        expect(find.text(UiStrings.tryAgain), findsOneWidget);

        await _type(tester, "edit-profile-handle", "lynx_7");
        expect(_key("edit-profile-banner"), findsNothing);
        expect(find.text(UiStrings.tryAgain), findsNothing);

        await app.tap("edit-profile-save");
        expect(app.network.profilePatches, [
          {"handle": "panther_9"},
          {"handle": "lynx_7"},
        ]);
        expect(_top(app), AppPaths.home);
      },
    );

    testWidgets(
      "profile refresh syncs untouched fields and preserves edited fields",
      (tester) async {
        final app = await _signedIn(tester);
        await _openEditProfile(app);

        await _type(tester, "edit-profile-handle", "lynx_7");

        // Another session changed display name; foreground refresh adopts it.
        final scope = app.container.read(playerScopeProvider);
        app.container
            .read(entryControllerProvider.notifier)
            .acceptProfileUpdate(
              scope,
              const PlayerProfile(
                handle: "finn_42",
                displayName: "Panther",
                onboardingComplete: true,
                isEnabled: true,
              ),
            );
        await app.settle();

        final handleField = tester.widget<TailTagTextField>(
          _key("edit-profile-handle"),
        );
        final nameField = tester.widget<TailTagTextField>(
          _key("edit-profile-display-name"),
        );
        expect(handleField.controller.text, "lynx_7");
        expect(nameField.controller.text, "Panther");

        app.network.enqueueProfile(
          ProfileReply(
            body: _profile(handle: "lynx_7", displayName: "Panther"),
          ),
        );
        await app.tap("edit-profile-save");

        expect(app.network.profilePatches, [
          {"handle": "lynx_7"},
        ]);
        expect(_top(app), AppPaths.home);
      },
    );

    testWidgets("unlocks handle automatically when cooldown expires", (
      tester,
    ) async {
      final app = await _signedIn(tester);
      await _openEditProfile(app);

      final scope = app.container.read(playerScopeProvider);
      final expiresSoon = DateTime.now().toUtc().add(
        const Duration(milliseconds: 400),
      );
      app.container
          .read(entryControllerProvider.notifier)
          .acceptProfileUpdate(
            scope,
            PlayerProfile(
              handle: "finn_42",
              displayName: "Finn",
              onboardingComplete: true,
              isEnabled: true,
              handleChangeAvailableAt: expiresSoon,
            ),
          );
      await tester.pump();

      expect(
        tester.widget<TailTagTextField>(_key("edit-profile-handle")).enabled,
        isFalse,
      );

      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 500)),
      );
      await tester.pump(const Duration(milliseconds: 600));

      expect(
        tester.widget<TailTagTextField>(_key("edit-profile-handle")).enabled,
        isTrue,
      );
      expect(find.text(ProfileFieldStrings.handleHelper), findsOneWidget);
    });
  });
}
