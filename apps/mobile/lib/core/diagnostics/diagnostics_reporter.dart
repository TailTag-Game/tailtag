import "dart:collection";

import "package:sentry_flutter/sentry_flutter.dart";
import "package:tailtag_mobile/core/api/api_diagnostic.dart";
import "package:tailtag_mobile/core/api/api_failure.dart";
import "package:tailtag_mobile/core/diagnostics/diagnostics_filter.dart";

/// The app lifecycle states that the history records.
enum DiagnosticsLifecycle {
  /// The first frame of a launch.
  opened,

  /// The app came back to the foreground.
  resumed,

  /// The app was paused or hidden.
  backgrounded,
}

/// The network types that the history records.
enum DiagnosticsNetwork {
  /// Wi-Fi.
  wifi,

  /// Mobile data.
  mobile,

  /// No network.
  none,
}

/// Receives the diagnostics events of the app. The no-op default is used
/// whenever diagnostics are off.
abstract interface class Diagnostics {
  /// Records one finished API call.
  void recordApiCall(ApiDiagnostic diagnostic);

  /// Records a failed Clerk token fetch, by its error category name.
  void recordTokenFetchFailure(String category);

  /// Records an app lifecycle change.
  void recordLifecycle(DiagnosticsLifecycle state);

  /// Records a network type change.
  void recordNetwork(DiagnosticsNetwork type);
}

/// Diagnostics that record and send nothing: debug builds, profile builds,
/// tests, and release builds with no DSN.
final class NoDiagnostics implements Diagnostics {
  /// Creates the no-op diagnostics.
  const new();

  @override
  void recordApiCall(ApiDiagnostic diagnostic) {}

  @override
  void recordTokenFetchFailure(String category) {}

  @override
  void recordLifecycle(DiagnosticsLifecycle state) {}

  @override
  void recordNetwork(DiagnosticsNetwork type) {}
}

/// Hands one report to the Sentry SDK, normally `Sentry.captureEvent`.
typedef DiagnosticsSend = void Function(SentryEvent event);

/// The failure categories that send a report. The rest are normal results
/// of play, so they go into the history only.
const Set<ApiFailureCategory> reportedApiFailures = {
  ApiFailureCategory.connectivity,
  ApiFailureCategory.timeout,
  ApiFailureCategory.unauthenticated,
  ApiFailureCategory.rateLimited,
  ApiFailureCategory.server,
  ApiFailureCategory.unexpected,
};

/// Decides which failures become reports, keeps the history, and prepares
/// every event in the Sentry `beforeSend` hook (#581).
///
/// See docs/architecture/mobile/diagnostics-privacy.md, sections 4 and 5.
final class DiagnosticsReporter implements Diagnostics {
  /// Creates a reporter for one launch.
  ///
  /// `osName` is `android` or `ios`. `osMajorFallback` is used only when the
  /// event holds no native OS version.
  new({
    required this.reportCode,
    required this._send,
    required this._osName,
    this._osMajorFallback,
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;

  /// How long the history keeps an entry.
  static const historyWindow = Duration(minutes: 5);

  /// The most entries the history keeps.
  static const maxHistoryEntries = 100;

  /// Reports of one kind within this time of the last one are merged.
  static const mergeWindow = Duration(seconds: 60);

  /// The most reports that one launch sends.
  static const maxReportsPerLaunch = 25;

  /// The report code of this launch.
  final String reportCode;

  final DiagnosticsSend _send;
  final String _osName;
  final String? _osMajorFallback;
  final DateTime Function() _now;
  final Queue<Breadcrumb> _history = Queue<Breadcrumb>();
  final Map<String, DateTime> _lastReported = {};
  int _sent = 0;

  @override
  void recordApiCall(ApiDiagnostic diagnostic) {
    final failure = diagnostic.failure;
    if (failure == null) {
      return;
    }
    final fields = <String, String>{
      DiagnosticsTag.method: diagnostic.method,
      DiagnosticsTag.operationId: diagnostic.operationId,
      DiagnosticsTag.failureCategory: failure.name,
      if (diagnostic.statusCode case final status?)
        DiagnosticsTag.status: "$status",
      DiagnosticsTag.durationMs: "${diagnostic.duration.inMilliseconds}",
      DiagnosticsTag.rndrId: ?diagnostic.rndrId,
    };
    _remember(DiagnosticsHistory.apiFailure, {
      ...fields,
      if (diagnostic.notSent) DiagnosticsHistory.notSent: true,
    });
    // A token fetch failure already sent its own report for this call.
    if (diagnostic.notSent || !reportedApiFailures.contains(failure)) {
      return;
    }
    _report("api:${diagnostic.operationId}:${failure.name}", {
      DiagnosticsTag.eventType: DiagnosticsEventType.apiFailure,
      ...fields,
    });
  }

  @override
  void recordTokenFetchFailure(String category) {
    _report("token:$category", {
      DiagnosticsTag.eventType: DiagnosticsEventType.tokenFetchFailure,
      DiagnosticsTag.tokenErrorCategory: category,
    });
  }

  @override
  void recordLifecycle(DiagnosticsLifecycle state) => _remember(
    DiagnosticsHistory.lifecycle,
    {DiagnosticsHistory.state: state.name},
  );

  @override
  void recordNetwork(DiagnosticsNetwork type) => _remember(
    DiagnosticsHistory.network,
    {DiagnosticsHistory.type: type.name},
  );

  /// The Sentry `beforeSend` hook. It runs for every Dart event: the reports
  /// above and the unhandled errors that the SDK captures.
  ///
  /// It adds the report code, the OS facts, and the history, enforces the
  /// launch limit, and returns only what [filterDiagnosticsEvent] keeps.
  SentryEvent? beforeSend(SentryEvent event, Hint hint) {
    if (_sent >= maxReportsPerLaunch) {
      return null;
    }
    final tags = {...?event.tags};
    if (!tags.containsKey(DiagnosticsTag.eventType) &&
        (event.exceptions?.isNotEmpty ?? false)) {
      tags[DiagnosticsTag.eventType] = DiagnosticsEventType.crash;
    }
    tags[DiagnosticsTag.reportCode] = reportCode;
    tags[DiagnosticsTag.osName] = _osName;
    if (_osMajor(event) case final major?) {
      tags[DiagnosticsTag.osMajor] = major;
    }
    event
      ..tags = tags
      ..breadcrumbs = _recentHistory();
    final filtered = filterDiagnosticsEvent(event);
    if (filtered != null) {
      _sent++;
    }
    return filtered;
  }

  void _report(String kind, Map<String, String> tags) {
    final now = _now();
    final last = _lastReported[kind];
    if (last != null && now.difference(last) < mergeWindow) {
      return;
    }
    _lastReported[kind] = now;
    _send(SentryEvent(level: SentryLevel.error, tags: tags));
  }

  void _remember(String category, Map<String, Object> data) {
    _history.add(
      Breadcrumb(timestamp: _now().toUtc(), category: category, data: data),
    );
    _trim();
  }

  List<Breadcrumb> _recentHistory() {
    _trim();
    return _history.toList();
  }

  void _trim() {
    final oldest = _now().toUtc().subtract(historyWindow);
    while (_history.isNotEmpty &&
        (_history.length > maxHistoryEntries ||
            _history.first.timestamp.isBefore(oldest))) {
      _history.removeFirst();
    }
  }

  String? _osMajor(SentryEvent event) {
    final version = event.contexts.operatingSystem?.version;
    final major = version == null
        ? null
        : RegExp(r"^\d{1,3}").firstMatch(version)?.group(0);
    return major ?? _osMajorFallback;
  }
}
