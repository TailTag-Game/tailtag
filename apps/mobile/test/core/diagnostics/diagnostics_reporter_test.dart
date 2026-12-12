import "package:flutter_test/flutter_test.dart";
import "package:sentry_flutter/sentry_flutter.dart";
import "package:tailtag_mobile/core/api/api_diagnostic.dart";
import "package:tailtag_mobile/core/api/api_failure.dart";
import "package:tailtag_mobile/core/diagnostics/diagnostics_filter.dart";
import "package:tailtag_mobile/core/diagnostics/diagnostics_reporter.dart";

const _code = "AB12-CD34";

/// A reporter whose send runs the same `beforeSend` that the SDK runs, and
/// collects what would leave the phone.
final class _Harness {
  new() {
    reporter = DiagnosticsReporter(
      reportCode: _code,
      send: (event) {
        if (reporter.beforeSend(event, Hint()) case final sent?) {
          this.sent.add(sent);
        }
      },
      osName: "android",
      osMajorFallback: "14",
      now: () => now,
    );
  }

  late final DiagnosticsReporter reporter;
  final List<SentryEvent> sent = [];
  DateTime now = DateTime.utc(2026, 12, 10, 12);

  void advance(Duration duration) => now = now.add(duration);
}

ApiDiagnostic _call({
  ApiFailureCategory? failure,
  String operationId = "meRetrieve",
  int? status,
  String? rndrId,
  bool notSent = false,
}) => ApiDiagnostic(
  method: "GET",
  operationId: operationId,
  statusCode: status,
  duration: const Duration(milliseconds: 1500),
  failure: failure,
  rndrId: rndrId,
  notSent: notSent,
);

void main() {
  test("a session with no errors sends nothing", () {
    final harness = _Harness();
    harness.reporter
      ..recordLifecycle(DiagnosticsLifecycle.opened)
      ..recordNetwork(DiagnosticsNetwork.wifi)
      ..recordApiCall(_call(status: 200))
      ..recordLifecycle(DiagnosticsLifecycle.backgrounded)
      ..recordLifecycle(DiagnosticsLifecycle.resumed);

    expect(harness.sent, isEmpty);
  });

  group("a failed API call", () {
    for (final category in ApiFailureCategory.values) {
      final reported = reportedApiFailures.contains(category);
      test("${category.name} ${reported ? "sends" : "does not send"} a "
          "report", () {
        final harness = _Harness();

        harness.reporter.recordApiCall(
          _call(failure: category, status: 503, rndrId: "edge-1"),
        );

        if (!reported) {
          expect(harness.sent, isEmpty);
          return;
        }
        final event = harness.sent.single;
        expect(event.tags, {
          DiagnosticsTag.eventType: DiagnosticsEventType.apiFailure,
          DiagnosticsTag.reportCode: _code,
          DiagnosticsTag.osName: "android",
          DiagnosticsTag.osMajor: "14",
          DiagnosticsTag.method: "GET",
          DiagnosticsTag.operationId: "meRetrieve",
          DiagnosticsTag.failureCategory: category.name,
          DiagnosticsTag.status: "503",
          DiagnosticsTag.durationMs: "1500",
          DiagnosticsTag.rndrId: "edge-1",
        });
      });
    }

    test("a call that is not reported still joins the history", () {
      final harness = _Harness();
      harness.reporter
        ..recordApiCall(
          _call(failure: ApiFailureCategory.conflict, status: 409),
        )
        ..recordApiCall(_call(failure: ApiFailureCategory.server, status: 500));

      final history = harness.sent.single.breadcrumbs!;
      expect(
        history.map((b) => b.data?[DiagnosticsTag.failureCategory]).toList(),
        ["conflict", "server"],
      );
    });
  });

  test("merges reports of one kind within 60 seconds", () {
    final harness = _Harness();
    final timeout = _call(failure: ApiFailureCategory.timeout);

    harness.reporter
      ..recordApiCall(timeout)
      ..recordApiCall(timeout)
      // Another operation is another kind.
      ..recordApiCall(
        _call(
          failure: ApiFailureCategory.timeout,
          operationId: "conventionsList",
        ),
      );
    harness.advance(const Duration(seconds: 59));
    harness.reporter.recordApiCall(timeout);
    expect(harness.sent, hasLength(2));

    harness.advance(const Duration(seconds: 2));
    harness.reporter.recordApiCall(timeout);
    expect(harness.sent, hasLength(3));
    // The merged calls are in the history of the later report.
    expect(
      harness.sent.last.breadcrumbs!.where(
        (b) => b.data?[DiagnosticsTag.operationId] == "meRetrieve",
      ),
      hasLength(4),
    );
  });

  test("sends at most 25 reports in one launch", () {
    final harness = _Harness();
    for (var index = 0; index < 30; index++) {
      harness.reporter.recordApiCall(
        _call(failure: ApiFailureCategory.server, operationId: "op$index"),
      );
    }
    harness.reporter.beforeSend(
      SentryEvent(
        exceptions: [SentryException(type: "StateError", value: "x")],
      ),
      Hint(),
    );

    expect(harness.sent, hasLength(DiagnosticsReporter.maxReportsPerLaunch));
  });

  test("a token fetch failure sends one report and records the unsent "
      "call in its history", () {
    final harness = _Harness();

    harness.reporter.recordTokenFetchFailure("connectivity");
    harness.reporter.recordApiCall(
      _call(failure: ApiFailureCategory.connectivity, notSent: true),
    );
    harness.advance(const Duration(seconds: 1));
    harness.reporter.recordApiCall(
      _call(failure: ApiFailureCategory.server, status: 500),
    );

    expect(harness.sent, hasLength(2));
    final token = harness.sent.first;
    expect(
      token.tags?[DiagnosticsTag.eventType],
      DiagnosticsEventType.tokenFetchFailure,
    );
    expect(token.tags?[DiagnosticsTag.tokenErrorCategory], "connectivity");
    // Both reports of the launch carry the same report code.
    expect(
      harness.sent.map((e) => e.tags?[DiagnosticsTag.reportCode]).toSet(),
      {_code},
    );
    final unsent = harness.sent.last.breadcrumbs!.first;
    expect(unsent.data?[DiagnosticsHistory.notSent], isTrue);
  });

  test("the history keeps the last 5 minutes and at most 100 entries", () {
    final harness = _Harness();
    harness.reporter.recordNetwork(DiagnosticsNetwork.mobile);
    harness.advance(const Duration(minutes: 5, seconds: 1));
    harness.reporter
      ..recordLifecycle(DiagnosticsLifecycle.backgrounded)
      ..recordLifecycle(DiagnosticsLifecycle.resumed)
      ..recordNetwork(DiagnosticsNetwork.none);
    harness.advance(const Duration(seconds: 45));
    harness.reporter.recordApiCall(_call(failure: ApiFailureCategory.timeout));

    final history = harness.sent.single.breadcrumbs!;
    expect(history.map((b) => b.category).toList(), [
      DiagnosticsHistory.lifecycle,
      DiagnosticsHistory.lifecycle,
      DiagnosticsHistory.network,
      DiagnosticsHistory.apiFailure,
    ]);
    expect(history[2].data, {DiagnosticsHistory.type: "none"});

    for (var index = 0; index < 150; index++) {
      harness.reporter.recordNetwork(DiagnosticsNetwork.wifi);
    }
    harness.reporter.recordTokenFetchFailure("unexpected");
    expect(
      harness.sent.last.breadcrumbs,
      hasLength(DiagnosticsReporter.maxHistoryEntries),
    );
  });

  test("an unhandled error becomes a crash report with the history", () {
    final harness = _Harness();
    harness.reporter.recordLifecycle(DiagnosticsLifecycle.opened);

    final event = harness.reporter.beforeSend(
      SentryEvent(
        exceptions: [SentryException(type: "StateError", value: "secret")],
        contexts: Contexts(
          operatingSystem: SentryOperatingSystem(
            name: "Android",
            version: "15",
          ),
        ),
      ),
      Hint(),
    )!;

    expect(event.tags, {
      DiagnosticsTag.eventType: DiagnosticsEventType.crash,
      DiagnosticsTag.reportCode: _code,
      DiagnosticsTag.osName: "android",
      DiagnosticsTag.osMajor: "15",
    });
    expect(event.exceptions!.single.value, isNull);
    expect(event.breadcrumbs, hasLength(1));
  });
}
