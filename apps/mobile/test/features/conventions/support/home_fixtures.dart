import "dart:convert";

import "package:flutter_test/flutter_test.dart";
import "package:material_ui/material_ui.dart";
import "package:tailtag_mobile/core/auth/auth_state.dart";

import "../../../support/app_test_support.dart";
import "../../../support/auth_test_support.dart";

/// The path of the catch history.
const homeCatches = "/api/catches/";

/// The path of the pending summary.
const homeSummary = "/api/catches/incoming-requests/summary/";

/// The path of the suit list.
const homeSuits = "/api/fursuits/";

/// The path of the suits at convention 10.
const homeActivations = "/api/conventions/10/fursuit-activations/";

/// An active convention in New York with an open review window, now on day 2
/// of 4 there. The tests use the standard UTC-5 offset for the whole year.
String runningConvention({String name = "Test Con", String status = "active"}) {
  final today = DateTime.now().toUtc().subtract(const Duration(hours: 5));
  String day(int fromToday) => DateTime.utc(
    today.year,
    today.month,
    today.day + fromToday,
  ).toIso8601String().split("T").first;
  return conventionJson(
    name: name,
    status: status,
    start: day(-1),
    end: day(2),
    reviewOpen: true,
    deadlineAt: "${day(5)}T05:00:00Z",
    deadlineDate: day(5),
  );
}

/// A caught suit in the server's response shape.
String caughtJson(
  int id, {
  String? name,
  bool available = true,
  String bio = "",
}) =>
    '{"id": $id, "fursuit": {"id": ${id + 100}, "available": $available, '
    '"name": ${available ? jsonEncode(name ?? "Caught $id") : "null"}, '
    '"bio": ${available ? jsonEncode(bio) : "null"}, '
    '"photo_url": ${available ? '"https://media.test/$id.jpg"' : "null"}}, '
    '"convention": {"id": 10, "name": "Test Con"}, '
    '"caught_at": "2026-11-09T15:00:00Z"}';

/// A page of the catch history with [count] catches in all.
ConventionReply catchesReply(List<String> items, {int? count}) =>
    ConventionReply(
      body:
          '{"catch_count": ${count ?? items.length}, "next": null, '
          '"previous": null, "results": [${items.join(", ")}]}',
    );

/// A pending summary of [count] requests.
ConventionReply summaryReply(int count) =>
    ConventionReply(body: '{"pending_count": $count, "fursuits": []}');

/// An owned suit in the server's response shape.
String suitJson(int id, {String? name}) =>
    '{"id": $id, "tailtag_id": "00000000-0000-4000-8000-00000000000$id", '
    '"name": ${jsonEncode(name ?? "Suit $id")}, "bio": "", '
    '"photo_url": "https://media.test/suit-$id.jpg", '
    '"is_enabled": true, "catch_approval_mode": "manual"}';

/// The participation of suit [id] at convention 10.
String activationJson(int id, {bool eligible = true}) =>
    '{"fursuit_id": $id, "convention_id": 10, "is_active": true, '
    '"is_eligible": $eligible, "activated_at": "2026-11-01T12:00:00Z", '
    '"deactivated_at": null, "catch_session": null}';

/// A network whose player is at [convention], or at [runningConvention].
ScriptedNetwork homeNetwork({String? convention}) {
  final network = ScriptedNetwork([200]);
  for (var i = 0; i < 6; i++) {
    network.enqueueSelection(
      ConventionReply.selection(
        enrollmentJson(convention: convention ?? runningConvention()),
      ),
    );
  }
  return network;
}

/// Queues a home with 12 catches in all, two suits of which one participates,
/// and three requests to review.
void fillHome(ScriptedNetwork network) => network
  ..enqueueHome(
    homeCatches,
    catchesReply([
      caughtJson(1, name: "Midnight Velvet", bio: "Coffee-powered lynx."),
      caughtJson(2, available: false),
      caughtJson(3),
    ], count: 12),
  )
  ..enqueueHome(homeSummary, summaryReply(3))
  ..enqueueHome(homeSuits, ConventionReply.list([suitJson(5), suitJson(6)]))
  ..enqueueHome(homeActivations, ConventionReply.list([activationJson(5)]))
  ..enqueueCatch("GET $homeSummary", summaryReply(4));

/// The filled home on a phone 360 px wide.
Future<AppHarness> openHomeOnPhone(
  WidgetTester tester, {
  Brightness brightness = Brightness.light,
  double textScale = 1,
  bool fill = true,
  double height = 3600,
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
  final network = homeNetwork(
    convention: runningConvention(name: "Midwest FurFest Winter Gathering"),
  );
  if (fill) {
    fillHome(network);
  }
  network
    ..enqueueConventions(
      ConventionReply.list([
        conventionJson(name: "Midwest FurFest Winter Gathering"),
        conventionJson(id: 11, name: "Anthrocon"),
      ]),
    )
    ..enqueueEnrollments(ConventionReply.list([enrollmentJson()]));
  return await pumpApp(
    tester,
    session: FakeAuthSession(initial: const AuthSignedIn()),
    network: network,
  );
}

/// Each screen, by whether the home has data and how to open the screen.
final homeScreens = <String, (bool, Future<void> Function(AppHarness app))>{
  "home": (true, (app) async {}),
  "empty home": (false, (app) async {}),
  "picker": (true, (app) => app.tap("convention-change")),
};
