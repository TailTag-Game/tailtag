import "dart:async";
import "dart:convert";

import "package:flutter_test/flutter_test.dart";
import "package:material_ui/material_ui.dart";
import "package:tailtag_mobile/app/router.dart";
import "package:tailtag_mobile/core/auth/auth_state.dart";
import "package:tailtag_mobile/core/fursuits/fursuit.dart";
import "package:tailtag_mobile/core/fursuits/photo_crop_math.dart";
import "package:tailtag_mobile/core/fursuits/photo_cropper.dart";
import "package:tailtag_mobile/core/fursuits/photo_source.dart";
import "package:tailtag_mobile/core/fursuits/photo_strings.dart";
import "package:tailtag_mobile/core/session/foreground_signal.dart";
import "package:tailtag_mobile/features/fursuits/fursuit_strings.dart";
import "package:tailtag_mobile/features/fursuits/suits_controller.dart";
import "package:tailtag_mobile/features/reviews/review_strings.dart";

import "../../support/app_test_support.dart";
import "../../support/auth_test_support.dart";

const _list = "GET /api/fursuits/";
const _create = "POST /api/fursuits/";
const _activations = "GET /api/conventions/10/fursuit-activations/";
const _participation = "PUT /api/conventions/10/fursuit-activations/5/";
const _session = "PUT /api/conventions/10/fursuit-activations/5/catch-session/";
const _rename = "PATCH /api/fursuits/5/";
const _replacePhoto = "PUT /api/fursuits/5/photo/";

String _fursuit({
  int id = 5,
  String name = "Alpha",
  String bio = "",
  bool enabled = true,
  String mode = "manual",
}) =>
    '{"id": $id, "tailtag_id": "00000000-0000-4000-8000-00000000000$id", '
    '"name": "$name", "bio": ${jsonEncode(bio)}, '
    '"photo_url": "https://media.test/$id.jpg", '
    '"is_enabled": $enabled, "catch_approval_mode": "$mode"}';

const _summary = "GET /api/catches/incoming-requests/summary/";

String _sessionJson({
  required bool active,
  DateTime? started,
  DateTime? expires,
  DateTime? ended,
  String? reason,
}) {
  final start = started ?? DateTime.now().toUtc();
  final end = expires ?? start.add(const Duration(hours: 12));
  String time(DateTime? value) =>
      value == null ? "null" : '"${value.toUtc().toIso8601String()}"';
  return '{"fursuit_id": 5, "convention_id": 10, "is_active": $active, '
      '"started_at": ${time(start)}, "expires_at": ${time(end)}, '
      '"ended_at": ${time(ended)}, '
      '"end_reason": ${reason == null ? "null" : '"$reason"'}}';
}

String _activation({
  bool active = true,
  bool eligible = true,
  String? session,
}) =>
    '{"fursuit_id": 5, "convention_id": 10, "is_active": $active, '
    '"is_eligible": $eligible, "activated_at": "2026-11-14T10:00:00Z", '
    '"deactivated_at": null, "catch_session": ${session ?? "null"}}';

ConventionReply _rows(List<String> items) => ConventionReply.list(items);

const _photo = PickedPhoto(bytes: [0xFF, 0xD8, 0xFF, 0xD9], name: "suit.jpg");
const _croppedPhoto = PickedPhoto(
  bytes: [0xFF, 0xD8, 0x05, 0x06, 0xFF, 0xD9],
  name: "suit-cropped.jpg",
);

Finder _key(String key) => find.byKey(Key(key));

/// The location of the top screen. A pushed screen does not change the
/// router's base location, so this reads the last match.
String _top(AppHarness app) => app.container
    .read(routerProvider)
    .routerDelegate
    .currentConfiguration
    .last
    .matchedLocation;

/// The app on the suit list of "Test Con", with [network] answers queued.
Future<AppHarness> _openSuits(
  WidgetTester tester,
  ScriptedNetwork network, {
  PhotoSource? photoSource,
  PhotoCropper? photoCropper,
  FakeAuthSession? session,
}) async {
  tester.view.physicalSize = const Size(1200, 5400);
  addTearDown(tester.view.resetPhysicalSize);
  final app = await pumpApp(
    tester,
    session: session ?? FakeAuthSession(initial: const AuthSignedIn()),
    network: network,
    photoSource: photoSource,
    photoCropper: photoCropper,
  );
  expect(app.path, AppPaths.home);
  await app.tap("nav-suits");
  expect(_top(app), AppPaths.suits);
  return app;
}

/// The app on the suit screen of suit 5, which has [activation] rows.
/// [lists] suit list reads answer with the suit before the [later] ones.
Future<AppHarness> _openSuit(
  WidgetTester tester, {
  String fursuit = "",
  List<String> activation = const [],
  List<(String, ConventionReply)> later = const [],
  List<ConventionReply> summaries = const [],
  PhotoSource? photoSource,
  PhotoCropper? photoCropper,
  int lists = 4,
}) async {
  final suits = _rows([if (fursuit.isEmpty) _fursuit() else fursuit]);
  // The list reads on open, and the suit screen reads again on open. Later
  // reads find the same suits, with the activation rows in [later].
  final network = ScriptedNetwork([200])
    ..enqueueSuit(_activations, _rows(activation))
    ..enqueueSuit(_activations, _rows(activation));
  for (var i = 0; i < lists; i++) {
    network.enqueueSuit(_list, suits);
  }
  for (final (request, reply) in later) {
    network.enqueueSuit(request, reply);
  }
  for (final reply in summaries) {
    network.enqueueCatch(_summary, reply);
  }
  final app = await _openSuits(
    tester,
    network,
    photoSource: photoSource,
    photoCropper: photoCropper,
  );
  await app.tap("suit-row-5");
  expect(_top(app), AppPaths.suit(5));
  return app;
}

int _count(AppHarness app, String request) =>
    app.network.suitRequests.where((item) => item.request == request).length;

/// The scroll position of the suit screen list.
ScrollPosition _detailScroll(WidgetTester tester) => tester
    .state<ScrollableState>(
      find
          .descendant(
            of: _key("suit-detail"),
            matching: find.byType(Scrollable),
          )
          .first,
    )
    .position;

bool _switchValue(WidgetTester tester, String key) =>
    tester.widget<SwitchListTile>(_key(key)).value;

bool _switchEnabled(WidgetTester tester, String key) =>
    tester.widget<SwitchListTile>(_key(key)).onChanged != null;

void main() {
  group("register", () {
    testWidgets("an empty list offers registration, and a save sends the "
        "name and the photo, then opens the new suit", (tester) async {
      final photos = FakePhotoSource()..results.add(_photo);
      final network = ScriptedNetwork([200])
        ..enqueueSuit(_list, _rows(const []))
        ..enqueueSuit(_create, ConventionReply(status: 201, body: _fursuit()))
        // The suit screen's read waits, so the test sees the screen before
        // the server state arrives.
        ..enqueueSuit(_list, ConventionReply.stalled);
      final app = await _openSuits(tester, network, photoSource: photos);
      expect(_key("suits-empty"), findsOneWidget);

      await app.tap("suits-register");
      await tester.enterText(_key("register-name"), "Alpha");
      expect(tester.testTextInput.isVisible, isTrue);
      await app.tap("register-photo");
      // The keyboard closes before the photo sheet opens.
      expect(tester.testTextInput.isVisible, isFalse);
      await app.tap("photo-choose");
      expect(photos.calls, [PhotoOrigin.library]);
      // Focus does not return to the name field when the sheet closes.
      expect(tester.testTextInput.isVisible, isFalse);
      await app.tap("register-save");

      final create = network.suitRequests.singleWhere(
        (item) => item.request == _create,
      );
      expect(create.body, contains('name="name"'));
      expect(create.body, contains("Alpha"));
      expect(create.body, contains('filename="suit.jpg"'));
      expect(_top(app), AppPaths.suit(5));
      // The saved suit shows at once. "Not found" never shows while the
      // read runs.
      expect(tester.widget<Text>(_key("suit-name")).data, "Alpha");
      expect(_key("suit-missing"), findsNothing);
      expect(tester.testTextInput.isVisible, isFalse);

      network.releaseSuit(0, _rows([_fursuit()]));
      await app.settle();
      expect(tester.widget<Text>(_key("suit-name")).data, "Alpha");
    });

    testWidgets("a server field error shows under its field and keeps the "
        "values", (tester) async {
      final photos = FakePhotoSource()..results.add(_photo);
      final network = ScriptedNetwork([200])
        ..enqueueSuit(
          _create,
          const ConventionReply(
            status: 400,
            body: '{"name": ["Enter a name of 1–50 characters."]}',
          ),
        );
      final app = await _openSuits(tester, network, photoSource: photos);
      await app.tap("suits-register");
      await app.tap("register-photo");
      await app.tap("photo-choose");
      await tester.enterText(_key("register-name"), "Alpha");
      // "Done" on the keyboard saves a complete form and closes the keyboard.
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await app.settle();

      expect(_count(app, _create), 1);
      expect(tester.testTextInput.isVisible, isFalse);
      expect(find.text("Enter a name of 1–50 characters."), findsOneWidget);
      expect(find.text("Alpha"), findsOneWidget);
      expect(_key("register-photo-preview"), findsOneWidget);
      expect(_top(app), AppPaths.registerSuit);
    });

    testWidgets("a lost create response is never sent again: the list is "
        "read again and the form stays", (tester) async {
      final photos = FakePhotoSource()..results.add(_photo);
      final network = ScriptedNetwork([200])
        ..enqueueSuit(_create, ConventionReply.brokenConnection);
      final app = await _openSuits(tester, network, photoSource: photos);
      final listReads = _count(app, _list);
      await app.tap("suits-register");
      await tester.enterText(_key("register-name"), "Alpha");
      await app.tap("register-photo");
      await app.tap("photo-choose");
      await app.tap("register-save");

      expect(find.text(FursuitStrings.createUnknownOutcome), findsOneWidget);
      expect(find.text("Alpha"), findsOneWidget);
      expect(_count(app, _create), 1);
      expect(_count(app, _list), listReads + 1);
    });

    testWidgets("a refused camera shows a message, and the library still "
        "works", (tester) async {
      final photos = FakePhotoSource()
        ..results.addAll([const PhotoAccessDenied(PhotoOrigin.camera), _photo]);
      final app = await _openSuits(
        tester,
        ScriptedNetwork([200]),
        photoSource: photos,
      );
      await app.tap("suits-register");
      await app.tap("register-photo");
      await app.tap("photo-take");
      expect(find.text(PhotoStrings.cameraDenied), findsOneWidget);

      await app.tap("register-photo");
      await app.tap("photo-choose");

      expect(find.text(PhotoStrings.cameraDenied), findsNothing);
      expect(_key("register-photo-preview"), findsOneWidget);
    });

    testWidgets("registration crops in the suit card shape, keeps the current "
        "photo on cancel or error, and uploads cropped bytes on confirm", (
      tester,
    ) async {
      final photos = FakePhotoSource()
        ..results.addAll([_photo, _photo, _photo]);
      final cropper = FakePhotoCropper()
        ..outcomes.addAll([
          const PhotoCropCancelled(),
          const PhotoCropFailed(),
          const PhotoCropped(_croppedPhoto),
        ]);
      final network = ScriptedNetwork([200])
        ..enqueueSuit(_create, ConventionReply(status: 201, body: _fursuit()));
      final app = await _openSuits(
        tester,
        network,
        photoSource: photos,
        photoCropper: cropper,
      );
      await app.tap("suits-register");
      await tester.enterText(_key("register-name"), "Alpha");

      // Cancel keeps no photo and Save disabled.
      await app.tap("register-photo");
      await app.tap("photo-choose");
      expect(_key("register-photo-preview"), findsNothing);
      expect(_key("register-photo-message"), findsNothing);

      // Crop failure shows the error and keeps no photo.
      await app.tap("register-photo");
      await app.tap("photo-choose");
      expect(find.text(PhotoStrings.pickFailed), findsOneWidget);
      expect(_key("register-photo-preview"), findsNothing);

      // Confirm sets the cropped photo and uploads its bytes.
      await app.tap("register-photo");
      await app.tap("photo-choose");
      expect(find.text(PhotoStrings.pickFailed), findsNothing);
      expect(_key("register-photo-preview"), findsOneWidget);

      await app.tap("register-save");
      expect(cropper.calls.map((call) => call.shape), [
        PhotoCropShape.roundedSquare,
        PhotoCropShape.roundedSquare,
        PhotoCropShape.roundedSquare,
      ]);
      final createRequest = app.network.suitRequests.singleWhere(
        (item) => item.request == _create,
      );
      expect(createRequest.body, contains('filename="${_croppedPhoto.name}"'));
      expect(
        createRequest.body,
        contains(String.fromCharCodes(_croppedPhoto.bytes)),
      );
      expect(
        createRequest.body,
        isNot(contains(String.fromCharCodes(_photo.bytes))),
      );
    });

    testWidgets("replacing a suit photo crops in the suit card shape, uploads "
        "cropped bytes on confirm, and uploads nothing on cancel or error", (
      tester,
    ) async {
      final photos = FakePhotoSource()
        ..results.addAll([_photo, _photo, _photo]);
      final cropper = FakePhotoCropper()
        ..outcomes.addAll([
          const PhotoCropCancelled(),
          const PhotoCropFailed(),
          const PhotoCropped(_croppedPhoto),
        ]);
      final app = await _openSuit(
        tester,
        photoSource: photos,
        photoCropper: cropper,
        later: [(_replacePhoto, ConventionReply(body: _fursuit()))],
      );

      // Cancel: no upload.
      await app.tap("suit-edit-menu");
      await app.tap("suit-change-photo");
      await app.tap("photo-choose");
      expect(_count(app, _replacePhoto), 0);

      // Failure: snackbar shown and no upload.
      await app.tap("suit-edit-menu");
      await app.tap("suit-change-photo");
      await app.tap("photo-choose");
      expect(_count(app, _replacePhoto), 0);
      expect(find.text(PhotoStrings.pickFailed), findsOneWidget);
      // Wait for the snackbar to clear so it does not cover the bottom sheet.
      await tester.pump(const Duration(seconds: 5));
      await app.settle();

      // Confirm: uploads the cropped bytes.
      await app.tap("suit-edit-menu");
      await app.tap("suit-change-photo");
      await app.tap("photo-choose");
      expect(cropper.calls.map((call) => call.shape), [
        PhotoCropShape.roundedSquare,
        PhotoCropShape.roundedSquare,
        PhotoCropShape.roundedSquare,
      ]);
      final putRequest = app.network.suitRequests.singleWhere(
        (item) => item.request == _replacePhoto,
      );
      expect(putRequest.body, contains('filename="${_croppedPhoto.name}"'));
      expect(
        putRequest.body,
        contains(String.fromCharCodes(_croppedPhoto.bytes)),
      );
      expect(
        putRequest.body,
        isNot(contains(String.fromCharCodes(_photo.bytes))),
      );
      expect(find.text(FursuitStrings.photoSaved), findsOneWidget);
    });
  });

  group("participation and session", () {
    testWidgets("turning participation on sends it and reads the list "
        "again", (tester) async {
      final app = await _openSuit(
        tester,
        later: [
          (
            _participation,
            ConventionReply(
              body: _activation().replaceAll(', "catch_session": null', ""),
            ),
          ),
          (_activations, _rows([_activation()])),
        ],
      );
      expect(find.text(FursuitStrings.badgeNotParticipating), findsOneWidget);
      expect(_switchEnabled(tester, "suit-session"), isFalse);

      await app.tap("suit-participation");

      final put = app.network.suitRequests.singleWhere(
        (item) => item.request == _participation,
      );
      expect(put.body, '{"is_active":true}');
      expect(_switchValue(tester, "suit-participation"), isTrue);
      expect(find.text(FursuitStrings.badgeParticipating), findsOneWidget);
      expect(_switchEnabled(tester, "suit-session"), isTrue);
    });

    testWidgets("turning participation off asks first, and Cancel sends "
        "nothing", (tester) async {
      final app = await _openSuit(
        tester,
        activation: [_activation()],
        later: [
          (
            _participation,
            ConventionReply(
              body: _activation(active: false)
                  .replaceAll(', "catch_session": null', ""),
            ),
          ),
          (_activations, _rows([_activation(active: false)])),
        ],
      );

      await app.tap("suit-participation");
      expect(find.text(FursuitStrings.deactivateBody), findsOneWidget);
      await app.tap("deactivate-cancel");
      expect(_count(app, _participation), 0);
      expect(_switchValue(tester, "suit-participation"), isTrue);

      await app.tap("suit-participation");
      await app.tap("deactivate-confirm");

      expect(
        app.network.suitRequests.last.request,
        _activations,
        reason: "the list is read again after the write",
      );
      expect(_count(app, _participation), 1);
      expect(_switchValue(tester, "suit-participation"), isFalse);
    });

    testWidgets("a session starts with its end time and stops at once with "
        "a snackbar", (tester) async {
      final app = await _openSuit(
        tester,
        activation: [_activation()],
        later: [
          (_session, ConventionReply(body: _sessionJson(active: true))),
          (
            _session,
            ConventionReply(
              body: _sessionJson(
                active: false,
                ended: DateTime.now(),
                reason: "owner",
              ),
            ),
          ),
        ],
      );

      await app.tap("suit-session");
      expect(find.text(FursuitStrings.badgeCatchable), findsOneWidget);
      expect(find.textContaining("Out until"), findsOneWidget);

      await app.tap("suit-session");
      expect(find.text(FursuitStrings.sessionStopped), findsOneWidget);
      expect(find.text(FursuitStrings.badgeParticipating), findsOneWidget);
      expect(_key("suit-session-note"), findsNothing);
      expect(
        app.network.suitRequests
            .where((item) => item.request == _session)
            .map((item) => item.body),
        ['{"is_active":true}', '{"is_active":false}'],
      );
    });

    testWidgets("a read that starts during a session write cannot bring "
        "back the state from before it", (tester) async {
      final live = _activation(session: _sessionJson(active: true));
      final app = await _openSuit(
        tester,
        activation: [_activation()],
        later: [
          (_session, ConventionReply.stalled),
          (_activations, ConventionReply.stalled),
          (_activations, _rows([live])),
        ],
      );
      // The session write waits. A foreground return then starts a read,
      // whose answer also waits.
      await app.tap("suit-session");
      app.container.read(foregroundSignalProvider.notifier).fire();
      await app.settle();

      app.network.releaseSuit(
        0,
        ConventionReply(body: _sessionJson(active: true)),
      );
      await app.settle();
      // The read answers with the state from before the write.
      app.network.releaseSuit(1, _rows([_activation()]));
      await app.settle();

      expect(_switchValue(tester, "suit-session"), isTrue);
      expect(find.text(FursuitStrings.badgeCatchable), findsOneWidget);

      // The live session leaves a 12-hour expiry timer. Disposing the
      // container cancels it before the test checks for pending timers.
      await tester.pumpWidget(const SizedBox());
      app.container.dispose();
    });

    testWidgets("a lost session response keeps the switch, reads again, "
        "and never resends", (tester) async {
      final app = await _openSuit(
        tester,
        activation: [_activation()],
        later: [(_session, ConventionReply.brokenConnection)],
      );
      final reads = _count(app, _activations);

      await app.tap("suit-session");

      expect(_switchValue(tester, "suit-session"), isFalse);
      expect(find.text(FursuitStrings.writeUnknownOutcome), findsOneWidget);
      expect(_count(app, _session), 1);
      expect(_count(app, _activations), reads + 1);
    });

    testWidgets("a shown live session is read again when it reaches its "
        "end", (tester) async {
      final now = DateTime.now();
      final app = await _openSuit(
        tester,
        activation: [
          _activation(
            session: _sessionJson(
              active: true,
              started: now.subtract(const Duration(hours: 12)),
              expires: now.add(const Duration(seconds: 5)),
            ),
          ),
        ],
      );
      final reads = _count(app, _activations);

      await tester.pump(const Duration(seconds: 7));
      await app.settle();

      expect(_count(app, _activations), reads + 1);
    });
  });

  group("edit", () {
    testWidgets("a new name sends only the name and shows the saved one", (
      tester,
    ) async {
      final app = await _openSuit(
        tester,
        later: [(_rename, ConventionReply(body: _fursuit(name: "Bravo")))],
      );

      await app.tap("suit-edit-menu");
      await app.tap("suit-change-name");
      await tester.enterText(_key("rename-field"), "Bravo");
      await app.tap("rename-save");

      final patch = app.network.suitRequests.singleWhere(
        (item) => item.request == _rename,
      );
      expect(patch.body, '{"name":"Bravo"}');
      expect(find.text(FursuitStrings.nameSaved), findsOneWidget);
      expect(tester.widget<Text>(_key("suit-name")).data, "Bravo");
    });

    testWidgets("the rename sheet scrolls to its button at 200% text scale "
        "with the keyboard open", (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final app = await _openSuit(
        tester,
        later: [(_rename, ConventionReply(body: _fursuit(name: "Bravo")))],
      );
      await app.tap("suit-edit-menu");
      await app.tap("suit-change-name");
      // A short phone screen with the keyboard taking half of it.
      tester.view
        ..physicalSize = const Size(1080, 1500)
        ..viewInsets = const FakeViewPadding(bottom: 750);
      addTearDown(tester.view.resetViewInsets);
      await app.settle();

      expect(tester.takeException(), isNull);
      await tester.ensureVisible(_key("rename-save"));
      await app.tap("rename-save");
      expect(_count(app, _rename), 1);
    });

    testWidgets("a lost rename response keeps the typed name, reads again, "
        "and never resends", (tester) async {
      final app = await _openSuit(
        tester,
        later: [(_rename, ConventionReply.brokenConnection)],
      );
      final reads = _count(app, _list);

      await app.tap("suit-edit-menu");
      await app.tap("suit-change-name");
      await tester.enterText(_key("rename-field"), "Bravo");
      await app.tap("rename-save");

      expect(_key("rename-field"), findsOneWidget);
      expect(find.text("Bravo"), findsOneWidget);
      expect(find.text(FursuitStrings.writeUnknownOutcome), findsWidgets);
      expect(_count(app, _rename), 1);
      expect(_count(app, _list), reads + 1);
    });
  });

  group("catch approval", () {
    testWidgets("the approval switch sends only the mode and shows its new "
        "help, and the requests row opens this suit's requests", (
      tester,
    ) async {
      const counts = ConventionReply(
        body:
            '{"pending_count": 3, "fursuits": [{"fursuit_id": 5, '
            '"pending_count": 2}, {"fursuit_id": 6, "pending_count": 1}]}',
      );
      final app = await _openSuit(
        tester,
        later: [(_rename, ConventionReply(body: _fursuit(mode: "automatic")))],
        summaries: List.filled(6, counts),
      );
      expect(find.text(ReviewStrings.manualHelp), findsOneWidget);
      expect(find.text(ReviewStrings.waiting(2)), findsOneWidget);

      await app.tap("suit-approval");

      final patch = app.network.suitRequests.singleWhere(
        (item) => item.request == _rename,
      );
      expect(patch.body, '{"catch_approval_mode":"automatic"}');
      expect(_switchValue(tester, "suit-approval"), isTrue);
      expect(find.text(ReviewStrings.automaticHelp), findsOneWidget);

      await app.tap("suit-review");

      expect(_top(app), AppPaths.review);
      expect(
        app.network.catchRequests.map((item) => item.request),
        contains("GET /api/catches/incoming-requests/?fursuit_id=5"),
      );
    });

    testWidgets("a lost approval response keeps the switch, reads again, and "
        "never resends", (tester) async {
      final app = await _openSuit(
        tester,
        later: [(_rename, ConventionReply.brokenConnection)],
      );
      final reads = _count(app, _list);

      await app.tap("suit-approval");

      expect(_switchValue(tester, "suit-approval"), isFalse);
      expect(_count(app, _rename), 1);
      expect(_count(app, _list), reads + 1);
      expect(_key("suits-banner"), findsOneWidget);
    });

    testWidgets("on a short screen, a lost approval response scrolls the "
        "screen up to its banner, and the failed read scrolls it up again "
        "(#542, N-05)", (tester) async {
      final app = await _openSuit(
        tester,
        lists: 2,
        later: [
          (_rename, ConventionReply.brokenConnection),
          (_list, ConventionReply.stalled),
        ],
      );
      tester.view.physicalSize = const Size(1080, 1500);
      await app.settle();
      final scroll = _detailScroll(tester);
      await tester.scrollUntilVisible(
        _key("suit-approval"),
        300,
        scrollable: find
            .descendant(
              of: _key("suit-detail"),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      expect(scroll.pixels, greaterThan(0));

      await app.tap("suit-approval");

      expect(scroll.pixels, 0);
      expect(
        find.text(FursuitStrings.writeUnknownOutcome).hitTestable(),
        findsOneWidget,
      );

      // The owner scrolls down again before the read after the write fails.
      scroll.jumpTo(scroll.maxScrollExtent);
      await tester.pump();
      expect(scroll.pixels, greaterThan(0));
      app.network.releaseSuit(0, const ConventionReply(status: 500));
      await app.settle();

      expect(scroll.pixels, 0);
      expect(find.text(FursuitStrings.writeUnknownOutcome), findsNothing);
      expect(_key("suits-banner").hitTestable(), findsOneWidget);
    });

    testWidgets("a pull to refresh reads the counts again, so the approval "
        "parts come back when catch review turns on", (tester) async {
      const off = ConventionReply(status: 404, body: '{"detail": "x"}');
      final app = await _openSuit(tester, summaries: List.filled(3, off));
      expect(_key("suit-approval"), findsNothing);

      await tester.fling(_key("suit-name"), const Offset(0, 500), 1000);
      await app.settle();

      expect(_key("suit-approval"), findsOneWidget);
    });

    testWidgets("with catch review off, the approval parts and the review "
        "rows hide", (tester) async {
      const off = ConventionReply(status: 404, body: '{"detail": "x"}');
      final app = await _openSuit(tester, summaries: List.filled(6, off));

      expect(_key("suit-approval"), findsNothing);
      expect(_key("suit-review"), findsNothing);
      await tester.pageBack();
      await app.settle();
      expect(_key("suits-review"), findsNothing);
      expect(_key("suit-row-5"), findsOneWidget);
    });
  });

  group("states", () {
    final cases =
        <({String label, String fursuit, String activation, String reason})>[
          (
            label: "a suit that staff disabled",
            fursuit: _fursuit(enabled: false),
            activation: _activation(active: false),
            reason: FursuitStrings.suitDisabled,
          ),
          (
            label: "an activation the server does not allow",
            fursuit: _fursuit(),
            activation: _activation(eligible: false),
            reason: FursuitStrings.cannotParticipate,
          ),
        ];
    for (final c in cases) {
      testWidgets("${c.label} disables turning on, with its reason", (
        tester,
      ) async {
        await _openSuit(tester, fursuit: c.fursuit, activation: [c.activation]);

        final blocked = c.activation.contains('"is_active": false')
            ? "suit-participation"
            : "suit-session";
        expect(
          find.descendant(of: _key(blocked), matching: find.text(c.reason)),
          findsOneWidget,
        );
        expect(_switchEnabled(tester, blocked), isFalse);
      });
    }

    testWidgets("an inactive convention disables turning participation on", (
      tester,
    ) async {
      final network =
          ScriptedNetwork.withConventions(
              [200],
              [ProfileReply.complete],
              selections: [
                ConventionReply.selection(
                  enrollmentJson(convention: conventionJson(status: "paused")),
                ),
              ],
            )
            ..enqueueSuit(_list, _rows([_fursuit()]))
            ..enqueueSuit(_activations, _rows(const []))
            ..enqueueSuit(_list, _rows([_fursuit()]))
            ..enqueueSuit(_activations, _rows(const []));
      final app = await _openSuits(tester, network);
      await app.tap("suit-row-5");

      expect(find.text(FursuitStrings.conventionClosed), findsOneWidget);
      expect(_switchEnabled(tester, "suit-participation"), isFalse);
    });

    testWidgets("a timed-out session shows its note with the end time", (
      tester,
    ) async {
      final expired = DateTime.now().subtract(const Duration(minutes: 5));
      await _openSuit(
        tester,
        activation: [
          _activation(
            session: _sessionJson(
              active: false,
              started: expired.subtract(const Duration(hours: 12)),
              expires: expired,
              ended: expired,
              reason: "expired",
            ),
          ),
        ],
      );

      expect(
        find.textContaining("Your last session timed out at"),
        findsOneWidget,
      );
      expect(find.text(FursuitStrings.badgeParticipating), findsOneWidget);
    });

    testWidgets("the suit screen stays usable at 200% text scale", (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await _openSuit(
        tester,
        fursuit: _fursuit(name: "A long suit name for wrapping tests"),
        activation: [_activation()],
      );

      expect(tester.takeException(), isNull);
      for (final guideline in [
        androidTapTargetGuideline,
        iOSTapTargetGuideline,
        textContrastGuideline,
        labeledTapTargetGuideline,
      ]) {
        await expectLater(tester, meetsGuideline(guideline));
      }
      expect(
        tester.semantics.simulatedAccessibilityTraversal().map(
          (node) => node.getSemanticsData().label,
        ),
        containsAllInOrder([
          contains(FursuitStrings.showTailTag),
          contains("At Test Con"),
          contains("Participating at Test Con"),
          contains(FursuitStrings.outForCatching),
        ]),
      );
      semantics.dispose();
    });
  });

  group("catch approval at 200% text scale", () {
    testWidgets("the approval section and the requests row stay usable", (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final app = await _openSuit(tester, activation: [_activation()]);

      // The suit screen builds its rows lazily, so the test scrolls them in.
      await tester.scrollUntilVisible(
        _key("suit-review"),
        300,
        scrollable: find.descendant(
          of: _key("suit-detail"),
          matching: find.byType(Scrollable),
        ),
      );
      await app.settle();

      expect(tester.takeException(), isNull);
      expectHoldsText(tester, _key("suit-approval"), [
        find.text(ReviewStrings.automatic),
        find.text(ReviewStrings.manualHelp),
      ]);
      expectHoldsText(tester, _key("suit-review"), [
        find.text(ReviewStrings.suitRequests),
        find.text(ReviewStrings.waiting(0)),
      ]);
      for (final guideline in [
        androidTapTargetGuideline,
        iOSTapTargetGuideline,
        textContrastGuideline,
        labeledTapTargetGuideline,
      ]) {
        await expectLater(tester, meetsGuideline(guideline));
      }
      expect(
        tester.semantics.simulatedAccessibilityTraversal().map(
          (node) => node.getSemanticsData().label,
        ),
        containsAllInOrder([
          contains(ReviewStrings.approvalSection),
          allOf(
            contains(ReviewStrings.automatic),
            contains(ReviewStrings.manualHelp),
          ),
          contains(ReviewStrings.suitRequests),
        ]),
      );
      semantics.dispose();
    });
  });

  group("session isolation", () {
    testWidgets("an account change shows no suit of the previous player", (
      tester,
    ) async {
      final network = ScriptedNetwork([200, 200])
        ..enqueueSuit(_list, _rows([_fursuit()]))
        ..enqueueSuit(_list, _rows([_fursuit(id: 6, name: "Bravo")]));
      final app = await _openSuits(tester, network);
      expect(find.text("Alpha"), findsOneWidget);

      app.session.emit(const AuthSignedOut());
      await app.settle();
      expect(app.path, AppPaths.access);
      app.session.emit(const AuthSignedIn());
      await app.settle();
      await app.tap("nav-suits");

      expect(find.text("Bravo"), findsOneWidget);
      expect(find.text("Alpha"), findsNothing);
    });
  });

  group("bio (#574)", () {
    testWidgets("registering with a bio sends bio, caps at 300 code points, "
        "shows inline bio errors, and displays the saved bio", (tester) async {
      final photos = FakePhotoSource()..results.add(_photo);
      final network = ScriptedNetwork([200])
        ..enqueueSuit(_list, _rows(const []))
        ..enqueueSuit(
          _create,
          const ConventionReply(
            status: 400,
            body: '{"bio": ["Enter plain text for the bio."]}',
          ),
        )
        ..enqueueSuit(
          _create,
          ConventionReply(
            status: 201,
            body: _fursuit(bio: "Blue dragon.\nHigh fives!"),
          ),
        )
        ..enqueueSuit(
          _list,
          _rows([_fursuit(bio: "Blue dragon.\nHigh fives!")]),
        );
      final app = await _openSuits(tester, network, photoSource: photos);
      await app.tap("suits-register");
      await tester.enterText(_key("register-name"), "Alpha");
      await tester.enterText(_key("register-bio"), "A" * 310);
      await app.settle();
      expect(find.text("300/300"), findsOneWidget);

      await tester.enterText(_key("register-bio"), "Blue dragon.\nHigh fives!");
      await app.tap("register-photo");
      await app.tap("photo-choose");
      await app.tap("register-save");

      expect(find.text("Enter plain text for the bio."), findsOneWidget);

      await app.tap("register-save");
      final creates = network.suitRequests
          .where((item) => item.request == _create)
          .toList();
      expect(creates, hasLength(2));
      expect(creates.last.body, contains('name="bio"'));
      expect(creates.last.body, contains("Blue dragon.\nHigh fives!"));
      expect(_top(app), AppPaths.suit(5));
      expect(
        tester.widget<Text>(_key("suit-bio")).data,
        "Blue dragon.\nHigh fives!",
      );
      expect(_key("suit-add-bio"), findsNothing);
    });

    testWidgets("suit detail shows Add bio when empty, edits and clears bio "
        "via the bio sheet, and surfaces inline errors", (tester) async {
      final app = await _openSuit(tester);
      expect(_key("suit-bio"), findsNothing);
      expect(_key("suit-add-bio"), findsOneWidget);

      // Edit via inline Add bio prompt; first try gets a field error.
      app.network
        ..enqueueSuit(
          _rename,
          const ConventionReply(
            status: 400,
            body: '{"bio": ["Enter plain text for the bio."]}',
          ),
        )
        ..enqueueSuit(
          _rename,
          ConventionReply(body: _fursuit(bio: "Coffee-powered lynx.")),
        );
      await app.tap("suit-add-bio");
      await tester.enterText(_key("bio-field"), "Coffee-powered lynx.");
      await app.tap("bio-save");
      expect(find.text("Enter plain text for the bio."), findsOneWidget);

      await app.tap("bio-save");
      expect(find.text(FursuitStrings.bioSaved), findsOneWidget);
      expect(
        tester.widget<Text>(_key("suit-bio")).data,
        "Coffee-powered lynx.",
      );
      expect(_key("suit-add-bio"), findsNothing);

      // Open overflow edit menu -> Edit bio -> clear to empty string.
      app.network.enqueueSuit(_rename, ConventionReply(body: _fursuit()));
      await app.tap("suit-edit-menu");
      expect(
        find.descendant(
          of: _key("suit-edit-bio"),
          matching: find.text(FursuitStrings.editBio),
        ),
        findsOneWidget,
      );
      await app.tap("suit-edit-bio");
      await tester.enterText(_key("bio-field"), "");
      await app.tap("bio-save");

      final patches = app.network.suitRequests
          .where((item) => item.request == _rename)
          .toList();
      expect(jsonDecode(patches.last.body), {"bio": ""});
      expect(find.text(FursuitStrings.bioRemoved), findsOneWidget);
      expect(_key("suit-bio"), findsNothing);
      expect(_key("suit-add-bio"), findsOneWidget);
    });

    testWidgets("a bio field error restarts an overlapped read so expiry "
        "polling resumes (#574)", (tester) async {
      final app = await _openSuit(
        tester,
        lists: 2,
        later: [
          (_list, ConventionReply.stalled),
          (
            _rename,
            const ConventionReply(
              status: 400,
              body: '{"bio": ["Enter plain text for the bio."]}',
            ),
          ),
          (_list, _rows([_fursuit()])),
        ],
      );
      final readsBefore = _count(app, _list);

      await app.tap("suit-add-bio");
      await tester.enterText(_key("bio-field"), "Bad\tbio");

      // Start a refresh read that stalls in flight, then submit a bio edit
      // that fails with a field error while that read is running.
      unawaited(
        app.container.read(suitsControllerProvider(10).notifier).read(),
      );
      await tester.pump();
      expect(_count(app, _list), readsBefore + 1);

      await app.tap("bio-save");
      expect(find.text("Enter plain text for the bio."), findsOneWidget);
      // The overlapped read was dropped, so a fresh read replaces it.
      expect(_count(app, _list), readsBefore + 2);
      app.network.releaseSuit(0, _rows([_fursuit()]));
      await app.settle();
    });
  });
}
