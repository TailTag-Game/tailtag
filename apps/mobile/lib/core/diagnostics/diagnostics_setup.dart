import "dart:async";

import "package:connectivity_plus/connectivity_plus.dart";
import "package:flutter/widgets.dart";
import "package:sentry_flutter/sentry_flutter.dart";
import "package:tailtag_mobile/core/diagnostics/diagnostics_reporter.dart";

/// Whether this build sends reports: only a release build with a DSN.
/// Debug builds, profile builds, and tests send nothing (#581).
bool diagnosticsEnabled({required bool releaseMode, required String dsn}) =>
    releaseMode && dsn.isNotEmpty;

/// The report environment for the API this build targets. It follows the
/// build's target, not a separate value that can drift.
String diagnosticsEnvironment(Uri apiBaseUrl) => switch (apiBaseUrl.host) {
  "dev.tailtag.app" || "tailtag-api-development.onrender.com" => "development",
  "127.0.0.1" || "localhost" => "local",
  _ => "unknown",
};

/// The iOS major version from `Platform.operatingSystemVersion`, such as
/// `17` from `Version 17.2 (Build 21C62)`. Null for any other shape.
String? iosMajorVersion(String operatingSystemVersion) =>
    RegExp(r"^Version (\d{1,3})\.").firstMatch(operatingSystemVersion)?[1];

/// Applies the fixed SDK settings of the mobile diagnostics privacy policy,
/// section 7.
///
/// The native SDK runs only to store and send Dart reports while the phone
/// is offline. Every feature that collects data on its own is off.
void configureDiagnosticsOptions(
  SentryFlutterOptions options, {
  required String dsn,
  required String environment,
  required String release,
  required BeforeSendCallback beforeSend,
}) {
  options
    ..dsn = dsn
    ..environment = environment
    ..release = release
    ..beforeSend = beforeSend
    ..sendDefaultPii = false
    // Native events skip the Dart filter, so the native layer captures
    // nothing itself.
    ..enableNativeCrashHandling = false
    ..anrEnabled = false
    ..enableAppHangTracking = false
    ..enableWatchdogTerminationTracking = false
    ..enableTombstone = false
    ..enableAutoSessionTracking = false
    ..enableScopeSync = false
    ..enableNdkScopeSync = false
    ..sendClientReports = false
    ..attachScreenshot = false
    ..attachViewHierarchy = false
    ..attachThreads = false
    ..reportPackages = false
    // The reporter keeps the history itself. The SDK keeps no breadcrumbs.
    ..maxBreadcrumbs = 0
    ..enableAutoNativeBreadcrumbs = false
    ..enableUserInteractionBreadcrumbs = false
    ..enablePrintBreadcrumbs = false
    ..recordHttpBreadcrumbs = false
    ..captureFailedRequests = false
    // No tracing, profiling, or replay.
    ..tracesSampleRate = null
    ..enableAutoPerformanceTracing = false
    ..enableUserInteractionTracing = false
    ..enableFramesTracking = false
    ..replay.sessionSampleRate = null
    ..replay.onErrorSampleRate = null;
}

/// Feeds app lifecycle and network type changes to [diagnostics] for the
/// life of the app.
///
/// The first frame records `opened`. Resumed records `resumed`. Paused or
/// hidden records `backgrounded`. Inactive and detached are not recorded.
void startDiagnosticsObservers(
  Diagnostics diagnostics, {
  Connectivity? connectivity,
}) {
  WidgetsBinding.instance.addPostFrameCallback(
    (_) => diagnostics.recordLifecycle(DiagnosticsLifecycle.opened),
  );
  DiagnosticsLifecycle? last;
  AppLifecycleListener(
    onStateChange: (state) {
      final mapped = switch (state) {
        AppLifecycleState.resumed => DiagnosticsLifecycle.resumed,
        AppLifecycleState.paused ||
        AppLifecycleState.hidden => DiagnosticsLifecycle.backgrounded,
        AppLifecycleState.inactive || AppLifecycleState.detached => null,
      };
      // Hidden and then paused are one change to the background.
      if (mapped != null && mapped != last) {
        last = mapped;
        diagnostics.recordLifecycle(mapped);
      }
    },
  );

  final source = connectivity ?? Connectivity();
  void record(List<ConnectivityResult> results) {
    if (diagnosticsNetwork(results) case final type?) {
      diagnostics.recordNetwork(type);
    }
  }

  unawaited(source.checkConnectivity().then(record, onError: (_) {}));
  source.onConnectivityChanged.listen(record, onError: (_) {});
}

/// The network type for [results], or null for a network that has no
/// allowed value, such as Ethernet alone.
DiagnosticsNetwork? diagnosticsNetwork(List<ConnectivityResult> results) {
  if (results.contains(ConnectivityResult.wifi)) {
    return DiagnosticsNetwork.wifi;
  }
  if (results.contains(ConnectivityResult.mobile)) {
    return DiagnosticsNetwork.mobile;
  }
  if (results.isEmpty || results.every((r) => r == ConnectivityResult.none)) {
    return DiagnosticsNetwork.none;
  }
  return null;
}

/// Whether this build shows "Send test error" in the account menu. Only a
/// local release build made with `--dart-define=` this key `=true` sets it.
/// Store builds never set it.
const bool diagnosticsTestErrorEnabled = bool.fromEnvironment(
  "TAILTAG_DIAGNOSTICS_TEST_ERROR",
);
