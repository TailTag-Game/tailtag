import "dart:async";
import "dart:convert";

import "package:flutter_test/flutter_test.dart";
import "package:material_ui/material_ui.dart";
import "package:tailtag_mobile/app/entry/entry_controller.dart";
import "package:tailtag_mobile/app/router.dart";
import "package:tailtag_mobile/core/auth/auth_state.dart";
import "package:tailtag_mobile/core/fursuits/fursuit.dart";
import "package:tailtag_mobile/core/fursuits/photo_crop_math.dart";
import "package:tailtag_mobile/core/fursuits/photo_cropper.dart";
import "package:tailtag_mobile/core/fursuits/photo_source.dart";
import "package:tailtag_mobile/core/fursuits/photo_strings.dart";
import "package:tailtag_mobile/core/session/foreground_signal.dart";
import "package:tailtag_mobile/core/ui/widgets/stat.dart";
import "package:tailtag_mobile/core/ui/widgets/tailtag_button.dart";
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
const _stats = "GET /api/fursuits/stats/";
const _update = "PATCH /api/fursuits/5/";
const _replacePhoto = "PUT /api/fursuits/5/photo/";

String _fursuit({
  int id = 5,
  String name = "Alpha",
  String bio = "",
  bool enabled = true,
  String mode = "manual",
  String photo = "1",
}) =>
    '{"id": $id, "tailtag_id": "00000000-0000-4000-8000-00000000000$id", '
    '"name": "$name", "bio": ${jsonEncode(bio)}, '
    '"photo_url": "https://media.test/$id-$photo.jpg", '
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

String _statsJson({
  int id = 5,
  int catches = 0,
  int sessions = 0,
  DateTime? last,
}) =>
    '{"fursuit_id": $id, "catch_count": $catches, '
    '"session_count": $sessions, "last_session_started_at": '
    '${last == null ? "null" : '"${last.toUtc().toIso8601String()}"'}}';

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

/// A device picker that takes time to load the picked photo.
final class _SlowPhotoSource implements PhotoSource {
  final Completer<PickedPhoto?> answer = Completer();

  @override
  Future<PickedPhoto?> pick(PhotoOrigin origin) => answer.future;
}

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

/// The app on the edit form of suit 5. See [_openSuit].
Future<AppHarness> _openEdit(
  WidgetTester tester, {
  String fursuit = "",
  List<(String, ConventionReply)> later = const [],
  PhotoSource? photoSource,
  PhotoCropper? photoCropper,
  int lists = 4,
}) async {
  final app = await _openSuit(
    tester,
    fursuit: fursuit,
    later: later,
    photoSource: photoSource,
    photoCropper: photoCropper,
    lists: lists,
  );
  await app.tap("suit-edit");
  expect(_top(app), AppPaths.editSuit(5));
  return app;
}

/// Picks the next queued photo in the edit form.
Future<void> _pickPhoto(AppHarness app) async {
  await app.tap("edit-photo");
  await app.tap("photo-choose");
}

/// The body of each text request, in order.
List<Object?> _updates(AppHarness app) => [
  for (final item in app.network.suitRequests)
    if (item.request == _update) jsonDecode(item.body),
];

/// Each change of suit 5 that the app sent, in order.
List<String> _writes(AppHarness app) => [
  for (final item in app.network.suitRequests)
    if (item.request == _update || item.request == _replacePhoto) item.request,
];

String _text(WidgetTester tester, String key) => tester
    .widget<EditableText>(
      find.descendant(of: _key(key), matching: find.byType(EditableText)),
    )
    .controller
    .text;

bool _buttonEnabled(WidgetTester tester, String key) =>
    tester.widget<TailTagButton>(_key(key)).onPressed != null;

/// The badge of the suit screen says [label].
void _expectBadge(String label) => expect(
  find.descendant(of: _key("suit-badge"), matching: find.text(label)),
  findsOneWidget,
);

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

    testWidgets("a suit that starts from the home opens in the home section, "
        "with the bar, and Back returns to the home", (tester) async {
      tester.view.physicalSize = const Size(1200, 5400);
      addTearDown(tester.view.resetPhysicalSize);
      final network = ScriptedNetwork([200])
        ..enqueueSuit(_create, ConventionReply(status: 201, body: _fursuit()));
      final app = await pumpApp(
        tester,
        session: FakeAuthSession(initial: const AuthSignedIn()),
        network: network,
        photoSource: FakePhotoSource()..results.add(_photo),
      );
      await app.tap("convention-show-tag");
      await app.tap("show-tag-register");
      expect(_top(app), AppPaths.registerSuit);
      await tester.enterText(_key("register-name"), "Alpha");
      await app.tap("register-photo");
      await app.tap("photo-choose");
      await app.tap("register-save");

      expect(_top(app), AppPaths.suit(5));
      expect(_key("home-bar").hitTestable(), findsOneWidget);
      await tester.pageBack();
      await app.settle();
      expect(_top(app), AppPaths.home);
      expect(tester.takeException(), isNull);
    });

    testWidgets("Back does nothing while a new suit saves", (tester) async {
      final network = ScriptedNetwork([200])
        ..enqueueSuit(_create, ConventionReply.stalled);
      final app = await _openSuits(
        tester,
        network,
        photoSource: FakePhotoSource()..results.add(_photo),
      );
      await app.tap("suits-register");
      await tester.enterText(_key("register-name"), "Alpha");
      await app.tap("register-photo");
      await app.tap("photo-choose");
      await app.tap("register-save");
      await tester.tap(find.byType(CloseButton));
      await tester.binding.handlePopRoute();
      await app.settle();
      expect(_top(app), AppPaths.registerSuit);

      network.releaseSuit(0, ConventionReply(status: 201, body: _fursuit()));
      await app.settle();
      expect(_top(app), AppPaths.suit(5));
      // The suit screen is back inside the section, above the list.
      expect(_key("home-bar").hitTestable(), findsOneWidget);
      await tester.pageBack();
      await app.settle();
      expect(_top(app), AppPaths.suits);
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
      final app = await _openEdit(
        tester,
        photoSource: photos,
        photoCropper: cropper,
        later: [(_replacePhoto, ConventionReply(body: _fursuit()))],
      );

      // Cancel: no upload, and nothing to save.
      await _pickPhoto(app);
      expect(_count(app, _replacePhoto), 0);
      expect(_buttonEnabled(tester, "edit-save"), isFalse);

      // Failure: a message, no upload, and nothing to save.
      await _pickPhoto(app);
      expect(_count(app, _replacePhoto), 0);
      expect(find.text(PhotoStrings.pickFailed), findsOneWidget);
      expect(_buttonEnabled(tester, "edit-save"), isFalse);

      // Confirm: the save uploads the cropped bytes, and no text.
      await _pickPhoto(app);
      expect(find.text(PhotoStrings.pickFailed), findsNothing);
      expect(_key("edit-photo-preview"), findsOneWidget);
      expect(_count(app, _replacePhoto), 0);
      await app.tap("edit-save");
      expect(_count(app, _update), 0);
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
      expect(find.text(FursuitStrings.suitSaved), findsOneWidget);
      expect(_top(app), AppPaths.suit(5));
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
      _expectBadge(FursuitStrings.badgeNotParticipating);
      expect(_switchEnabled(tester, "suit-session"), isFalse);

      await app.tap("suit-participation");

      final put = app.network.suitRequests.singleWhere(
        (item) => item.request == _participation,
      );
      expect(put.body, '{"is_active":true}');
      expect(_switchValue(tester, "suit-participation"), isTrue);
      _expectBadge(FursuitStrings.badgeParticipating);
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
      _expectBadge(FursuitStrings.badgeCatchable);
      expect(find.textContaining("Out until"), findsOneWidget);

      await app.tap("suit-session");
      expect(find.text(FursuitStrings.sessionStopped), findsOneWidget);
      _expectBadge(FursuitStrings.badgeParticipating);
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
      _expectBadge(FursuitStrings.badgeCatchable);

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
      final app = await _openEdit(
        tester,
        fursuit: _fursuit(bio: "Blue dragon."),
        later: [
          (
            _update,
            ConventionReply(
              body: _fursuit(name: "Bravo", bio: "Blue dragon."),
            ),
          ),
        ],
      );

      await tester.enterText(_key("edit-name"), "Bravo");
      await app.tap("edit-save");

      final patch = app.network.suitRequests.singleWhere(
        (item) => item.request == _update,
      );
      expect(patch.body, '{"name":"Bravo"}');
      expect(_count(app, _replacePhoto), 0);
      expect(find.text(FursuitStrings.suitSaved), findsOneWidget);
      expect(_top(app), AppPaths.suit(5));
      expect(tester.widget<Text>(_key("suit-name")).data, "Bravo");
    });

    testWidgets("a new name, bio, and photo send one text request with both "
        "values, and then the photo", (tester) async {
      final saved = _fursuit(name: "Bravo", bio: "Red fox.");
      final app = await _openEdit(
        tester,
        photoSource: FakePhotoSource()..results.add(_photo),
        later: [
          (_update, ConventionReply.stalled),
          (_replacePhoto, ConventionReply(body: saved)),
        ],
      );

      await tester.enterText(_key("edit-name"), "Bravo");
      await tester.enterText(_key("edit-bio"), "Red fox.");
      await _pickPhoto(app);
      await app.tap("edit-save");
      // The photo waits for the answer to the text.
      expect(_writes(app), [_update]);
      app.network.releaseSuit(0, ConventionReply(body: saved));
      await app.settle();

      expect(_updates(app), [
        {"name": "Bravo", "bio": "Red fox."},
      ]);
      expect(_writes(app), [_update, _replacePhoto]);
      expect(_top(app), AppPaths.suit(5));
      expect(find.text("Red fox."), findsOneWidget);
    });

    testWidgets("Save changes is on only while a part differs from the saved "
        "suit and the name is not blank", (tester) async {
      await _openEdit(tester, fursuit: _fursuit(bio: "Blue dragon."));
      expect(_buttonEnabled(tester, "edit-save"), isFalse);

      for (final (field, text, enabled) in [
        ("edit-name", "Bravo", true),
        ("edit-name", "  ", false),
        ("edit-name", "Alpha", false),
        ("edit-bio", "", true),
        ("edit-bio", "Blue dragon.", false),
      ]) {
        await tester.enterText(_key(field), text);
        await tester.pump();
        expect(
          _buttonEnabled(tester, "edit-save"),
          enabled,
          reason: '$field "$text"',
        );
      }
    });

    testWidgets("a refused name and bio each show their message under the "
        "field, and the photo is not sent", (tester) async {
      final app = await _openEdit(
        tester,
        photoSource: FakePhotoSource()..results.add(_photo),
        later: [
          (
            _update,
            const ConventionReply(
              status: 400,
              body: '{"name": ["Bad name."], "bio": ["Bad bio."]}',
            ),
          ),
        ],
      );
      await tester.enterText(_key("edit-name"), "Bravo");
      await tester.enterText(_key("edit-bio"), "Red fox.");
      await _pickPhoto(app);
      await app.tap("edit-save");

      for (final (field, message) in [
        ("edit-name", "Bad name."),
        ("edit-bio", "Bad bio."),
      ]) {
        expect(
          find.descendant(of: _key(field), matching: find.text(message)),
          findsOneWidget,
        );
      }
      expect(_writes(app), [_update]);
      expect(_key("edit-banner"), findsNothing);
      expect(_key("edit-photo-preview"), findsOneWidget);

      // An edit clears the message of its own field only.
      await tester.enterText(_key("edit-name"), "Brave");
      await tester.pump();
      expect(find.text("Bad name."), findsNothing);
      expect(find.text("Bad bio."), findsOneWidget);
    });

    final photoFailures =
        <
          ({
            String label,
            ConventionReply answer,
            String banner,
            String? message,
          })
        >[
          (
            label: "a server error",
            answer: const ConventionReply(status: 500),
            banner: FursuitStrings.onlyPhotoNotSaved,
            message: null,
          ),
          (
            label: "a refused photo",
            answer: const ConventionReply(
              status: 400,
              body: '{"photo": ["Use a smaller photo."]}',
            ),
            banner: FursuitStrings.onlyPhotoNotSaved,
            message: "Use a smaller photo.",
          ),
          (
            label: "a lost photo response",
            answer: ConventionReply.brokenConnection,
            banner: FursuitStrings.onlyPhotoUnknown,
            message: null,
          ),
        ];
    for (final c in photoFailures) {
      testWidgets("after the text saved, ${c.label} keeps the form open with "
          "the photo, and the next save sends only the photo", (tester) async {
        // The server trims the name, so the field must take its value.
        final saved = _fursuit(name: "Bravo");
        final app = await _openEdit(
          tester,
          lists: 2,
          photoSource: FakePhotoSource()..results.add(_photo),
          later: [
            (_update, ConventionReply(body: saved)),
            (_replacePhoto, c.answer),
            (_list, _rows([saved])),
            (_list, _rows([saved])),
            (_replacePhoto, ConventionReply(body: saved)),
          ],
        );
        await tester.enterText(_key("edit-name"), "Bravo ");
        await _pickPhoto(app);
        await app.tap("edit-save");

        expect(_top(app), AppPaths.editSuit(5));
        expect(find.text(c.banner), findsOneWidget);
        if (c.message case final message?) {
          expect(find.text(message), findsOneWidget);
        }
        expect(_text(tester, "edit-name"), "Bravo");
        expect(_key("edit-photo-preview"), findsOneWidget);
        expect(_writes(app), [_update, _replacePhoto]);
        expect(find.text(FursuitStrings.suitSaved), findsNothing);

        await app.tap("edit-save");

        expect(_writes(app), [_update, _replacePhoto, _replacePhoto]);
        expect(find.text(FursuitStrings.suitSaved), findsOneWidget);
        expect(_top(app), AppPaths.suit(5));
        expect(tester.widget<Text>(_key("suit-name")).data, "Bravo");
      });
    }

    testWidgets("the edit form scrolls to its button at 200% text scale "
        "with the keyboard open", (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final app = await _openEdit(
        tester,
        later: [(_update, ConventionReply(body: _fursuit(name: "Bravo")))],
      );
      await tester.enterText(_key("edit-name"), "Bravo");
      // A short phone screen with the keyboard taking half of it.
      tester.view
        ..physicalSize = const Size(1080, 1500)
        ..viewInsets = const FakeViewPadding(bottom: 750);
      addTearDown(tester.view.resetViewInsets);
      await app.settle();

      expect(tester.takeException(), isNull);
      await tester.ensureVisible(_key("edit-save"));
      await app.tap("edit-save");
      expect(_count(app, _update), 1);
    });

    testWidgets("a lost text response keeps the typed text and the photo, "
        "reads again, and never resends", (tester) async {
      final app = await _openEdit(
        tester,
        lists: 6,
        photoSource: FakePhotoSource()..results.add(_photo),
        later: [(_update, ConventionReply.brokenConnection)],
      );
      final reads = _count(app, _list);

      await tester.enterText(_key("edit-name"), "Bravo");
      await _pickPhoto(app);
      await app.tap("edit-save");

      expect(_top(app), AppPaths.editSuit(5));
      expect(_text(tester, "edit-name"), "Bravo");
      expect(_key("edit-photo-preview"), findsOneWidget);
      expect(find.text(FursuitStrings.writeUnknownOutcome), findsOneWidget);
      expect(_writes(app), [_update]);
      expect(_count(app, _list), reads + 1);

      // The banner action only reads.
      await tester.tap(find.text(FursuitStrings.checkAgain));
      await app.settle();
      expect(_writes(app), [_update]);
      expect(_count(app, _list), reads + 2);
      expect(_text(tester, "edit-name"), "Bravo");
    });

    testWidgets("after a lost response of a name that did land, the next save "
        "sends only the photo", (tester) async {
      final saved = _fursuit(name: "Bravo");
      final app = await _openEdit(
        tester,
        lists: 2,
        photoSource: FakePhotoSource()..results.add(_photo),
        later: [
          (_update, ConventionReply.brokenConnection),
          (_list, _rows([saved])),
          (_replacePhoto, ConventionReply(body: saved)),
        ],
      );
      await tester.enterText(_key("edit-name"), "Bravo");
      await _pickPhoto(app);
      await app.tap("edit-save");
      // The read shows the new name, so only the photo is not saved.
      expect(find.text(FursuitStrings.writeUnknownOutcome), findsNothing);
      expect(find.text(FursuitStrings.onlyPhotoNotSaved), findsOneWidget);
      await app.tap("edit-save");

      expect(_writes(app), [_update, _replacePhoto]);
      expect(_top(app), AppPaths.suit(5));
    });

    testWidgets("a failed check after a lost response says so, and Check again "
        "ends the warning when the name did land", (tester) async {
      final app = await _openEdit(
        tester,
        lists: 2,
        later: [
          (_update, ConventionReply.brokenConnection),
          (_list, const ConventionReply(status: 500)),
          (_list, _rows([_fursuit(name: "Bravo")])),
        ],
      );
      await tester.enterText(_key("edit-name"), "Bravo ");
      await app.tap("edit-save");
      expect(find.text(FursuitStrings.checkFailed), findsOneWidget);

      await tester.tap(find.text(FursuitStrings.checkAgain));
      await app.settle();

      expect(_key("edit-banner"), findsNothing);
      expect(find.text(FursuitStrings.suitSaved), findsOneWidget);
      expect(_text(tester, "edit-name"), "Bravo");
      expect(_buttonEnabled(tester, "edit-save"), isFalse);
      expect(_writes(app), [_update]);
    });

    for (final (landed, label) in [
      (false, "keeps the warning when the name did not land"),
      (true, "ends the warning and keeps the later text when it did land"),
    ]) {
      testWidgets("after a lost name, typing the old name again $label", (
        tester,
      ) async {
        final app = await _openEdit(
          tester,
          lists: 3,
          later: [
            (_update, ConventionReply.brokenConnection),
            (_list, _rows([_fursuit(name: landed ? "Bravo" : "Alpha")])),
          ],
        );
        await tester.enterText(_key("edit-name"), "Bravo");
        await app.tap("edit-save");
        await tester.enterText(_key("edit-name"), "Alpha");
        await tester.tap(find.text(FursuitStrings.checkAgain));
        await app.settle();

        expect(
          find.text(FursuitStrings.writeUnknownOutcome),
          landed ? findsNothing : findsOneWidget,
        );
        // The later text is never reported as saved.
        expect(find.text(FursuitStrings.suitSaved), findsNothing);
        expect(_text(tester, "edit-name"), "Alpha");
        expect(_buttonEnabled(tester, "edit-save"), landed);
        expect(_writes(app), [_update]);
      });
    }

    testWidgets("after a lost response, text that the server normalized "
        "counts as saved", (tester) async {
      final app = await _openEdit(
        tester,
        lists: 2,
        later: [
          (_update, ConventionReply.brokenConnection),
          (_list, _rows([_fursuit(name: "Bravo Two", bio: "First\n\nSecond")])),
        ],
      );
      await tester.enterText(_key("edit-name"), " Bravo   Two ");
      await tester.enterText(_key("edit-bio"), "First\n\n\n\nSecond\n");
      await app.tap("edit-save");

      expect(_key("edit-banner"), findsNothing);
      expect(find.text(FursuitStrings.suitSaved), findsOneWidget);
      expect(_text(tester, "edit-name"), "Bravo Two");
      expect(_text(tester, "edit-bio"), "First\n\nSecond");
      expect(_buttonEnabled(tester, "edit-save"), isFalse);
    });

    testWidgets("a name that changes while a lost photo is checked is not "
        "reported as saved", (tester) async {
      final app = await _openEdit(
        tester,
        lists: 2,
        photoSource: FakePhotoSource()..results.add(_photo),
        later: [
          (_replacePhoto, ConventionReply.brokenConnection),
          (_list, ConventionReply.stalled),
        ],
      );
      await _pickPhoto(app);
      await app.tap("edit-save");
      await tester.enterText(_key("edit-name"), "Bravo");
      app.network.releaseSuit(0, _rows([_fursuit(photo: "2")]));
      await app.settle();

      expect(_key("edit-banner"), findsNothing);
      expect(_key("edit-photo-preview"), findsNothing);
      expect(find.text(FursuitStrings.suitSaved), findsNothing);
      expect(_text(tester, "edit-name"), "Bravo");
      expect(_buttonEnabled(tester, "edit-save"), isTrue);
      expect(_writes(app), [_replacePhoto]);
    });

    testWidgets("after a lost photo response, a new saved photo ends the "
        "warning, and the same saved photo keeps it", (tester) async {
      final app = await _openEdit(
        tester,
        lists: 2,
        photoSource: FakePhotoSource()..results.add(_photo),
        later: [
          (_replacePhoto, ConventionReply.brokenConnection),
          (_list, _rows([_fursuit()])),
          (_list, _rows([_fursuit(photo: "2")])),
        ],
      );
      await _pickPhoto(app);
      await app.tap("edit-save");
      expect(find.text(FursuitStrings.writeUnknownOutcome), findsOneWidget);
      expect(_key("edit-photo-preview"), findsOneWidget);
      expect(_buttonEnabled(tester, "edit-save"), isTrue);

      await tester.tap(find.text(FursuitStrings.checkAgain));
      await app.settle();

      expect(_key("edit-banner"), findsNothing);
      expect(_key("edit-photo-preview"), findsNothing);
      expect(find.text(FursuitStrings.suitSaved), findsOneWidget);
      expect(_buttonEnabled(tester, "edit-save"), isFalse);
      expect(_writes(app), [_replacePhoto]);
    });

    testWidgets("Save changes stays off while the picker loads a photo, so no "
        "save can drop it", (tester) async {
      final photos = _SlowPhotoSource();
      final app = await _openEdit(tester, photoSource: photos);
      await tester.enterText(_key("edit-name"), "Bravo");
      await _pickPhoto(app);
      expect(_buttonEnabled(tester, "edit-save"), isFalse);

      photos.answer.complete(_photo);
      await app.settle();
      expect(_key("edit-photo-preview"), findsOneWidget);
      expect(_buttonEnabled(tester, "edit-save"), isTrue);
    });

    testWidgets("another active convention keeps the form and the save that "
        "runs", (tester) async {
      final saved = _fursuit(name: "Bravo");
      final app = await _openEdit(
        tester,
        photoSource: FakePhotoSource()..results.add(_photo),
        later: [
          (_update, ConventionReply.stalled),
          (_replacePhoto, ConventionReply(body: saved)),
        ],
      );
      await tester.enterText(_key("edit-name"), "Bravo");
      await _pickPhoto(app);
      await app.tap("edit-save");

      // The player changed the convention on another device.
      app.network.enqueueSelection(
        ConventionReply.selection(
          enrollmentJson(convention: conventionJson(id: 11, name: "Next Con")),
        ),
      );
      await app.container.read(entryControllerProvider.notifier).refreshHome();
      await app.settle();
      expect(
        _count(app, "GET /api/conventions/11/fursuit-activations/"),
        greaterThan(0),
      );
      expect(_key("edit-photo-preview"), findsOneWidget);

      app.network.releaseSuit(0, ConventionReply(body: saved));
      await app.settle();
      expect(_writes(app), [_update, _replacePhoto]);
      expect(find.text(FursuitStrings.suitSaved), findsOneWidget);
      expect(_top(app), AppPaths.suit(5));
    });

    testWidgets("when the active convention changed and only the text saved, "
        "the suit screen below shows the saved text", (tester) async {
      final saved = _fursuit(name: "Bravo");
      final app = await _openEdit(
        tester,
        // Two reads on open, and two for the next convention.
        photoSource: FakePhotoSource()..results.add(_photo),
        later: [
          (_update, ConventionReply.stalled),
          (_replacePhoto, const ConventionReply(status: 500)),
          for (var i = 0; i < 4; i++) (_list, _rows([saved])),
        ],
      );
      await tester.enterText(_key("edit-name"), "Bravo");
      await _pickPhoto(app);
      await app.tap("edit-save");
      app.network.enqueueSelection(
        ConventionReply.selection(
          enrollmentJson(convention: conventionJson(id: 11, name: "Next Con")),
        ),
      );
      await app.container.read(entryControllerProvider.notifier).refreshHome();
      await app.settle();
      app.network.releaseSuit(0, ConventionReply(body: saved));
      await app.settle();
      expect(find.text(FursuitStrings.onlyPhotoNotSaved), findsOneWidget);

      await tester.pageBack();
      await app.settle();
      expect(
        find.text(FursuitStrings.atConvention("Next Con")),
        findsOneWidget,
      );
      expect(tester.widget<Text>(_key("suit-name")).data, "Bravo");
    });

    testWidgets("a failed text request says why, keeps the form, and sends no "
        "photo", (tester) async {
      final app = await _openEdit(
        tester,
        photoSource: FakePhotoSource()..results.add(_photo),
        later: [(_update, const ConventionReply(status: 403))],
      );
      await tester.enterText(_key("edit-name"), "Bravo");
      await _pickPhoto(app);
      await app.tap("edit-save");

      expect(find.text(FursuitStrings.notEligible), findsOneWidget);
      expect(_text(tester, "edit-name"), "Bravo");
      expect(_writes(app), [_update]);
    });

    testWidgets("Back discards the changes with no question, and does nothing "
        "while a save runs", (tester) async {
      final app = await _openEdit(
        tester,
        later: [(_update, ConventionReply.stalled)],
      );
      await tester.enterText(_key("edit-name"), "Bravo");
      await tester.pageBack();
      await app.settle();
      expect(_top(app), AppPaths.suit(5));
      expect(find.byType(AlertDialog), findsNothing);
      expect(_writes(app), isEmpty);

      await app.tap("suit-edit");
      expect(_text(tester, "edit-name"), "Alpha");
      await tester.enterText(_key("edit-name"), "Bravo");
      await app.tap("edit-save");
      await tester.pageBack();
      await tester.binding.handlePopRoute();
      await app.settle();
      expect(_top(app), AppPaths.editSuit(5));

      app.network.releaseSuit(
        0,
        ConventionReply(body: _fursuit(name: "Bravo")),
      );
      await app.settle();
      expect(_top(app), AppPaths.suit(5));
    });

    testWidgets("a read while the form is open updates only the parts that "
        "the owner did not change", (tester) async {
      final app = await _openEdit(
        tester,
        lists: 2,
        later: [
          (_list, _rows([_fursuit(name: "Charlie", bio: "New bio.")])),
        ],
      );
      await tester.enterText(_key("edit-name"), "Bravo");
      app.container.read(foregroundSignalProvider.notifier).fire();
      await app.settle();

      expect(_text(tester, "edit-name"), "Bravo");
      expect(_text(tester, "edit-bio"), "New bio.");
    });

    testWidgets("Save changes stays off while another change of the suit "
        "runs", (tester) async {
      final app = await _openSuit(
        tester,
        later: [
          (_update, ConventionReply.stalled),
          (_update, ConventionReply(body: _fursuit(name: "Bravo"))),
        ],
      );
      await app.tap("suit-approval");
      await app.tap("suit-edit");
      await tester.enterText(_key("edit-name"), "Bravo");
      await tester.pump();
      expect(_buttonEnabled(tester, "edit-save"), isFalse);

      app.network.releaseSuit(0, ConventionReply(body: _fursuit()));
      await app.settle();
      expect(_buttonEnabled(tester, "edit-save"), isTrue);
    });

    testWidgets("the forms cover the navigation bar, and the suit screen "
        "shows it", (tester) async {
      final app = await _openSuit(tester);
      final bar = _key("home-bar").hitTestable();
      expect(bar, findsOneWidget);

      await app.tap("suit-edit");
      expect(bar, findsNothing);
      await tester.pageBack();
      await app.settle();
      expect(bar, findsOneWidget);

      await tester.pageBack();
      await app.settle();
      await app.tap("suits-register");
      expect(bar, findsNothing);
      await tester.tap(find.byType(CloseButton));
      await app.settle();
      expect(_top(app), AppPaths.suits);
      expect(bar, findsOneWidget);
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
        later: [(_update, ConventionReply(body: _fursuit(mode: "automatic")))],
        summaries: List.filled(6, counts),
      );
      expect(find.text(ReviewStrings.manualHelp), findsOneWidget);
      expect(find.text(ReviewStrings.waiting(2)), findsOneWidget);

      await app.tap("suit-approval");

      final patch = app.network.suitRequests.singleWhere(
        (item) => item.request == _update,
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
        later: [(_update, ConventionReply.brokenConnection)],
      );
      final reads = _count(app, _list);

      await app.tap("suit-approval");

      expect(_switchValue(tester, "suit-approval"), isFalse);
      expect(_count(app, _update), 1);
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
          (_update, ConventionReply.brokenConnection),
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

  group("suit list", () {
    testWidgets("the line above the cards counts the suits and those that "
        "participate, and both add controls open the add form", (tester) async {
      final network = ScriptedNetwork([200]);
      for (var i = 0; i < 4; i++) {
        network
          ..enqueueSuit(
            _list,
            _rows([_fursuit(), _fursuit(id: 6, name: "Bravo")]),
          )
          ..enqueueSuit(_activations, _rows([_activation()]));
      }
      final app = await _openSuits(tester, network);

      expect(find.text("2 suits, 1 participating at Test Con"), findsOneWidget);
      expect(
        tester.getTopLeft(_key("suits-add-card")).dy,
        greaterThan(tester.getBottomLeft(_key("suit-row-6")).dy),
      );
      for (final control in ["suits-register", "suits-add-card"]) {
        await app.tap(control);
        expect(_top(app), AppPaths.registerSuit);
        await tester.tap(find.byType(CloseButton));
        await app.settle();
        expect(_top(app), AppPaths.suits);
      }
    });

    testWidgets("a suit that the server does not allow does not count as "
        "participating", (tester) async {
      final network = ScriptedNetwork([200])
        ..enqueueSuit(_list, _rows([_fursuit()]))
        ..enqueueSuit(_activations, _rows([_activation(eligible: false)]));
      await _openSuits(tester, network);

      expect(find.text("1 suit, 0 participating at Test Con"), findsOneWidget);
    });

    testWidgets("an empty list shows only the empty state with its action", (
      tester,
    ) async {
      await _openSuits(tester, ScriptedNetwork([200]));

      expect(_key("suits-empty"), findsOneWidget);
      expect(_key("suits-register"), findsOneWidget);
      expect(_key("suits-summary"), findsNothing);
      expect(_key("suits-add-card"), findsNothing);
    });
  });

  group("counts (#647)", () {
    /// The stat with [label] and [value] inside the widget with [key].
    Finder stat(String key, String label, String value) => find.descendant(
      of: _key(key),
      matching: find.byWidgetPredicate(
        (widget) =>
            widget is Stat && widget.label == label && widget.value == value,
      ),
    );

    testWidgets("the card and the suit screen show the counts, and zero shows "
        "as 0", (tester) async {
      final now = DateTime.now();
      final last = DateTime(now.year, 1, 1, 19, 30);
      final rows = _rows([
        _statsJson(catches: 3, last: last),
        _statsJson(id: 6, catches: 9, sessions: 9, last: last),
      ]);
      final app = await _openSuit(
        tester,
        later: [(_stats, rows), (_stats, rows)],
      );

      expect(stat("suit-detail", "Catches", "3"), findsOneWidget);
      expect(stat("suit-detail", "Sessions", "0"), findsOneWidget);
      expect(stat("suit-detail", "Last out", "Jan 1"), findsOneWidget);

      await tester.pageBack();
      await app.settle();
      expect(stat("suit-row-5", "Catches", "3"), findsOneWidget);
      expect(
        stat("suit-row-5", "Last session", "Jan 1, 7:30 PM"),
        findsOneWidget,
      );
    });

    testWidgets("a date in another year shows the year", (tester) async {
      final rows = _rows([
        _statsJson(sessions: 1, last: DateTime(2024, 12, 5)),
      ]);
      await _openSuit(tester, later: [(_stats, rows), (_stats, rows)]);

      expect(stat("suit-detail", "Last out", "Dec 5, 2024"), findsOneWidget);
    });

    testWidgets("a count that loads, a count that failed, and a suit that was "
        "never out each show a dash with their own screen reader text", (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      Finder dashes() => find.descendant(
        of: _key("suit-detail"),
        matching: find.text(Stat.dash),
      );
      final app = await _openSuit(
        tester,
        later: [
          (_stats, ConventionReply.stalled),
          (_stats, ConventionReply.stalled),
          (_stats, _rows([_statsJson()])),
        ],
      );
      expect(dashes(), findsNWidgets(3));
      expect(find.bySemanticsLabel("Catches, Loading"), findsOneWidget);
      expect(find.bySemanticsLabel("Last out, Loading"), findsOneWidget);

      // The failed read shows no banner, and the switches work.
      app.network.releaseSuit(1, const ConventionReply(status: 500));
      await app.settle();
      expect(dashes(), findsNWidgets(3));
      for (final label in ["Catches", "Sessions", "Last out"]) {
        expect(find.bySemanticsLabel("$label, Not available"), findsOneWidget);
      }
      expect(_key("suits-banner"), findsNothing);
      expect(_switchEnabled(tester, "suit-participation"), isTrue);

      await tester.fling(_key("suit-name"), const Offset(0, 500), 1000);
      await app.settle();
      expect(dashes(), findsOneWidget);
      expect(find.bySemanticsLabel("Catches, 0"), findsOneWidget);
      expect(find.bySemanticsLabel("Sessions, 0"), findsOneWidget);
      expect(find.bySemanticsLabel("Last out, Never"), findsOneWidget);

      // The answer to the first read comes last, and the app drops it.
      app.network.releaseSuit(0, _rows([_statsJson(catches: 7)]));
      await app.settle();
      expect(find.bySemanticsLabel("Catches, 0"), findsOneWidget);
      semantics.dispose();
    });

    testWidgets("the counts read again after a confirmed session change and "
        "on a return to the app, and a failed read keeps them", (tester) async {
      final app = await _openSuit(
        tester,
        activation: [_activation()],
        later: [
          (_stats, _rows([_statsJson()])),
          (_stats, _rows([_statsJson()])),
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
          (_stats, _rows([_statsJson(sessions: 1, last: DateTime.now())])),
          (_stats, const ConventionReply(status: 500)),
          (_session, ConventionReply.brokenConnection),
        ],
      );
      expect(stat("suit-detail", "Sessions", "0"), findsOneWidget);
      final reads = _count(app, _stats);

      await app.tap("suit-session");
      expect(_count(app, _stats), reads + 1);
      expect(stat("suit-detail", "Sessions", "1"), findsOneWidget);

      app.container.read(foregroundSignalProvider.notifier).fire();
      await app.settle();
      expect(_count(app, _stats), reads + 2);
      expect(stat("suit-detail", "Sessions", "1"), findsOneWidget);

      // A change with no answer is not confirmed.
      await app.tap("suit-session");
      expect(_count(app, _stats), reads + 2);
    });

    testWidgets("a session that is confirmed after the owner went back still "
        "updates the counts of the list", (tester) async {
      final now = DateTime.now();
      final app = await _openSuit(
        tester,
        activation: [_activation()],
        later: [
          (_stats, _rows([_statsJson()])),
          (_stats, _rows([_statsJson()])),
          (_session, ConventionReply.stalled),
          (
            _stats,
            _rows([_statsJson(sessions: 1, last: DateTime(now.year, 1, 1, 9))]),
          ),
        ],
      );
      final reads = _count(app, _stats);
      await app.tap("suit-session");
      await tester.pageBack();
      await app.settle();
      expect(_top(app), AppPaths.suits);

      app.network.releaseSuit(
        0,
        ConventionReply(
          body: _sessionJson(
            active: false,
            ended: DateTime.now(),
            reason: "owner",
          ),
        ),
      );
      await app.settle();

      expect(_count(app, _stats), reads + 1);
      expect(
        stat("suit-row-5", "Last session", "Jan 1, 9:00 AM"),
        findsOneWidget,
      );
    });

    testWidgets("times follow the 24-hour setting of the phone", (
      tester,
    ) async {
      tester.platformDispatcher.alwaysUse24HourFormatTestValue = true;
      addTearDown(tester.platformDispatcher.clearAlwaysUse24HourTestValue);
      final last = DateTime(DateTime.now().year, 1, 1, 19, 30);
      final rows = _rows([_statsJson(sessions: 1, last: last)]);
      final app = await _openSuit(
        tester,
        activation: [
          _activation(
            session: _sessionJson(
              active: false,
              started: last.subtract(const Duration(hours: 12)),
              expires: last,
              ended: last,
              reason: "expired",
            ),
          ),
        ],
        later: [(_stats, rows), (_stats, rows)],
      );
      expect(
        tester.widget<Text>(_key("suit-session-note")).data,
        contains("19:30"),
      );
      await tester.pageBack();
      await app.settle();
      expect(
        stat("suit-row-5", "Last session", "Jan 1, 19:30"),
        findsOneWidget,
      );
    });

    testWidgets("the counts read again when the owner comes back to the "
        "section", (tester) async {
      final network = ScriptedNetwork([200])
        ..enqueueSuit(_list, _rows([_fursuit()]))
        ..enqueueSuit(_stats, _rows([_statsJson()]))
        ..enqueueSuit(_stats, _rows([_statsJson(catches: 1)]));
      final app = await _openSuits(tester, network);
      expect(stat("suit-row-5", "Catches", "0"), findsOneWidget);

      await app.tap("nav-requests");
      await app.tap("nav-suits");
      expect(stat("suit-row-5", "Catches", "1"), findsOneWidget);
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
      _expectBadge(FursuitStrings.badgeParticipating);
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
          contains(FursuitStrings.participationHelp),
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
        // The home of the second player and then the suit list read it.
        ..enqueueSuit(_list, _rows([_fursuit(id: 6, name: "Bravo")]))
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
    });

    testWidgets("the edit form sets and clears a bio, sends only the bio, and "
        "shows an inline error", (tester) async {
      final app = await _openSuit(tester);
      expect(_key("suit-bio"), findsNothing);

      // The first try gets a field error.
      app.network
        ..enqueueSuit(
          _update,
          const ConventionReply(
            status: 400,
            body: '{"bio": ["Enter plain text for the bio."]}',
          ),
        )
        ..enqueueSuit(
          _update,
          ConventionReply(body: _fursuit(bio: "Coffee-powered lynx.")),
        );
      await app.tap("suit-edit");
      expect(find.text(FursuitStrings.bioClearHint), findsNothing);
      await tester.enterText(_key("edit-bio"), "A" * 310);
      await app.settle();
      expect(find.text("300/300"), findsOneWidget);
      await tester.enterText(_key("edit-bio"), "Coffee-powered lynx.");
      await app.tap("edit-save");
      expect(find.text("Enter plain text for the bio."), findsOneWidget);

      await app.tap("edit-save");
      expect(find.text(FursuitStrings.suitSaved), findsOneWidget);
      expect(
        tester.widget<Text>(_key("suit-bio")).data,
        "Coffee-powered lynx.",
      );

      // An empty bio clears the saved one.
      app.network.enqueueSuit(_update, ConventionReply(body: _fursuit()));
      await app.tap("suit-edit");
      expect(find.text(FursuitStrings.bioClearHint), findsOneWidget);
      await tester.enterText(_key("edit-bio"), "");
      await app.tap("edit-save");

      expect(_updates(app).last, {"bio": ""});
      expect(find.text(FursuitStrings.suitSaved), findsOneWidget);
      expect(_key("suit-bio"), findsNothing);
    });

    testWidgets("a bio field error restarts an overlapped read so expiry "
        "polling resumes (#574)", (tester) async {
      final app = await _openSuit(
        tester,
        lists: 2,
        later: [
          (_list, ConventionReply.stalled),
          (
            _update,
            const ConventionReply(
              status: 400,
              body: '{"bio": ["Enter plain text for the bio."]}',
            ),
          ),
          (_list, _rows([_fursuit()])),
        ],
      );
      final readsBefore = _count(app, _list);

      await app.tap("suit-edit");
      await tester.enterText(_key("edit-bio"), "Bad\tbio");

      // Start a refresh read that stalls in flight, then submit a bio edit
      // that fails with a field error while that read is running.
      unawaited(
        app.container.read(suitsControllerProvider(10).notifier).read(),
      );
      await tester.pump();
      expect(_count(app, _list), readsBefore + 1);

      await app.tap("edit-save");
      expect(find.text("Enter plain text for the bio."), findsOneWidget);
      // The overlapped read was dropped, so a fresh read replaces it.
      expect(_count(app, _list), readsBefore + 2);
      app.network.releaseSuit(0, _rows([_fursuit()]));
      await app.settle();
    });
  });
}
