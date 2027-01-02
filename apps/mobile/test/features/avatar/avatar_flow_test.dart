import "package:flutter_test/flutter_test.dart";
import "package:material_ui/material_ui.dart";
import "package:tailtag_mobile/app/entry/entry_controller.dart";
import "package:tailtag_mobile/app/entry/entry_stage.dart";
import "package:tailtag_mobile/app/router.dart";
import "package:tailtag_mobile/core/auth/auth_state.dart";
import "package:tailtag_mobile/core/fursuits/fursuit.dart";
import "package:tailtag_mobile/core/fursuits/photo_crop_math.dart";
import "package:tailtag_mobile/core/fursuits/photo_cropper.dart";
import "package:tailtag_mobile/core/fursuits/photo_source.dart";
import "package:tailtag_mobile/core/fursuits/photo_strings.dart";
import "package:tailtag_mobile/core/session/foreground_signal.dart";
import "package:tailtag_mobile/core/session/player_scope.dart";
import "package:tailtag_mobile/core/ui/generic_error.dart";
import "package:tailtag_mobile/core/ui/ui_strings.dart";
import "package:tailtag_mobile/core/ui/widgets/status_banner.dart";
import "package:tailtag_mobile/core/ui/widgets/tailtag_avatar.dart";
import "package:tailtag_mobile/core/ui/widgets/tailtag_button.dart";
import "package:tailtag_mobile/features/avatar/avatar_strings.dart";

import "../../support/app_test_support.dart";
import "../../support/auth_test_support.dart";

const _put = "PUT /api/profile/avatar/";
const _delete = "DELETE /api/profile/avatar/";
const _oldUrl = "https://media.test/old.jpg";
const _newUrl = "https://media.test/new.jpg";
const _photo = PickedPhoto(bytes: [0xFF, 0xD8, 0xFF, 0xD9], name: "me.jpg");
const _croppedPhoto = PickedPhoto(
  bytes: [0xFF, 0xD8, 0x01, 0x02, 0xFF, 0xD9],
  name: "me-cropped.jpg",
);
const _otherPhoto = PickedPhoto(bytes: [0xFF, 0xD8, 0x00, 0xD9], name: "b.jpg");

Finder _key(String key) => find.byKey(Key(key));

/// A completed profile in the server's response shape.
String _profile({
  String? avatarUrl,
  bool complete = true,
  String? availableAt,
}) => complete
    ? '{"handle": "finn_42", "display_name": "Finn", '
          '"avatar_url": ${avatarUrl == null ? "null" : '"$avatarUrl"'}, '
          '"onboarding_complete": true, "is_enabled": true, '
          '"handle_change_available_at": '
          '${availableAt == null ? "null" : '"$availableAt"'}, '
          '"terms_acceptance_required": false}'
    : '{"handle": null, "display_name": null, '
          '"avatar_url": ${avatarUrl == null ? "null" : '"$avatarUrl"'}, '
          '"onboarding_complete": false, "is_enabled": true, '
          '"handle_change_available_at": null, '
          '"terms_acceptance_required": true}';

/// Whether a multipart [body] carries [photo] as its file. Each request has
/// its own boundary, so the bodies differ.
bool _carries(List<int> body, PickedPhoto photo) {
  final text = String.fromCharCodes(body);
  return text.contains('filename="${photo.name}"') &&
      text.contains(String.fromCharCodes(photo.bytes));
}

/// The location of the top screen. A pushed screen does not change the
/// router's base location, so this reads the last match.
String _top(AppHarness app) => app.container
    .read(routerProvider)
    .routerDelegate
    .currentConfiguration
    .last
    .matchedLocation;

bool _enabled(WidgetTester tester, String key) =>
    tester.widget<TailTagButton>(_key(key)).onPressed != null;

/// The image address of the avatar in the account menu button.
String? _menuAvatar(WidgetTester tester) => tester
    .widget<TailTagAvatar>(
      find.descendant(
        of: _key("account-menu"),
        matching: find.byType(TailTagAvatar),
      ),
    )
    .imageUrl;

/// The image address of the large avatar on the avatar screen.
String? _screenAvatar(WidgetTester tester) =>
    tester.widget<TailTagAvatar>(_key("avatar-current")).imageUrl;

/// The signed-in app on the home, or on the picker with [onPicker], with
/// a completed profile that has [avatarUrl].
Future<AppHarness> _signedIn(
  WidgetTester tester, {
  bool onPicker = false,
  String? avatarUrl,
  String? availableAt,
  FakePhotoSource? photos,
  FakePhotoCropper? cropper,
  FakeAuthSession? session,
}) async {
  tester.view.physicalSize = const Size(1200, 3000);
  addTearDown(tester.view.resetPhysicalSize);
  final network = ScriptedNetwork(
    [200],
    [
      ProfileReply(
        body: _profile(avatarUrl: avatarUrl, availableAt: availableAt),
      ),
    ],
  );
  if (onPicker) {
    network.enqueueSelection(ConventionReply.selection(null));
  }
  final app = await pumpApp(
    tester,
    session: session ?? FakeAuthSession(initial: const AuthSignedIn()),
    network: network,
    photoSource: photos,
    photoCropper: cropper,
  );
  if (onPicker) {
    await app.tap("convention-choose");
  }
  expect(app.path, onPicker ? AppPaths.conventionPicker : AppPaths.home);
  return app;
}

/// Opens the avatar screen from the account sheet.
Future<void> _openAvatarScreen(AppHarness app) async {
  await app.tap("account-menu");
  await app.tap("entry-profile-photo");
  expect(_top(app), AppPaths.profilePhoto);
}

/// Picks a photo from the library through the shared photo sheet.
Future<void> _choose(AppHarness app) async {
  await app.tap("avatar-choose");
  await app.tap("photo-choose");
}

/// Leaves the avatar screen.
Future<void> _back(AppHarness app) async {
  await app.tester.pageBack();
  await app.settle();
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
        label: "a failed identity read",
        network: ScriptedNetwork([500]),
        path: AppPaths.identityFailed,
      ),
    ];
    for (final c in hidden) {
      testWidgets("${c.label} hides Profile photo", (tester) async {
        final app = await pumpApp(
          tester,
          session: FakeAuthSession(initial: const AuthSignedIn()),
          network: c.network,
        );
        expect(app.path, c.path);

        await app.tap("account-menu");

        expect(_key("entry-sign-out"), findsOneWidget);
        expect(_key("entry-profile-photo"), findsNothing);
      });
    }
  });

  group("change", () {
    for (final onPicker in [false, true]) {
      testWidgets("on the ${onPicker ? "picker" : "home"}, a picked photo "
          "uploads with a preview, and the account menu shows the new "
          "avatar", (tester) async {
        final photos = FakePhotoSource()..results.add(_photo);
        final app = await _signedIn(
          tester,
          onPicker: onPicker,
          avatarUrl: _oldUrl,
          photos: photos,
        );
        app.network.enqueueAvatar(ConventionReply.stalled);
        await _openAvatarScreen(app);

        await _choose(app);

        // The upload starts at once, with the library and the suit limits.
        expect(photos.calls, [PhotoOrigin.library]);
        expect(app.network.avatarRequests.single.request, _put);
        final body = String.fromCharCodes(
          app.network.avatarRequests.single.body,
        );
        expect(body, contains('name="avatar"; filename="me.jpg"'));
        // The picked photo shows from memory with a spinner, and every
        // control is off (AC11, AC12).
        expect(_key("avatar-preview"), findsOneWidget);
        expect(_key("avatar-uploading"), findsOneWidget);
        expect(_enabled(tester, "avatar-choose"), isFalse);
        expect(_enabled(tester, "avatar-remove"), isFalse);
        // Back waits for the upload, so its result reaches the menu.
        await tester.pageBack();
        await app.settle();
        expect(_top(app), AppPaths.profilePhoto);

        app.network.releaseAvatar(
          0,
          ConventionReply(body: _profile(avatarUrl: _newUrl)),
        );
        await app.settle();

        expect(_key("avatar-uploading"), findsNothing);
        expect(_screenAvatar(tester), _newUrl);
        expect(find.text(AvatarStrings.photoSaved), findsOneWidget);
        await _back(app);
        // AC13 and AC29: the menu shows the new avatar with no restart.
        expect(_menuAvatar(tester), _newUrl);
        await app.tap("account-menu");
        final identity = tester.widget<TailTagAvatar>(
          find.descendant(
            of: _key("account-sheet-identity"),
            matching: find.byType(TailTagAvatar),
          ),
        );
        expect(identity.imageUrl, _newUrl);
      });
    }

    testWidgets("a home reload that started before the change cannot bring "
        "back the old avatar", (tester) async {
      final photos = FakePhotoSource()..results.add(_photo);
      final app = await _signedIn(tester, avatarUrl: _oldUrl, photos: photos);
      app.network
        ..enqueueAvatar(ConventionReply.stalled)
        ..enqueueProfile(ProfileReply.stalled);
      await _openAvatarScreen(app);
      await _choose(app);

      // Back from the device picker can fire the foreground reload.
      app.container.read(foregroundSignalProvider.notifier).fire();
      await app.settle();
      app.network.releaseAvatar(
        0,
        ConventionReply(body: _profile(avatarUrl: _newUrl)),
      );
      await app.settle();
      app.network.releaseProfile(
        0,
        ProfileReply(body: _profile(avatarUrl: _oldUrl)),
      );
      await app.settle();

      final stage = app.container.read(entryControllerProvider);
      expect(stage, isA<EntryConventionHome>());
      expect((stage as EntryConventionHome).refreshing, isFalse);
      await _back(app);
      expect(_menuAvatar(tester), _newUrl);
    });

    testWidgets("a refused camera shows the suit photo message and sends "
        "nothing", (tester) async {
      final photos = FakePhotoSource()
        ..results.add(const PhotoAccessDenied(PhotoOrigin.camera));
      final app = await _signedIn(tester, photos: photos);
      await _openAvatarScreen(app);

      await app.tap("avatar-choose");
      await app.tap("photo-take");

      expect(find.text(PhotoStrings.cameraDenied), findsOneWidget);
      expect(app.network.avatarRequests, isEmpty);
    });
  });

  group("removal", () {
    testWidgets("Remove asks first, Cancel sends nothing, and a confirmed "
        "removal shows the placeholder", (tester) async {
      const lockedUntil = "2027-01-17T12:00:00Z";
      final app = await _signedIn(
        tester,
        avatarUrl: _oldUrl,
        availableAt: lockedUntil,
      );
      await _openAvatarScreen(app);
      expect(_screenAvatar(tester), _oldUrl);

      await app.tap("avatar-remove");
      expect(find.text(AvatarStrings.removeTitle), findsOneWidget);
      await app.tap("avatar-remove-cancel");

      expect(app.network.avatarRequests, isEmpty);
      expect(_screenAvatar(tester), _oldUrl);

      app.network.enqueueAvatar(const ConventionReply(status: 204, body: ""));
      await app.tap("avatar-remove");
      await app.tap("avatar-remove-confirm");

      expect(app.network.avatarRequests.single.request, _delete);
      expect(_screenAvatar(tester), isNull);
      expect(_key("avatar-remove"), findsNothing);
      expect(find.text(AvatarStrings.photoRemoved), findsOneWidget);
      await _back(app);
      expect(_menuAvatar(tester), isNull);
      final stage =
          app.container.read(entryControllerProvider) as EntryConventionHome;
      expect(
        stage.profile?.handleChangeAvailableAt,
        DateTime.parse(lockedUntil),
      );
    });
  });

  group("errors", () {
    final cases = <({String label, ConventionReply reply, Finder shows})>[
      (
        label: "400 with the server message",
        reply: const ConventionReply(
          status: 400,
          body: '{"avatar": ["The avatar file is too large."]}',
        ),
        shows: find.text(
          "The avatar file is too large. ${AvatarStrings.chooseAnother}",
        ),
      ),
      (
        label: "400 with no message",
        reply: const ConventionReply(status: 400, body: '{"detail": "x"}'),
        shows: find.text(AvatarStrings.photoRejected),
      ),
      (
        label: "403",
        reply: const ConventionReply(status: 403, body: '{"detail": "x"}'),
        shows: find.text(AvatarStrings.profileDisabled),
      ),
      (
        label: "500",
        reply: const ConventionReply(status: 500),
        shows: find.text(GenericError.unknown.message),
      ),
      (
        label: "429",
        reply: const ConventionReply(status: 429),
        shows: find.text(GenericError.unknown.message),
      ),
      (
        label: "a broken connection",
        reply: ConventionReply.brokenConnection,
        shows: find.text(GenericError.noConnection.message),
      ),
    ];
    for (final c in cases) {
      testWidgets("${c.label} shows its message and keeps the profile", (
        tester,
      ) async {
        final photos = FakePhotoSource()..results.add(_photo);
        final app = await _signedIn(tester, avatarUrl: _oldUrl, photos: photos);
        app.network.enqueueAvatar(c.reply);
        await _openAvatarScreen(app);

        await _choose(app);

        expect(c.shows, findsOneWidget);
        final retry = c.reply.fails || c.reply.status >= 429;
        expect(
          find.text(UiStrings.tryAgain),
          retry ? findsOneWidget : findsNothing,
        );
        expect(_screenAvatar(tester), _oldUrl);
        expect(_enabled(tester, "avatar-choose"), isTrue);
        await _back(app);
        expect(_menuAvatar(tester), _oldUrl);
      });
    }

    for (final sessionEnds in [true, false]) {
      testWidgets("401 rechecks the session: "
          "${sessionEnds ? "an ended session signs out" : "an active one "
                    "explains the access problem"}", (tester) async {
        final session = FakeAuthSession(
          initial: const AuthSignedIn(),
          sessionEndsOnRecheck: sessionEnds,
        );
        final photos = FakePhotoSource()..results.add(_photo);
        final app = await _signedIn(tester, photos: photos, session: session);
        app.network.enqueueAvatar(
          const ConventionReply(status: 401, body: '{"detail": "x"}'),
        );
        await _openAvatarScreen(app);

        await _choose(app);

        expect(session.recheckCalls, 1);
        if (sessionEnds) {
          expect(app.path, AppPaths.access);
        } else {
          expect(_top(app), AppPaths.profilePhoto);
          expect(find.text(AvatarStrings.apiAccess), findsOneWidget);
        }
      });
    }

    testWidgets("a cancelled upload shows no error", (tester) async {
      final photos = FakePhotoSource()..results.add(_photo);
      final app = await _signedIn(tester, photos: photos);
      app.network.enqueueAvatar(ConventionReply.stalled);
      await _openAvatarScreen(app);
      await _choose(app);

      // Closing the player scope cancels every request that it started.
      app.container.read(playerScopeProvider.notifier).advance();
      await app.settle();

      expect(app.network.avatarAborts, 1);
      expect(_key("avatar-banner"), findsNothing);
      expect(_key("avatar-photo-message"), findsNothing);
      expect(_enabled(tester, "avatar-choose"), isTrue);
    });

    testWidgets("confirming a profile crop uploads only the cropped photo and "
        "canceling or failing keeps the current avatar", (tester) async {
      final photos = FakePhotoSource()
        ..results.addAll([_photo, _photo, _photo]);
      final cropper = FakePhotoCropper()
        ..outcomes.addAll([
          const PhotoCropCancelled(),
          const PhotoCropFailed(),
          const PhotoCropped(_croppedPhoto),
        ]);
      final app = await _signedIn(
        tester,
        avatarUrl: _oldUrl,
        photos: photos,
        cropper: cropper,
      );
      app.network.enqueueAvatar(
        ConventionReply(body: _profile(avatarUrl: _newUrl)),
      );
      await _openAvatarScreen(app);

      // Cancel: uploads nothing and keeps the current avatar.
      await _choose(app);
      expect(app.network.avatarRequests, isEmpty);
      expect(_screenAvatar(tester), _oldUrl);
      expect(_key("avatar-photo-message"), findsNothing);

      // Crop failure: shows the standard pick-failed message and uploads
      // nothing.
      await _choose(app);
      expect(app.network.avatarRequests, isEmpty);
      expect(find.text(PhotoStrings.pickFailed), findsOneWidget);
      expect(_screenAvatar(tester), _oldUrl);

      // Confirm: uploads the cropped bytes, not the raw picked bytes.
      await _choose(app);
      expect(cropper.calls, hasLength(3));
      expect(
        cropper.calls.every((call) => call.shape == PhotoCropShape.circle),
        isTrue,
      );
      final uploaded = app.network.avatarRequests.single;
      expect(uploaded.request, _put);
      expect(_carries(uploaded.body, _croppedPhoto), isTrue);
      expect(_carries(uploaded.body, _photo), isFalse);
      expect(_screenAvatar(tester), _newUrl);
    });
  });

  group("onboarding", () {
    /// The signed-in app on the empty onboarding form. [then] answers the
    /// later profile requests.
    Future<AppHarness> onForm(
      WidgetTester tester, {
      FakePhotoSource? photos,
      FakePhotoCropper? cropper,
      List<ProfileReply> then = const [],
    }) async {
      tester.view.physicalSize = const Size(1200, 3000);
      addTearDown(tester.view.resetPhysicalSize);
      final app = await pumpApp(
        tester,
        session: FakeAuthSession(initial: const AuthSignedIn()),
        network: ScriptedNetwork([200], [ProfileReply.incomplete, ...then]),
        photoSource: photos,
        photoCropper: cropper,
      );
      expect(app.path, AppPaths.onboarding);
      await app.tap("onboarding-terms");
      return app;
    }

    Future<void> submit(AppHarness app) async {
      await app.tester.enterText(_key("onboarding-handle"), "finn_42");
      await app.tester.enterText(_key("onboarding-display-name"), "Finn");
      await app.tap("onboarding-continue");
    }

    testWidgets("the optional control sits above the handle, and Continue "
        "without a photo sends no avatar request", (tester) async {
      final app = await onForm(tester);

      expect(
        tester.getTopLeft(_key("avatar-choose")).dy,
        lessThan(tester.getTopLeft(_key("onboarding-handle")).dy),
      );
      expect(find.text(AvatarStrings.addPhoto), findsOneWidget);
      await submit(app);

      expect(app.network.profilePuts, hasLength(1));
      expect(app.network.avatarRequests, isEmpty);
      expect(app.path, AppPaths.home);
      expect(_menuAvatar(tester), isNull);
    });

    testWidgets("a picked photo uploads at once, and Continue waits for it", (
      tester,
    ) async {
      final photos = FakePhotoSource()..results.add(_photo);
      final app = await onForm(
        tester,
        photos: photos,
        then: [ProfileReply(body: _profile(avatarUrl: _newUrl))],
      );
      app.network.enqueueAvatar(ConventionReply.stalled);

      await _choose(app);

      expect(app.network.avatarRequests.single.request, _put);
      expect(_key("avatar-uploading"), findsOneWidget);
      expect(_enabled(tester, "onboarding-continue"), isFalse);

      app.network.releaseAvatar(
        0,
        ConventionReply(body: _profile(avatarUrl: _newUrl, complete: false)),
      );
      await app.settle();

      expect(_key("avatar-uploading"), findsNothing);
      expect(_key("avatar-preview"), findsOneWidget);
      expect(find.text(AvatarStrings.changePhoto), findsOneWidget);
      expect(_enabled(tester, "onboarding-continue"), isTrue);
      await submit(app);
      expect(app.path, AppPaths.home);
      expect(_menuAvatar(tester), _newUrl);
    });

    testWidgets("after a failed upload the player can retry the same photo, "
        "pick another one, or continue", (tester) async {
      final photos = FakePhotoSource()..results.addAll([_photo, _otherPhoto]);
      final app = await onForm(
        tester,
        photos: photos,
        then: [ProfileReply.stalled],
      );
      app.network
        ..enqueueAvatar(const ConventionReply(status: 503))
        ..enqueueAvatar(const ConventionReply(status: 503))
        ..enqueueAvatar(const ConventionReply(status: 503));

      await _choose(app);

      expect(find.text(GenericError.unknown.message), findsOneWidget);
      expect(_enabled(tester, "avatar-choose"), isTrue);
      expect(_enabled(tester, "onboarding-continue"), isTrue);

      await app.tester.tap(find.text(UiStrings.tryAgain));
      await app.settle();
      await _choose(app);

      final bodies = app.network.avatarRequests.map((r) => r.body).toList();
      expect(bodies, hasLength(3));
      // Try again sends the same photo again (AC22).
      expect(_carries(bodies[0], _photo), isTrue);
      expect(_carries(bodies[1], _photo), isTrue);
      expect(_carries(bodies[2], _otherPhoto), isTrue);
      await submit(app);
      // Try again is off while the form saves.
      expect(
        tester.widget<StatusBanner>(_key("avatar-banner")).onAction,
        isNull,
      );
      app.network.releaseProfile(0, ProfileReply(body: _profile()));
      await app.settle();
      expect(app.path, AppPaths.home);
    });

    testWidgets("onboarding uses the circle crop frame, uploads cropped bytes "
        "on confirm, and uploads nothing on cancel", (tester) async {
      final photos = FakePhotoSource()..results.addAll([_photo, _photo]);
      final cropper = FakePhotoCropper()
        ..outcomes.addAll([
          const PhotoCropCancelled(),
          const PhotoCropped(_croppedPhoto),
        ]);
      final app = await onForm(tester, photos: photos, cropper: cropper);
      app.network.enqueueAvatar(
        ConventionReply(body: _profile(avatarUrl: _newUrl, complete: false)),
      );

      // Cancel keeps no photo and sends no request.
      await _choose(app);
      expect(app.network.avatarRequests, isEmpty);
      expect(find.text(AvatarStrings.addPhoto), findsOneWidget);

      // Confirm sends only the cropped bytes.
      await _choose(app);
      expect(cropper.calls.map((call) => call.shape), [
        PhotoCropShape.circle,
        PhotoCropShape.circle,
      ]);
      final uploaded = app.network.avatarRequests.single;
      expect(uploaded.request, _put);
      expect(_carries(uploaded.body, _croppedPhoto), isTrue);
      expect(_carries(uploaded.body, _photo), isFalse);
      expect(find.text(AvatarStrings.changePhoto), findsOneWidget);
    });
  });
}
