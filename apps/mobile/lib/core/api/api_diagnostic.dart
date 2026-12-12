import "package:tailtag_mobile/core/api/api_failure.dart";

/// What the transport reports about one finished call.
///
/// The fields are an allow-list: no URL, query string, header, body, token,
/// or server `detail` can appear here.
final class ApiDiagnostic {
  /// Creates a diagnostic.
  const new({
    required this.method,
    required this.operationId,
    required this.statusCode,
    required this.duration,
    required this.failure,
    this.rndrId,
    this.notSent = false,
  });

  /// The HTTP method, or `UNKNOWN` if the request never reached the wire.
  final String method;

  /// The OpenAPI operation id, such as `meRetrieve`.
  final String operationId;

  /// Null when no response was received.
  final int? statusCode;

  /// How long the call took.
  final Duration duration;

  /// Null when the call succeeded.
  final ApiFailureCategory? failure;

  /// The `Rndr-Id` response header: Render's edge request ID, which the API
  /// logs as `edge_request_id`. Null when no response arrived or the response
  /// had no such header.
  final String? rndrId;

  /// True when the token provider failed, so the request was never sent
  /// (#540).
  final bool notSent;

  @override
  String toString() =>
      "ApiDiagnostic($method $operationId, status: $statusCode, "
      "duration: ${duration.inMilliseconds}ms, failure: ${failure?.name}, "
      "rndrId: $rndrId, notSent: $notSent)";
}

/// Receives one [ApiDiagnostic] per finished call.
typedef ApiDiagnosticSink = void Function(ApiDiagnostic diagnostic);
