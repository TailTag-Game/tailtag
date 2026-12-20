import "package:tailtag_api/tailtag_api.dart" as api;
import "package:tailtag_mobile/core/api/api_cancellation.dart";
import "package:tailtag_mobile/core/api/api_failure.dart";
import "package:tailtag_mobile/core/api/api_transport.dart";
import "package:tailtag_mobile/core/reports/report_models.dart";

/// Sends player reports.
///
/// Wire types stay inside this class: callers get a result or an
/// [ApiFailure]. A scanned payload goes only into the request body, never
/// into a path, a query, or a diagnostic.
final class ReportRepository {
  /// Creates a repository over the shared [_transport].
  const new(this._transport);

  final ApiTransport _transport;

  /// Reports [subject] for [reason], with an optional [note].
  ///
  /// A repeat of an open report also succeeds, so the caller never needs to
  /// tell the two answers apart.
  Future<void> submit(
    ReportSubject subject,
    ReportReason reason, {
    String? note,
    ApiCancellation? cancellation,
  }) async {
    final trimmed = note?.trim();
    final source = subject.source;
    final body = api.ReportPayload(
      target: switch (subject.target) {
        ReportTarget.suit => api.ReportPayloadTargetModel.suit,
        ReportTarget.player => api.ReportPayloadTargetModel.player,
      },
      reason: switch (reason) {
        ReportReason.inappropriatePhoto =>
          api.ReportPayloadReasonModel.inappropriatePhoto,
        ReportReason.inappropriateName =>
          api.ReportPayloadReasonModel.inappropriateName,
        ReportReason.inappropriateBio =>
          api.ReportPayloadReasonModel.inappropriateBio,
        ReportReason.harassment => api.ReportPayloadReasonModel.harassment,
        ReportReason.impersonation =>
          api.ReportPayloadReasonModel.impersonation,
        ReportReason.under18 => api.ReportPayloadReasonModel.under18,
        ReportReason.other => api.ReportPayloadReasonModel.other,
      },
      tagPayload: switch (source) {
        ReportTagSource(:final payload) => payload.value,
        _ => null,
      },
      catchRequestId: switch (source) {
        ReportRequestSource(:final requestId) => requestId,
        _ => null,
      },
      catchId: switch (source) {
        ReportCatchSource(:final catchId) => catchId,
        _ => null,
      },
      note: trimmed == null || trimmed.isEmpty ? null : trimmed,
    );
    final response = await _transport.execute(
      operationId: "reportsCreate",
      cancellation: cancellation,
      call: (token) =>
          _transport.reports.reportsCreate(body: body, cancellation: token),
    );
    switch (response) {
      case api.ReportsCreateResponse201() || api.ReportsCreateResponse200():
        return;
      // The transport throws for every non-2xx status before this point.
      case api.ReportsCreateResponse():
        throw const ApiUnexpectedFailure();
    }
  }
}
