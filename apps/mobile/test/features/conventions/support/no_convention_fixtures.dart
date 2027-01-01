import "package:flutter_test/flutter_test.dart";
import "package:material_ui/material_ui.dart";
import "package:tailtag_mobile/core/auth/auth_state.dart";

import "../../../support/app_test_support.dart";
import "../../../support/auth_test_support.dart";
import "../../fursuits/tag_badge_test.dart" show fakePayload;
import "home_fixtures.dart";

/// Two joined conventions, of which none is selected.
ConventionReply joinedConventions() => ConventionReply.list([
  enrollmentJson(convention: conventionJson(reviewOpen: true), selected: false),
  enrollmentJson(
    id: 8,
    convention: conventionJson(id: 11, name: "Older Con", reviewOpen: true),
    selected: false,
  ),
]);

/// A request of the player in the server's response shape.
String sentJson(int id, {int conventionId = 10, String state = "pending"}) =>
    '{"id": $id, "fursuit": {"id": ${id + 100}, '
    '"tailtag_id": "00000000-0000-4000-8000-000000000005", '
    '"available": true, "name": "Sent $id", '
    '"photo_url": "https://media.test/$id.jpg"}, '
    '"convention_id": $conventionId, "state": "$state", '
    '"requested_at": "2026-11-09T15:00:00Z", '
    '"review_deadline_at": "2026-11-13T05:00:00Z"}';

/// A request on suit 5 of the player in the server's response shape.
String receivedJson(
  int id, {
  int conventionId = 10,
  String state = "pending",
}) =>
    '{"id": $id, "fursuit": {"id": 5, '
    '"tailtag_id": "00000000-0000-4000-8000-000000000005", '
    '"available": true, "name": "Suit 5", '
    '"photo_url": "https://media.test/5.jpg"}, '
    '"convention_id": $conventionId, "player": {"available": true, '
    '"display_name": "Sam", "handle": "sam"}, "state": "$state", '
    '"requested_at": "2026-11-09T15:00:00Z", "undo_available_until": null, '
    '"prior_decline_count": 0, "player_blocked": false, '
    '"approval_paused": false, '
    '"review_deadline_at": "2026-11-13T05:00:00Z"}';

/// A list of requests.
ConventionReply requestsReply(List<String> items) =>
    ConventionReply(body: '{"results": [${items.join(", ")}]}');

/// The current tag of suit 5.
const ConventionReply tagReply = ConventionReply(
  body:
      '{"fursuit_id": 5, "state": "current", "tag_version": 1, '
      '"payload": "$fakePayload"}',
);

/// A network whose player has no selected convention. With [joined] true, the
/// player joined two conventions, has catches at both, and owns two suits.
ScriptedNetwork noConventionNetwork({bool joined = true}) {
  final network = ScriptedNetwork([200]);
  for (var i = 0; i < 6; i++) {
    network.enqueueSelection(ConventionReply.selection(null));
  }
  if (!joined) {
    return network;
  }
  final suits = ConventionReply.list([suitJson(5), suitJson(6)]);
  // The test network answers the first suit read of each test as a read of
  // the normal home.
  network.enqueueHome(homeSuits, suits);
  for (var i = 0; i < 6; i++) {
    network
      ..enqueueEnrollments(joinedConventions())
      ..enqueueSuit("GET $homeSuits", suits)
      ..enqueueCatch("GET $homeSummary", summaryReply(4))
      ..enqueueCatch(
        "GET $homeCatches",
        catchesReply([caughtJson(1, name: "Midnight Velvet"), caughtJson(2)]),
      );
  }
  return network..enqueueSuit("GET /api/fursuits/5/tag/", tagReply);
}

/// The home with no convention in a window of [size], in logical pixels.
Future<AppHarness> openNoConvention(
  WidgetTester tester, {
  ScriptedNetwork? network,
  Brightness brightness = Brightness.light,
  double textScale = 1,
  Size size = const Size(400, 2400),
}) async {
  tester.view
    ..devicePixelRatio = 1
    ..physicalSize = size;
  tester.platformDispatcher
    ..platformBrightnessTestValue = brightness
    ..textScaleFactorTestValue = textScale;
  addTearDown(() {
    tester.view.reset();
    tester.platformDispatcher
      ..clearPlatformBrightnessTestValue()
      ..clearTextScaleFactorTestValue();
  });
  return await pumpApp(
    tester,
    session: FakeAuthSession(initial: const AuthSignedIn()),
    network: network ?? noConventionNetwork(),
  );
}

/// Each screen that differs with no convention, by whether the player joined
/// conventions and how to open the screen from the home.
final noConventionScreens =
    <String, (bool, Future<void> Function(AppHarness app))>{
      "home": (false, (app) async {}),
      "home with a failed refresh": (
        false,
        (app) async {
          app.network.enqueueProfile(ProfileReply.brokenConnection);
          await app.tap("nav-home");
          expect(find.byKey(const Key("convention-home-banner")), findsOne);
        },
      ),
      "picker": (false, (app) => app.tap("convention-choose")),
      "catch list": (true, (app) => app.tap("nav-catches")),
      "empty catch list": (false, (app) => app.tap("nav-catches")),
      "empty sent list": (false, (app) => app.tap("nav-requests")),
      "suit list": (true, (app) => app.tap("nav-suits")),
      "suit screen": (
        true,
        (app) async {
          await app.tap("nav-suits");
          await app.tap("suit-row-5");
        },
      ),
      "tag screen": (
        true,
        (app) async {
          await app.tap("nav-suits");
          await app.tap("suit-qr-5");
        },
      ),
    };
