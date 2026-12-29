import "dart:convert";

import "package:flutter_test/flutter_test.dart";
import "package:material_ui/material_ui.dart";
import "package:tailtag_mobile/core/auth/auth_state.dart";
import "package:tailtag_mobile/core/reports/report_models.dart";
import "package:tailtag_mobile/core/reports/report_strings.dart";
import "package:tailtag_mobile/core/ui/widgets/tailtag_button.dart";
import "package:tailtag_mobile/core/ui/widgets/tailtag_text_field.dart";
import "package:tailtag_mobile/features/catches/catch_strings.dart";
import "package:tailtag_mobile/features/reviews/review_strings.dart";

import "../../support/app_test_support.dart";
import "../../support/auth_test_support.dart";

const _report = "POST /api/reports/";
final String _payload = "https://tailtag.app/t#${"Z" * 43}";

Finder _key(String key) => find.byKey(Key(key));

String _suit(bool available, int id) =>
    '{"id": ${id + 100}, '
    '"tailtag_id": "00000000-0000-4000-8000-000000000005", '
    '"available": $available, '
    '"name": ${available ? '"Alpha"' : "null"}, '
    '"photo_url": ${available ? '"https://media.test/5.jpg"' : "null"}}';

String _sent(bool available) =>
    '{"id": 2, "fursuit": ${_suit(available, 2)}, "convention_id": 10, '
    '"state": "pending", "requested_at": "2026-11-09T15:00:00Z", '
    '"review_deadline_at": "2026-11-13T05:00:00Z"}';

String _caught(bool available) =>
    '{"id": 3, "fursuit": {"id": 105, "available": $available, '
    '"name": ${available ? '"Alpha"' : "null"}, '
    '"bio": ${available ? '"A friendly suit"' : "null"}, '
    '"photo_url": ${available ? '"https://media.test/5.jpg"' : "null"}}, '
    '"convention": {"id": 10, "name": "Test Con"}, '
    '"caught_at": "2026-11-09T15:00:00Z"}';

const _sam = '{"available": true, "display_name": "Sam", "handle": "sam"}';
const _hidden = '{"available": false, "display_name": null, "handle": null}';

String _incoming(bool available) =>
    '{"id": 4, "fursuit": {"id": 5, '
    '"tailtag_id": "00000000-0000-4000-8000-000000000005", '
    '"available": true, "name": "Alpha", '
    '"photo_url": "https://media.test/5.jpg"}, "convention_id": 10, '
    '"player": ${available ? _sam : _hidden}, '
    '"state": "pending", "requested_at": "2026-11-09T15:00:00Z", '
    '"undo_available_until": null, "prior_decline_count": 0, '
    '"player_blocked": false, "approval_paused": false, '
    '"review_deadline_at": "2026-11-13T05:00:00Z"}';

ConventionReply _list(String item) =>
    ConventionReply(body: '{"results": [$item]}');

ScriptedNetwork _network({int pending = 0}) {
  final convention = conventionJson(reviewOpen: true);
  final network = ScriptedNetwork.withConventions(
    [200],
    const [],
    selections: [
      ConventionReply.selection(enrollmentJson(convention: convention)),
    ],
  );
  for (var i = 0; i < 8; i++) {
    network.enqueueEnrollments(
      ConventionReply.list([enrollmentJson(convention: convention)]),
    );
    if (pending > 0) {
      network.enqueueCatch(
        "GET /api/catches/incoming-requests/summary/",
        ConventionReply(
          body:
              '{"pending_count": $pending, "fursuits": '
              '[{"fursuit_id": 5, "pending_count": $pending}]}',
        ),
      );
    }
  }
  return network;
}

Future<AppHarness> _pump(WidgetTester tester, ScriptedNetwork network) {
  tester.view.physicalSize = const Size(1200, 7200);
  addTearDown(tester.view.resetPhysicalSize);
  return pumpApp(
    tester,
    session: FakeAuthSession(initial: const AuthSignedIn()),
    network: network,
  );
}

/// One screen with a report menu: how to open it, the menu key, what a
/// screen reader says, and the source that the report must carry.
typedef _Surface = ({
  String name,
  Future<AppHarness> Function(WidgetTester tester, {required bool available})
  open,
  String menu,
  String label,
  String unavailableText,
  ReportTarget target,
  MapEntry<String, Object?> source,
});

final _surfaces = <_Surface>[
  (
    name: "scan preview",
    open: (tester, {required available}) async {
      final scanners = FakeQrScanners();
      final network = _network()
        ..enqueueCatch(
          "POST /api/catches/preview/",
          const ConventionReply(
            body:
                '{"fursuit": {"id": 5, '
                '"tailtag_id": "00000000-0000-4000-8000-000000000005", '
                '"name": "Alpha", "bio": "Friendly dragon", '
                '"photo_url": "https://media.test/5.jpg"}, '
                '"convention_id": 10}',
          ),
        );
      tester.view.physicalSize = const Size(1200, 7200);
      addTearDown(tester.view.resetPhysicalSize);
      final app = await pumpApp(
        tester,
        session: FakeAuthSession(initial: const AuthSignedIn()),
        network: network,
        scanners: scanners,
      );
      await app.tap("convention-scan");
      scanners.read(_payload);
      await app.settle();
      return app;
    },
    menu: "report-menu-scan",
    label: "Report Alpha",
    unavailableText: "",
    target: ReportTarget.suit,
    source: MapEntry("tag_payload", _payload),
  ),
  (
    name: "sent request row",
    open: (tester, {required available}) async {
      final network = _network()
        ..enqueueCatch("GET /api/catches/requests/", _list(_sent(available)));
      final app = await _pump(tester, network);
      await app.tap("nav-requests");
      return app;
    },
    menu: "report-menu-request-2",
    label: "Report Alpha",
    unavailableText: CatchStrings.unavailableSuit,
    target: ReportTarget.suit,
    source: const MapEntry("catch_request_id", 2),
  ),
  (
    name: "catch history card",
    open: (tester, {required available}) async {
      final network = _network()
        ..enqueueCatch(
          "GET /api/catches/",
          ConventionReply(
            body:
                '{"catch_count": 1, "next": null, "previous": null, '
                '"results": [${_caught(available)}]}',
          ),
        );
      final app = await _pump(tester, network);
      await app.tap("nav-catches");
      return app;
    },
    menu: "report-menu-catch-3",
    label: "Report Alpha",
    unavailableText: CatchStrings.unavailableSuit,
    target: ReportTarget.suit,
    source: const MapEntry("catch_id", 3),
  ),
  (
    name: "owner review row",
    open: (tester, {required available}) async {
      final network = _network(pending: 2)
        ..enqueueCatch(
          "GET /api/catches/incoming-requests/",
          _list(_incoming(available)),
        );
      final app = await _pump(tester, network);
      await app.tap("home-review");
      return app;
    },
    menu: "report-menu-review-4",
    label: "Report ${ReviewStrings.handle("sam")}",
    unavailableText: ReviewStrings.unavailablePlayer,
    target: ReportTarget.player,
    source: const MapEntry("catch_request_id", 4),
  ),
];

Map<String, Object?> _lastReport(AppHarness app) => jsonDecode(
  app.network.catchRequests.lastWhere((r) => r.request == _report).body,
) as Map<String, Object?>;

Future<void> _openSheet(
  AppHarness app,
  WidgetTester tester,
  _Surface surface,
) async {
  await tester.ensureVisible(_key(surface.menu));
  await tester.tap(_key(surface.menu));
  await app.settle();
  await tester.tap(find.text(ReportStrings.reportTarget(surface.target)).last);
  await app.settle();
}

void main() {
  for (final surface in _surfaces) {
    testWidgets("${surface.name}: the menu opens a sheet with only this "
        "target's reasons, a screen reader hears the name, and a report "
        "carries the right source", (tester) async {
      final semantics = tester.ensureSemantics();
      final app = await surface.open(tester, available: true);
      expect(_key(surface.menu), findsOneWidget);

      await tester.ensureVisible(_key(surface.menu));
      await tester.tap(_key(surface.menu));
      await app.settle();
      expect(find.bySemanticsLabel(surface.label), findsOneWidget);
      await tester.tap(
        find.text(ReportStrings.reportTarget(surface.target)).last,
      );
      await app.settle();

      final shown = [
        for (final reason in ReportReason.values)
          if (_key("report-reason-${reason.name}").evaluate().isNotEmpty)
            reason,
      ];
      expect(shown, ReportReason.forTarget(surface.target));
      // The server counts code points: 251 "e" plus a combining accent
      // look like 251 characters but are 502 code points.
      await tester.enterText(_key("report-note"), "e\u0301" * 251);
      await app.settle();
      expect(
        tester
            .widget<TailTagTextField>(_key("report-note"))
            .controller
            .text
            .runes,
        hasLength(500),
      );
      expect(find.text("500/500"), findsOneWidget);

      app.network.enqueueCatch(
        _report,
        const ConventionReply(status: 201, body: '{"status": "received"}'),
      );
      await tester.tap(_key("report-reason-other"));
      await app.settle();
      await tester.enterText(_key("report-note"), "  rude  ");
      await app.tap("report-send");

      final body = _lastReport(app);
      expect(body["target"], surface.target.name);
      expect(body["reason"], "other");
      expect(body["note"], "rude");
      expect(body[surface.source.key], surface.source.value);
      expect(
        [
          for (final k in const ["tag_payload", "catch_request_id", "catch_id"])
            k,
        ].where((k) => body[k] != null),
        [surface.source.key],
      );
      expect(_key("report-send"), findsNothing);
      expect(find.text(ReportStrings.thanks), findsOneWidget);
      semantics.dispose();
    });

    if (surface.unavailableText.isNotEmpty) {
      testWidgets("${surface.name}: an unavailable target shows its "
          "placeholder text and no menu", (tester) async {
        await surface.open(tester, available: false);

        expect(find.text(surface.unavailableText), findsOneWidget);
        expect(
          find.text("Alpha"),
          surface.target == ReportTarget.player ? findsWidgets : findsNothing,
        );
        expect(_key(surface.menu), findsNothing);
      });
    }
  }

  group("the sheet after a refusal or a failure stays open", () {
    const received = ConventionReply(body: '{"status": "received"}');
    final cases =
        <({String label, ConventionReply reply, String? text, bool error})>[
          (
            label: "429",
            reply: const ConventionReply(
              status: 429,
              body:
                  '{"code": "rate_limited", "detail": "x", '
                  '"retry_after_seconds": 30}',
            ),
            text: ReportStrings.limited,
            error: false,
          ),
          (
            label: "404",
            reply: const ConventionReply(
              status: 404,
              body: '{"code": "report_target_unavailable", "detail": "x"}',
            ),
            text: ReportStrings.gone,
            error: false,
          ),
          (
            label: "409",
            reply: const ConventionReply(
              status: 409,
              body: '{"code": "self_report_not_allowed", "detail": "x"}',
            ),
            text: ReportStrings.ownContent,
            error: false,
          ),
          (
            label: "5xx",
            reply: const ConventionReply(status: 503),
            text: null,
            error: true,
          ),
          (
            label: "a broken connection",
            reply: ConventionReply.brokenConnection,
            text: null,
            error: true,
          ),
        ];
    for (final c in cases) {
      testWidgets("${c.label}, and Send again retries after a failure", (
        tester,
      ) async {
        final surface = _surfaces[1];
        final app = await surface.open(tester, available: true);
        app.network.enqueueCatch(_report, c.reply);
        await _openSheet(app, tester, surface);

        // Send stays off until a reason is picked.
        expect(
          tester.widget<TailTagButton>(_key("report-send")).onPressed,
          isNull,
        );
        await tester.tap(_key("report-reason-impersonation"));
        await app.settle();
        await app.tap("report-send");

        expect(_key("report-error"), findsOneWidget);
        if (c.text != null) {
          expect(find.text(c.text!), findsOneWidget);
        }
        expect(_key("report-send"), findsOneWidget);
        expect(find.text(ReportStrings.thanks), findsNothing);

        if (c.error) {
          app.network.enqueueCatch(_report, received);
          await app.tap("report-send");
          expect(app.network.catchCount(_report), 2);
          expect(_key("report-send"), findsNothing);
          expect(find.text(ReportStrings.thanks), findsOneWidget);
        }
      });
    }
  });

  testWidgets("a repeat of an open report answers 200 and counts as sent, "
      "and Send stays off while the report is on its way", (tester) async {
    final surface = _surfaces[1];
    final app = await surface.open(tester, available: true);
    app.network.enqueueCatch(_report, ConventionReply.stalled);
    await _openSheet(app, tester, surface);
    await tester.tap(_key("report-reason-under18"));
    await app.settle();
    await app.tap("report-send");

    expect(app.network.catchCount(_report), 1);
    await tester.tap(_key("report-send"), warnIfMissed: false);
    await app.settle();
    expect(app.network.catchCount(_report), 1);

    app.network.releaseCatch(
      0,
      const ConventionReply(body: '{"status": "received"}'),
    );
    await app.settle();
    expect(_key("report-send"), findsNothing);
    expect(find.text(ReportStrings.thanks), findsOneWidget);
  });

  testWidgets("inappropriate_bio is available only on suit reports (#574)", (
    tester,
  ) async {
    final suitSurface = _surfaces[0];
    final app = await suitSurface.open(tester, available: true);
    app.network.enqueueCatch(
      _report,
      const ConventionReply(status: 201, body: '{"status": "received"}'),
    );
    await _openSheet(app, tester, suitSurface);
    expect(_key("report-reason-inappropriateBio"), findsOneWidget);
    await tester.tap(_key("report-reason-inappropriateBio"));
    await app.settle();
    await app.tap("report-send");

    final sent = app.network.catchRequests.singleWhere(
      (item) => item.request == _report,
    );
    expect(jsonDecode(sent.body), {
      "target": "suit",
      "tag_payload": _payload,
      "reason": "inappropriate_bio",
    });

    // Player reports do not show Inappropriate bio.
    final playerSurface = _surfaces[3];
    final playerApp = await playerSurface.open(tester, available: true);
    await _openSheet(playerApp, tester, playerSurface);
    expect(_key("report-reason-inappropriateBio"), findsNothing);
  });
}
