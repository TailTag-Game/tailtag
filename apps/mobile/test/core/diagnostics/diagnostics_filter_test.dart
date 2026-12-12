import "dart:convert";

import "package:flutter_test/flutter_test.dart";
import "package:sentry_flutter/sentry_flutter.dart";
import "package:tailtag_mobile/core/diagnostics/diagnostics_filter.dart";

/// Every prohibited value holds this marker, so one search of the sent JSON
/// proves that none survived.
const _leak = "LEAK";

const _code = "AB12-CD34";

final _timestamp = DateTime.utc(2026, 12, 10, 12);

Map<String, String> get _allowedApiTags => {
  DiagnosticsTag.eventType: DiagnosticsEventType.apiFailure,
  DiagnosticsTag.reportCode: _code,
  DiagnosticsTag.osName: "ios",
  DiagnosticsTag.osMajor: "17",
  DiagnosticsTag.method: "GET",
  DiagnosticsTag.operationId: "meRetrieve",
  DiagnosticsTag.failureCategory: "timeout",
  DiagnosticsTag.status: "504",
  DiagnosticsTag.durationMs: "15001",
  DiagnosticsTag.rndrId: "edge-abc_123",
};

/// An event that holds each prohibited item of the mobile diagnostics
/// privacy policy, section 1, and fields outside section 2.
SentryEvent _pollutedEvent(Map<String, String> tags) => SentryEvent(
  timestamp: _timestamp,
  level: SentryLevel.error,
  release: "tailtag_mobile@0.1.0+7",
  environment: "development",
  platform: "LEAK-platform",
  logger: "LEAK-logger",
  serverName: "LEAK-device-name",
  dist: "LEAK-dist",
  transaction: "/api/fursuits/42/?token=LEAK",
  culprit: "LEAK-culprit",
  modules: {"LEAK": "1"},
  fingerprint: ["LEAK-fingerprint"],
  message: SentryMessage("Bearer LEAK-token for LEAK@example.com"),
  sdk: SdkVersion(
    name: "sentry.dart.flutter",
    version: "10.8.0",
    integrations: ["LEAK-integration"],
    packages: [SentryPackage("LEAK-package", "1.0.0")],
  ),
  user: SentryUser(
    id: "LEAK-installation-id",
    email: "LEAK@example.com",
    ipAddress: "LEAK-203.0.113.9",
    name: "LEAK name",
  ),
  request: SentryRequest(
    url: "https://api.example/api/me/?q=LEAK",
    headers: {"Authorization": "Bearer LEAK"},
    cookies: "session=LEAK",
    data: {"qr": "tailtag:catch:v1:LEAK"},
  ),
  contexts: Contexts(
    device: SentryDevice(
      model: "LEAK-model",
      batteryLevel: 42,
      freeStorage: 1234,
      name: "LEAK-device",
    ),
    operatingSystem: SentryOperatingSystem(
      name: "iOS",
      version: "17.2.1-LEAK",
      kernelVersion: "LEAK-kernel",
    ),
    app: SentryApp(name: "LEAK-app", deviceAppHash: "LEAK-hash"),
    culture: SentryCulture(locale: "LEAK-locale", timezone: "LEAK-zone"),
  ),
  tags: {
    ...tags,
    "handle": "LEAK-handle",
    "clerk_id": "user_LEAK",
    "network_name": "LEAK-wifi",
    "carrier": "LEAK-carrier",
    "device_model": "LEAK-model",
    "presigned_url": "https://bucket/LEAK?X-Amz-Signature=LEAK",
  },
  // The deprecated field still reaches the wire, so the test fills it.
  // ignore: deprecated_member_use
  extra: {"token": "LEAK"},
  exceptions: [
    SentryException(
      type: "StateError",
      value: "LEAK exception message with input",
      module: "LEAK-module",
      mechanism: Mechanism(type: "LEAK-mechanism"),
      stackTrace: SentryStackTrace(
        frames: [
          SentryStackFrame(
            function: "SuitsController.load",
            module: "tailtag_mobile",
            fileName: "suits_controller.dart",
            absPath: "package:tailtag_mobile/features/suits_controller.dart",
            lineNo: 42,
            colNo: 7,
            inApp: true,
            platform: "dart",
            instructionAddr: "0x1000",
            contextLine: "final token = 'LEAK';",
            preContext: ["LEAK"],
            postContext: ["LEAK"],
            vars: {"password": "LEAK"},
            package: "LEAK-package",
          ),
        ],
      ),
    ),
  ],
  breadcrumbs: [
    Breadcrumb(
      timestamp: _timestamp,
      category: DiagnosticsHistory.lifecycle,
      message: "LEAK",
      data: {DiagnosticsHistory.state: "resumed", "screen": "LEAK"},
    ),
    Breadcrumb(
      timestamp: _timestamp,
      category: DiagnosticsHistory.network,
      data: {DiagnosticsHistory.type: "wifi", "ssid": "LEAK-ssid"},
    ),
    Breadcrumb(
      timestamp: _timestamp,
      category: DiagnosticsHistory.apiFailure,
      data: {
        DiagnosticsTag.method: "POST",
        DiagnosticsTag.operationId: "catchRequestsCreate",
        DiagnosticsTag.failureCategory: "connectivity",
        DiagnosticsHistory.notSent: true,
        "body": "LEAK-body",
        "url": "https://api.example/api/catches/?q=LEAK",
      },
    ),
    // Not allowed categories, and allowed ones with bad values.
    Breadcrumb(
      timestamp: _timestamp,
      category: "http",
      data: {"url": "https://api.example/LEAK"},
    ),
    Breadcrumb(timestamp: _timestamp, category: "ui.tap", message: "LEAK"),
    Breadcrumb(
      timestamp: _timestamp,
      category: "navigation",
      data: {"to": "/LEAK"},
    ),
    Breadcrumb(
      timestamp: _timestamp,
      category: DiagnosticsHistory.network,
      data: {DiagnosticsHistory.type: "LEAK-ethernet"},
    ),
    Breadcrumb(
      timestamp: _timestamp,
      category: DiagnosticsHistory.lifecycle,
      data: {DiagnosticsHistory.state: "LEAK"},
    ),
  ],
);

String _json(SentryEvent event) => jsonEncode(event.toJson());

void main() {
  test("removes every prohibited item and keeps every allowed field", () {
    final filtered = filterDiagnosticsEvent(_pollutedEvent(_allowedApiTags))!;

    expect(_json(filtered), isNot(contains(_leak)));
    expect(filtered.tags, _allowedApiTags);
    expect(filtered.release, "tailtag_mobile@0.1.0+7");
    expect(filtered.environment, "development");
    expect(filtered.timestamp, _timestamp);
    expect(filtered.sdk?.name, "sentry.dart.flutter");
    expect(filtered.sdk?.version, "10.8.0");
    expect(filtered.message?.formatted, "api_failure meRetrieve timeout");
    expect(filtered.fingerprint, ["api_failure", "meRetrieve", "timeout"]);
    expect(filtered.exceptions, isNull, reason: "only a crash keeps one");
    expect(filtered.user, isNull);
    expect(filtered.request, isNull);
    expect(filtered.contexts.device, isNull);
    expect(filtered.contexts.operatingSystem, isNull);

    expect(filtered.breadcrumbs?.map((b) => b.category).toList(), [
      DiagnosticsHistory.lifecycle,
      DiagnosticsHistory.network,
      DiagnosticsHistory.apiFailure,
    ]);
    expect(filtered.breadcrumbs?.map((b) => b.data).toList(), [
      {DiagnosticsHistory.state: "resumed"},
      {DiagnosticsHistory.type: "wifi"},
      {
        DiagnosticsTag.method: "POST",
        DiagnosticsTag.operationId: "catchRequestsCreate",
        DiagnosticsTag.failureCategory: "connectivity",
        DiagnosticsHistory.notSent: true,
      },
    ]);
    expect(filtered.breadcrumbs!.first.timestamp, _timestamp);
  });

  test("a crash keeps only the error type and allowed frame fields", () {
    final filtered = filterDiagnosticsEvent(
      _pollutedEvent({
        DiagnosticsTag.eventType: DiagnosticsEventType.crash,
        DiagnosticsTag.reportCode: _code,
        // API tags do not belong on a crash.
        DiagnosticsTag.operationId: "meRetrieve",
      }),
    )!;

    expect(_json(filtered), isNot(contains(_leak)));
    expect(filtered.tags, {
      DiagnosticsTag.eventType: DiagnosticsEventType.crash,
      DiagnosticsTag.reportCode: _code,
    });
    expect(filtered.message, isNull);
    final exception = filtered.exceptions!.single;
    expect(exception.type, "StateError");
    expect(exception.value, isNull);
    final frame = exception.stackTrace!.frames.single;
    expect(frame.function, "SuitsController.load");
    expect(
      frame.absPath,
      "package:tailtag_mobile/features/suits_controller.dart",
    );
    expect(frame.lineNo, 42);
    expect(frame.inApp, isTrue);
  });

  final badValues = <String, String>{
    DiagnosticsTag.operationId: "/api/fursuits/42/",
    DiagnosticsTag.rndrId: "edge id with spaces",
    DiagnosticsTag.status: "abc",
    DiagnosticsTag.durationMs: "-1",
    DiagnosticsTag.method: "BREW",
    DiagnosticsTag.failureCategory: "LEAK",
    DiagnosticsTag.reportCode: "IL0U-1234",
    DiagnosticsTag.osMajor: "17.2",
    DiagnosticsTag.osName: "Android 14",
  };
  for (final MapEntry(:key, :value) in badValues.entries) {
    test("drops $key when its value is outside the allowed set", () {
      final filtered = filterDiagnosticsEvent(
        SentryEvent(tags: {..._allowedApiTags, key: value}),
      )!;

      expect(filtered.tags, isNot(contains(key)));
    });
  }

  test("drops an event that is not a TailTag report kind", () {
    expect(filterDiagnosticsEvent(SentryEvent(tags: {})), isNull);
    expect(
      filterDiagnosticsEvent(SentryEvent(tags: {"event_type": "session"})),
      isNull,
    );
    expect(
      filterDiagnosticsEvent(
        SentryEvent(tags: {DiagnosticsTag.eventType: "crash"}),
      ),
      isNull,
      reason: "a crash without an exception",
    );
  });

  test("replaces a release or environment outside the allowed shape", () {
    final filtered = filterDiagnosticsEvent(
      SentryEvent(
        release: "app.tailtag.mobile@0.1.0+7",
        environment: "LEAK",
        tags: {DiagnosticsTag.eventType: DiagnosticsEventType.apiFailure},
      ),
    )!;

    expect(filtered.release, isNull);
    expect(filtered.environment, "unknown");
  });
}
