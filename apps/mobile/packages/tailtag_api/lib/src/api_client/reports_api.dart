// Generated code - do not modify by hand

// ignore_for_file: no_leading_underscores_for_library_prefixes

import 'dart:core' as _i3;

import 'package:http/http.dart' as _i6;
import 'package:tailtag_api/src/model/report_payload.dart' as _i7;
import 'package:tailtag_api/src/operation/reports_create.dart' as _i2;
import 'package:tailtag_api/src/response_wrapper/reports_create_response.dart'
    as _i5;
import 'package:tailtag_api/src/server/server.dart' as _i1;
import 'package:tonik_util/tonik_util.dart' as _i4;

class ReportsApi {
  ReportsApi(_i1.Server server)
    : _reportsCreate = _i2.ReportsCreate(server.baseUrl, () => server.client);

  final _i2.ReportsCreate _reportsCreate;

  /// Report a suit or a player from a scanned tag, a catch request, or a catch. The server finds the target from the source. A repeat of an open report returns 200 and stores nothing.
  ///
  /// Security:
  /// - HTTP Bearer
  _i3.Future<_i4.TonikResult<_i5.ReportsCreateResponse, _i6.Response>>
  reportsCreate({
    required _i7.ReportPayload body,
    _i4.TonikCancellation? cancellation,
  }) async => this._reportsCreate(body: body, cancellation: cancellation);
}
