import "dart:async";
import "dart:io";
import "dart:math";

import "package:flutter/foundation.dart";
import "package:flutter/widgets.dart";
import "package:flutter_riverpod/flutter_riverpod.dart";
import "package:package_info_plus/package_info_plus.dart";
import "package:sentry_flutter/sentry_flutter.dart";
import "package:tailtag_mobile/app/app.dart";
import "package:tailtag_mobile/core/auth/auth_providers.dart";
import "package:tailtag_mobile/core/config/app_config.dart";
import "package:tailtag_mobile/core/config/app_config_provider.dart";
import "package:tailtag_mobile/core/diagnostics/diagnostics_providers.dart";
import "package:tailtag_mobile/core/diagnostics/diagnostics_reporter.dart";
import "package:tailtag_mobile/core/diagnostics/diagnostics_setup.dart";
import "package:tailtag_mobile/core/diagnostics/report_code.dart";
import "package:tailtag_mobile/core/ui/font_licenses.dart";

/// Validates compile-time configuration, starts diagnostics in a release
/// build with a DSN, then starts the app.
Future<void> main() async {
  final config = AppConfig.fromEnvironment();
  if (!diagnosticsEnabled(
    releaseMode: kReleaseMode,
    dsn: config.diagnosticsDsn,
  )) {
    runTailTagApp(config);
    return;
  }

  WidgetsFlutterBinding.ensureInitialized();
  final packageInfo = await PackageInfo.fromPlatform();
  final reporter = DiagnosticsReporter(
    reportCode: generateReportCode(Random.secure()),
    send: (event) => unawaited(Sentry.captureEvent(event)),
    osName: Platform.isIOS ? "ios" : "android",
    osMajorFallback: Platform.isIOS
        ? iosMajorVersion(Platform.operatingSystemVersion)
        : null,
  );
  await SentryFlutter.init(
    (options) => configureDiagnosticsOptions(
      options,
      dsn: config.diagnosticsDsn,
      environment: diagnosticsEnvironment(config.apiBaseUrl),
      release:
          "tailtag_mobile@${packageInfo.version}+${packageInfo.buildNumber}",
      beforeSend: reporter.beforeSend,
    ),
    appRunner: () {
      startDiagnosticsObservers(reporter);
      runTailTagApp(config, diagnostics: reporter);
    },
  );
}

/// Starts the app with validated configuration available to Riverpod.
///
/// [diagnostics] is a `DiagnosticsReporter` only when diagnostics are on.
/// Its report code then shows in the account menu and on error banners.
void runTailTagApp(
  AppConfig config, {
  Diagnostics diagnostics = const NoDiagnostics(),
}) {
  registerFontLicenses();
  runApp(
    ProviderScope(
      overrides: [
        appConfigProvider.overrideWithValue(config),
        diagnosticsProvider.overrideWithValue(diagnostics),
        authTokenOverride,
      ],
      child: ReportCodeScope(
        code: switch (diagnostics) {
          DiagnosticsReporter(:final reportCode) => reportCode,
          _ => null,
        },
        child: const TailTagApp(),
      ),
    ),
  );
}
