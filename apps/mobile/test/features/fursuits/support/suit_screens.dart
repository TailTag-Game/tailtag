import "package:flutter_test/flutter_test.dart";
import "package:material_ui/material_ui.dart";
import "package:tailtag_mobile/core/auth/auth_state.dart";
import "package:tailtag_mobile/core/fursuits/fursuit.dart";

import "../../../support/app_test_support.dart";
import "../../../support/auth_test_support.dart";
import "../tag_badge_test.dart" show fakePayload;

const _photo = PickedPhoto(bytes: [0xFF, 0xD8, 0xFF, 0xD9], name: "suit.jpg");

/// When the suit was last out. The year is not the current one, so the date
/// has its longest form.
final DateTime _lastOut = DateTime(2024, 12, 25, 22, 30);

/// The app on the suit list, on a phone 360 px wide. The suit has a bio, and
/// its last catch session timed out.
Future<AppHarness> openSuitsOnPhone(
  WidgetTester tester, {
  Brightness brightness = Brightness.light,
  double textScale = 1,
  double height = 2600,
}) async {
  tester.view
    ..devicePixelRatio = 1
    ..physicalSize = Size(360, height);
  tester.platformDispatcher
    ..platformBrightnessTestValue = brightness
    ..textScaleFactorTestValue = textScale;
  addTearDown(() {
    tester.view.reset();
    tester.platformDispatcher
      ..clearPlatformBrightnessTestValue()
      ..clearTextScaleFactorTestValue();
  });
  final expired = DateTime.now().toUtc().subtract(const Duration(days: 2));
  final started = expired.subtract(const Duration(hours: 12));
  const suit =
      '{"id": 5, "tailtag_id": "00000000-0000-4000-8000-000000000005", '
      '"name": "Midnight Velvet", "bio": "Coffee-powered lynx.", '
      '"photo_url": "https://media.test/5.jpg", '
      '"is_enabled": true, "catch_approval_mode": "manual"}';
  final activation =
      '{"fursuit_id": 5, "convention_id": 10, "is_active": true, '
      '"is_eligible": true, "activated_at": "2026-11-14T10:00:00Z", '
      '"deactivated_at": null, "catch_session": '
      '{"fursuit_id": 5, "convention_id": 10, "is_active": false, '
      '"started_at": "${started.toIso8601String()}", '
      '"expires_at": "${expired.toIso8601String()}", '
      '"ended_at": "${expired.toIso8601String()}", '
      '"end_reason": "expired"}}';
  final stats =
      '{"fursuit_id": 5, "catch_count": 24, "session_count": 3, '
      '"last_session_started_at": "${_lastOut.toUtc().toIso8601String()}"}';
  final network = ScriptedNetwork([200]);
  for (var i = 0; i < 6; i++) {
    network
      ..enqueueSuit("GET /api/fursuits/", ConventionReply.list([suit]))
      ..enqueueSuit(
        "GET /api/conventions/10/fursuit-activations/",
        ConventionReply.list([activation]),
      )
      ..enqueueSuit("GET /api/fursuits/stats/", ConventionReply.list([stats]));
  }
  network.enqueueSuit(
    "GET /api/fursuits/5/tag/",
    const ConventionReply(
      body:
          '{"fursuit_id": 5, "state": "current", "tag_version": 1, '
          '"payload": "$fakePayload"}',
    ),
  );
  final app = await pumpApp(
    tester,
    session: FakeAuthSession(initial: const AuthSignedIn()),
    network: network,
    photoSource: FakePhotoSource()..results.add(_photo),
  );
  await app.tap("nav-suits");
  expect(find.byKey(const Key("suit-row-5")), findsOneWidget);
  return app;
}

/// Each screen of the feature, by how to open it from the suit list.
final Map<String, Future<void> Function(AppHarness app)> suitScreens = {
  "suit list": (app) async {},
  "add form": (app) => app.tap("suits-register"),
  "add form with a photo": (app) async {
    await app.tap("suits-register");
    await app.tap("register-photo");
    await app.tap("photo-choose");
  },
  "suit detail": (app) => app.tap("suit-row-5"),
  "edit form": (app) async {
    await app.tap("suit-row-5");
    await app.tap("suit-edit");
  },
  "TailTag screen": (app) => app.tap("suit-qr-5"),
};
