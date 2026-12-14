import "dart:io";
import "dart:math";

import "package:connectivity_plus/connectivity_plus.dart";
import "package:flutter_test/flutter_test.dart";
import "package:sentry_flutter/sentry_flutter.dart";
import "package:tailtag_mobile/core/diagnostics/diagnostics_reporter.dart";
import "package:tailtag_mobile/core/diagnostics/diagnostics_setup.dart";
import "package:tailtag_mobile/core/diagnostics/report_code.dart";

void main() {
  test("only a release build with a DSN sends reports", () {
    const dsn = "https://public@o1.ingest.sentry.io/2";
    expect(diagnosticsEnabled(releaseMode: true, dsn: dsn), isTrue);
    expect(diagnosticsEnabled(releaseMode: true, dsn: ""), isFalse);
    expect(diagnosticsEnabled(releaseMode: false, dsn: dsn), isFalse);
  });

  test("the environment follows the API host", () {
    expect(
      diagnosticsEnvironment(Uri.parse("https://dev.tailtag.app")),
      "development",
    );
    expect(
      diagnosticsEnvironment(
        Uri.parse("https://tailtag-api-development.onrender.com"),
      ),
      "development",
    );
    expect(diagnosticsEnvironment(Uri.parse("http://127.0.0.1:8000")), "local");
    expect(diagnosticsEnvironment(Uri.parse("http://localhost:8000")), "local");
    expect(
      diagnosticsEnvironment(Uri.parse("https://staging.tailtag.app")),
      "unknown",
    );
  });

  test("reads the iOS major version only from its known shape", () {
    expect(iosMajorVersion("Version 17.2 (Build 21C62)"), "17");
    expect(iosMajorVersion("Linux 5.10.0 #1 SMP PREEMPT"), isNull);
  });

  test("maps connectivity results to the allowed network types", () {
    final cases = <List<ConnectivityResult>, DiagnosticsNetwork?>{
      [ConnectivityResult.wifi]: DiagnosticsNetwork.wifi,
      [ConnectivityResult.vpn, ConnectivityResult.wifi]:
          DiagnosticsNetwork.wifi,
      [ConnectivityResult.mobile]: DiagnosticsNetwork.mobile,
      [ConnectivityResult.none]: DiagnosticsNetwork.none,
      []: DiagnosticsNetwork.none,
      [ConnectivityResult.ethernet]: null,
    };
    for (final MapEntry(key: results, value: expected) in cases.entries) {
      expect(diagnosticsNetwork(results), expected, reason: "$results");
    }
  });

  test("turns off every SDK feature that collects data on its own", () {
    final options = SentryFlutterOptions();
    SentryEvent? beforeSend(SentryEvent event, Hint hint) => event;

    configureDiagnosticsOptions(
      options,
      dsn: "https://public@o1.ingest.sentry.io/2",
      environment: "development",
      release: "tailtag_mobile@0.1.0+7",
      beforeSend: beforeSend,
    );

    expect(options.beforeSend, same(beforeSend));
    expect(options.environment, "development");
    expect(options.release, "tailtag_mobile@0.1.0+7");
    final off = <String, bool>{
      "sendDefaultPii": options.sendDefaultPii,
      "enableNativeCrashHandling": options.enableNativeCrashHandling,
      "anrEnabled": options.anrEnabled,
      "enableAppHangTracking": options.enableAppHangTracking,
      "enableWatchdogTerminationTracking":
          options.enableWatchdogTerminationTracking,
      "enableTombstone": options.enableTombstone,
      "enableAutoSessionTracking": options.enableAutoSessionTracking,
      "enableScopeSync": options.enableScopeSync,
      "enableNdkScopeSync": options.enableNdkScopeSync,
      "sendClientReports": options.sendClientReports,
      "attachScreenshot": options.attachScreenshot,
      "attachViewHierarchy": options.attachViewHierarchy,
      "attachThreads": options.attachThreads,
      "reportPackages": options.reportPackages,
      "enableAutoNativeBreadcrumbs": options.enableAutoNativeBreadcrumbs,
      "enableUserInteractionBreadcrumbs":
          options.enableUserInteractionBreadcrumbs,
      "enablePrintBreadcrumbs": options.enablePrintBreadcrumbs,
      "recordHttpBreadcrumbs": options.recordHttpBreadcrumbs,
      "captureFailedRequests": options.captureFailedRequests,
      "enableAutoPerformanceTracing": options.enableAutoPerformanceTracing,
      "enableUserInteractionTracing": options.enableUserInteractionTracing,
      "enableFramesTracking": options.enableFramesTracking,
    };
    expect(off.entries.where((e) => e.value).map((e) => e.key), isEmpty);
    expect(options.maxBreadcrumbs, 0);
    expect(options.tracesSampleRate, isNull);
    expect(options.replay.sessionSampleRate, isNull);
    expect(options.replay.onErrorSampleRate, isNull);
  });

  // The NDK crash handler is not a Dart option, so the Android manifest turns
  // it off. Its events would skip the filter.
  test("the Android manifest turns off the native NDK crash handler", () {
    final manifest = File("android/app/src/main/AndroidManifest.xml")
        .readAsStringSync();

    expect(
      manifest,
      matches(
        RegExp(
          r'android:name="io\.sentry\.ndk\.enable"\s+android:value="false"',
        ),
      ),
    );
  });

  test("a report code is 8 Crockford base32 characters, new each launch", () {
    final random = Random(581);
    final first = generateReportCode(random);
    final second = generateReportCode(random);

    expect(first, matches(reportCodePattern));
    expect(second, matches(reportCodePattern));
    expect(first, isNot(second));
  });
}
