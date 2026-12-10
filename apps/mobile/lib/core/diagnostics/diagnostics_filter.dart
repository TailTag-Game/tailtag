import "package:sentry_flutter/sentry_flutter.dart";
import "package:tailtag_mobile/core/api/api_failure.dart";
import "package:tailtag_mobile/core/auth/token_fetch_categories.dart";
import "package:tailtag_mobile/core/diagnostics/report_code.dart";

/// The kinds of report, as the `event_type` tag carries them.
abstract final class DiagnosticsEventType {
  /// An unhandled Dart error.
  static const crash = "crash";

  /// A failed API call.
  static const apiFailure = "api_failure";

  /// A failed Clerk token fetch.
  static const tokenFetchFailure = "token_fetch_failure";
}

/// The tag keys a report can carry. See
/// docs/architecture/mobile/diagnostics-privacy.md, section 2.
abstract final class DiagnosticsTag {
  /// The kind of report.
  static const eventType = "event_type";

  /// The report code of the launch.
  static const reportCode = "report_code";

  /// `android` or `ios`.
  static const osName = "os_name";

  /// The OS major version.
  static const osMajor = "os_major";

  /// The HTTP method.
  static const method = "http_request_method";

  /// The OpenAPI operation id.
  static const operationId = "operation_id";

  /// A value of `ApiFailureCategory`.
  static const failureCategory = "failure_category";

  /// The HTTP status.
  static const status = "http_response_status_code";

  /// Whole milliseconds.
  static const durationMs = "duration_ms";

  /// The `Rndr-Id` response header.
  static const rndrId = "rndr_id";

  /// The token fetch error category.
  static const tokenErrorCategory = "token_error_category";
}

/// The history breadcrumb categories and their data keys.
abstract final class DiagnosticsHistory {
  /// An app lifecycle change. Data key: `state`.
  static const lifecycle = "lifecycle";

  /// A network type change. Data key: `type`.
  static const network = "network";

  /// A failed API call. Data keys: the API tags and `not_sent`.
  static const apiFailure = "api_failure";

  /// The lifecycle state key.
  static const state = "state";

  /// The network type key.
  static const type = "type";

  /// Set to `true` when a token fetch failure stopped the request.
  static const notSent = "not_sent";
}

/// The environments a report can name.
const Set<String> diagnosticsEnvironments = {"development", "local", "unknown"};

final Set<String> _failureCategories = {
  for (final category in ApiFailureCategory.values) category.name,
};
const Set<String> _methods = {
  "GET",
  "POST",
  "PUT",
  "PATCH",
  "DELETE",
  "UNKNOWN",
};
const Set<String> _osNames = {"android", "ios"};
const Set<String> _lifecycleStates = {"opened", "resumed", "backgrounded"};
const Set<String> _networkTypes = {"wifi", "mobile", "none"};
final RegExp _release = RegExp(
  r"^tailtag_mobile@[0-9]+\.[0-9]+\.[0-9]+\+[0-9]+$",
);
// An operationId is a lower camel case identifier. A path, a query, or an
// entity ID cannot match it.
final RegExp _operationId = RegExp(r"^[a-z][A-Za-z0-9]{0,63}$");
final RegExp _status = RegExp(r"^[1-5][0-9]{2}$");
final RegExp _duration = RegExp(r"^[0-9]{1,7}$");
// The same pattern the API uses for `edge_request_id`.
final RegExp _rndrId = RegExp(r"^[A-Za-z0-9_-]{1,64}$");
final RegExp _osMajor = RegExp(r"^[0-9]{1,3}$");

const List<String> _commonTags = [
  DiagnosticsTag.eventType,
  DiagnosticsTag.reportCode,
  DiagnosticsTag.osName,
  DiagnosticsTag.osMajor,
];

const List<String> _apiFields = [
  DiagnosticsTag.method,
  DiagnosticsTag.operationId,
  DiagnosticsTag.failureCategory,
  DiagnosticsTag.status,
  DiagnosticsTag.durationMs,
  DiagnosticsTag.rndrId,
];

const Map<String, List<String>> _tagsByEventType = {
  DiagnosticsEventType.crash: _commonTags,
  DiagnosticsEventType.apiFailure: [..._commonTags, ..._apiFields],
  DiagnosticsEventType.tokenFetchFailure: [
    ..._commonTags,
    DiagnosticsTag.tokenErrorCategory,
  ],
};

bool _isAllowedValue(String key, String value) => switch (key) {
  DiagnosticsTag.eventType => _tagsByEventType.containsKey(value),
  DiagnosticsTag.reportCode => reportCodePattern.hasMatch(value),
  DiagnosticsTag.osName => _osNames.contains(value),
  DiagnosticsTag.osMajor => _osMajor.hasMatch(value),
  DiagnosticsTag.method => _methods.contains(value),
  DiagnosticsTag.operationId => _operationId.hasMatch(value),
  DiagnosticsTag.failureCategory => _failureCategories.contains(value),
  DiagnosticsTag.status => _status.hasMatch(value),
  DiagnosticsTag.durationMs => _duration.hasMatch(value),
  DiagnosticsTag.rndrId => _rndrId.hasMatch(value),
  DiagnosticsTag.tokenErrorCategory => tokenFetchErrorCategories.contains(
    value,
  ),
  _ => false,
};

/// Builds a new event that holds only the allowed fields of [event], or
/// returns null when [event] is not a report kind TailTag sends.
///
/// This is the final control before an event leaves the phone. It copies
/// allowed fields into a new event rather than deleting known fields, so a
/// field that a later SDK version adds is dropped. See
/// docs/architecture/mobile/diagnostics-privacy.md.
SentryEvent? filterDiagnosticsEvent(SentryEvent event) {
  final source = event.tags ?? const <String, String>{};
  final eventType = source[DiagnosticsTag.eventType];
  final allowedTags = _tagsByEventType[eventType];
  if (eventType == null || allowedTags == null) {
    return null;
  }

  final tags = <String, String>{
    for (final key in allowedTags)
      if (source[key] case final value? when _isAllowedValue(key, value))
        key: value,
  };

  final release = event.release;
  final environment = event.environment;
  final sdk = event.sdk;
  final isCrash = eventType == DiagnosticsEventType.crash;
  final exceptions = isCrash ? _exceptions(event.exceptions) : null;
  if (isCrash && (exceptions == null || exceptions.isEmpty)) {
    return null;
  }

  return SentryEvent(
    eventId: event.eventId,
    timestamp: event.timestamp,
    level: event.level == SentryLevel.fatal
        ? SentryLevel.fatal
        : SentryLevel.error,
    release: release != null && _release.hasMatch(release) ? release : null,
    environment:
        environment != null && diagnosticsEnvironments.contains(environment)
        ? environment
        : "unknown",
    sdk: sdk == null ? null : SdkVersion(name: sdk.name, version: sdk.version),
    tags: tags,
    exceptions: exceptions,
    breadcrumbs: _breadcrumbs(event.breadcrumbs),
    // A title and grouping built only from tag values that passed above.
    message: isCrash ? null : SentryMessage(_title(eventType, tags)),
    fingerprint: isCrash ? null : _fingerprint(eventType, tags),
  );
}

String _title(String eventType, Map<String, String> tags) => [
  eventType,
  if (eventType == DiagnosticsEventType.apiFailure) ...[
    tags[DiagnosticsTag.operationId] ?? "unknown",
    tags[DiagnosticsTag.failureCategory] ?? "unknown",
  ],
  if (eventType == DiagnosticsEventType.tokenFetchFailure)
    tags[DiagnosticsTag.tokenErrorCategory] ?? "unknown",
].join(" ");

List<String> _fingerprint(String eventType, Map<String, String> tags) =>
    _title(eventType, tags).split(" ");

List<SentryException>? _exceptions(List<SentryException>? source) => source
    ?.map(
      (exception) => SentryException(
        type: exception.type,
        // Exception messages can hold input text, so none is sent.
        value: null,
        stackTrace: switch (exception.stackTrace) {
          final stackTrace? => SentryStackTrace(
            frames: [for (final frame in stackTrace.frames) _frame(frame)],
          ),
          null => null,
        },
      ),
    )
    .toList();

SentryStackFrame _frame(SentryStackFrame frame) => SentryStackFrame(
  function: frame.function,
  module: frame.module,
  fileName: frame.fileName,
  absPath: frame.absPath,
  lineNo: frame.lineNo,
  colNo: frame.colNo,
  inApp: frame.inApp,
  platform: frame.platform,
  instructionAddr: frame.instructionAddr,
);

List<Breadcrumb> _breadcrumbs(List<Breadcrumb>? source) => [
  for (final breadcrumb in source ?? const <Breadcrumb>[])
    ?_breadcrumb(breadcrumb),
];

Breadcrumb? _breadcrumb(Breadcrumb breadcrumb) {
  final data = breadcrumb.data ?? const <String, dynamic>{};
  final Map<String, Object> kept;
  switch (breadcrumb.category) {
    case DiagnosticsHistory.lifecycle:
      final state = data[DiagnosticsHistory.state];
      if (state is! String || !_lifecycleStates.contains(state)) {
        return null;
      }
      kept = {DiagnosticsHistory.state: state};
    case DiagnosticsHistory.network:
      final type = data[DiagnosticsHistory.type];
      if (type is! String || !_networkTypes.contains(type)) {
        return null;
      }
      kept = {DiagnosticsHistory.type: type};
    case DiagnosticsHistory.apiFailure:
      kept = {
        for (final key in _apiFields)
          if (data[key] case final String value
              when _isAllowedValue(key, value))
            key: value,
        if (data[DiagnosticsHistory.notSent] == true)
          DiagnosticsHistory.notSent: true,
      };
    default:
      return null;
  }
  return Breadcrumb(
    timestamp: breadcrumb.timestamp,
    category: breadcrumb.category,
    data: kept,
  );
}
