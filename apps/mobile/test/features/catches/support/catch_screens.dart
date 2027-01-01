import "dart:convert";

import "package:flutter_test/flutter_test.dart";
import "package:material_ui/material_ui.dart";
import "package:tailtag_mobile/core/auth/auth_state.dart";
import "package:tailtag_mobile/core/session/foreground_signal.dart";

import "../../../support/app_test_support.dart";
import "../../../support/auth_test_support.dart";

const _history = "GET /api/catches/";
const _name = "Midnight Velvet";
const _bio = "Coffee-powered lynx. High fives welcome!";

/// A token-shaped payload built at runtime, so no token literal sits in the
/// repository (#511 G14).
final String _payload = "https://tailtag.app/t#${"Z" * 43}";

String _caught(int id, {bool available = true, String name = _name}) =>
    '{"id": $id, "fursuit": {"id": ${id + 100}, "available": $available, '
    '"name": ${available ? jsonEncode(name) : "null"}, '
    '"bio": ${available ? jsonEncode(_bio) : "null"}, '
    '"photo_url": ${available ? '"https://media.test/$id.jpg"' : "null"}}, '
    '"convention": {"id": 10, "name": "Midwest FurFest Winter Gathering"}, '
    '"caught_at": "2026-11-09T15:00:00Z"}';

ConventionReply _page(List<String> items, {bool next = false}) {
  final link = next ? '"https://dev.tailtag.app/api/catches/?page=2"' : "null";
  return ConventionReply(
    body:
        '{"catch_count": 12, "next": $link, "previous": null, '
        '"results": [${items.join(", ")}]}',
  );
}

/// What a scan answers on the submission.
enum ScanAnswer {
  /// A new request that waits.
  sent(201, '"outcome": "pending"', state: "pending"),

  /// Automatic approval made a catch.
  caught(201, '"outcome": "approved"', state: "approved"),

  /// A request already waits.
  alreadySent(200, '"outcome": "already_pending"', state: "pending"),

  /// The suit is already in the collection.
  alreadyCaught(200, '"outcome": "already_caught"', state: "approved"),

  /// The neutral refusal.
  refused(404, '"code": "catch_target_unavailable", "detail": "x"'),

  /// No definite answer.
  unknown(500, '"code": "x", "detail": "x"'),

  /// An answer that the app does not know.
  failed(409, '"code": "surprise", "detail": "x"');

  new(this._status, this._fields, {this._state});

  final int _status;
  final String _fields;
  final String? _state;

  /// The response of the server.
  ConventionReply get reply => ConventionReply(
    status: _status,
    body: _state == null
        ? "{$_fields}"
        : '{$_fields, "catch": null, "request": {"id": 31, "fursuit": '
              '{"id": 5, "tailtag_id": "00000000-0000-4000-8000-000000000005", '
              '"available": true, "name": "$_name", '
              '"photo_url": "https://media.test/5.jpg"}, "convention_id": 10, '
              '"state": "$_state", "requested_at": "2026-11-09T15:00:00Z", '
              '"review_deadline_at": "2026-11-13T05:00:00Z"}}',
  );
}

/// The submission of a scan.
const submitRequest = "POST /api/catches/requests/";

/// The app on its home, on a phone 360 px wide unless [size] says more. The
/// first catch has the name [suitName]. The next page of the catch list fails.
/// With no [answer], the submission waits for a reply.
Future<(AppHarness, FakeQrScanners)> openCatchesOnPhone(
  WidgetTester tester, {
  Brightness brightness = Brightness.light,
  double textScale = 1,
  Size size = const Size(360, 2600),
  ScanAnswer? answer = ScanAnswer.sent,
  String suitName = _name,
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
  final convention = conventionJson(
    name: "Midwest FurFest Winter Gathering",
    reviewOpen: true,
  );
  final network =
      ScriptedNetwork.withConventions(
          [200],
          const [],
          selections: [
            ConventionReply.selection(enrollmentJson(convention: convention)),
          ],
        )
        ..enqueueCatch(
          _history,
          _page([
            _caught(1, name: suitName),
            _caught(2, available: false),
            _caught(3),
          ], next: true),
        )
        ..enqueueCatch(_history, const ConventionReply(status: 500))
        ..enqueueCatch(
          "POST /api/catches/preview/",
          ConventionReply(
            body:
                '{"fursuit": {"id": 5, '
                '"tailtag_id": "00000000-0000-4000-8000-000000000005", '
                '"name": "$_name", "bio": ${jsonEncode(_bio)}, '
                '"photo_url": "https://media.test/5.jpg"}, '
                '"convention_id": 10}',
          ),
        )
        ..enqueueCatch(submitRequest, answer?.reply ?? ConventionReply.stalled);
  for (var i = 0; i < 3; i++) {
    network.enqueueEnrollments(
      ConventionReply.list([enrollmentJson(convention: convention)]),
    );
  }
  final scanners = FakeQrScanners();
  final app = await pumpApp(
    tester,
    session: FakeAuthSession(initial: const AuthSignedIn()),
    network: network,
    scanners: scanners,
  );
  return (app, scanners);
}

/// Opens the preview of a scan.
Future<void> openPreview(AppHarness app, FakeQrScanners scanners) async {
  await app.tap("convention-scan");
  scanners.read(_payload);
  await app.settle();
}

Future<void> _openResult(AppHarness app, FakeQrScanners scanners) async {
  await openPreview(app, scanners);
  await app.sendCatch();
}

/// Opens the detail of the first catch.
Future<void> openDetail(AppHarness app, FakeQrScanners scanners) async {
  await app.tap("nav-catches");
  await app.tap("catch-row-1");
}

/// Each screen, by the answer to a submission and how to open the screen.
final catchScreens =
    <
      String,
      (ScanAnswer, Future<void> Function(AppHarness app, FakeQrScanners s))
    >{
      "catch list": (ScanAnswer.sent, (app, _) => app.tap("nav-catches")),
      "catch detail": (ScanAnswer.sent, openDetail),
      "detail of an unavailable suit": (
        ScanAnswer.sent,
        (app, scanners) async {
          await openDetail(app, scanners);
          app.network.enqueueCatch(
            _history,
            _page([_caught(1, available: false)]),
          );
          app.container.read(foregroundSignalProvider.notifier).fire();
          await app.settle();
        },
      ),
      "scan preview": (ScanAnswer.sent, openPreview),
      "sent result": (ScanAnswer.sent, _openResult),
      "caught result": (ScanAnswer.caught, _openResult),
      "refused result": (ScanAnswer.refused, _openResult),
      "failed result": (ScanAnswer.failed, _openResult),
    };
