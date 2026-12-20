// Generated code - do not modify by hand

// ignore_for_file: no_leading_underscores_for_library_prefixes

import 'dart:core' as _i3;

import 'package:meta/meta.dart' as _i1;
import 'package:tailtag_api/src/model/report_error.dart' as _i4;
import 'package:tailtag_api/src/model/report_received.dart' as _i2;
import 'package:tailtag_api/src/response/api_reports_post429_response.dart'
    as _i5;

sealed class ReportsCreateResponse {
  const ReportsCreateResponse();
}

@_i1.immutable
class ReportsCreateResponse201 extends ReportsCreateResponse {
  const ReportsCreateResponse201({required this.body});

  final _i2.ReportReceived body;

  @_i3.override
  _i3.bool operator ==(_i3.Object other) {
    if (_i3.identical(this, other)) return true;
    return other is ReportsCreateResponse201 && other.body == this.body;
  }

  @_i3.override
  _i3.int get hashCode => this.body.hashCode;
}

@_i1.immutable
class ReportsCreateResponse200 extends ReportsCreateResponse {
  const ReportsCreateResponse200({required this.body});

  final _i2.ReportReceived body;

  @_i3.override
  _i3.bool operator ==(_i3.Object other) {
    if (_i3.identical(this, other)) return true;
    return other is ReportsCreateResponse200 && other.body == this.body;
  }

  @_i3.override
  _i3.int get hashCode => this.body.hashCode;
}

@_i1.immutable
class ReportsCreateResponse400 extends ReportsCreateResponse {
  const ReportsCreateResponse400({required this.body});

  final _i4.ReportError body;

  @_i3.override
  _i3.bool operator ==(_i3.Object other) {
    if (_i3.identical(this, other)) return true;
    return other is ReportsCreateResponse400 && other.body == this.body;
  }

  @_i3.override
  _i3.int get hashCode => this.body.hashCode;
}

@_i1.immutable
class ReportsCreateResponse401 extends ReportsCreateResponse {
  const ReportsCreateResponse401();

  @_i3.override
  _i3.bool operator ==(_i3.Object other) {
    if (_i3.identical(this, other)) return true;
    return other is ReportsCreateResponse401;
  }

  @_i3.override
  _i3.int get hashCode => this.runtimeType.hashCode;
}

@_i1.immutable
class ReportsCreateResponse404 extends ReportsCreateResponse {
  const ReportsCreateResponse404({required this.body});

  final _i4.ReportError body;

  @_i3.override
  _i3.bool operator ==(_i3.Object other) {
    if (_i3.identical(this, other)) return true;
    return other is ReportsCreateResponse404 && other.body == this.body;
  }

  @_i3.override
  _i3.int get hashCode => this.body.hashCode;
}

@_i1.immutable
class ReportsCreateResponse409 extends ReportsCreateResponse {
  const ReportsCreateResponse409({required this.body});

  final _i4.ReportError body;

  @_i3.override
  _i3.bool operator ==(_i3.Object other) {
    if (_i3.identical(this, other)) return true;
    return other is ReportsCreateResponse409 && other.body == this.body;
  }

  @_i3.override
  _i3.int get hashCode => this.body.hashCode;
}

@_i1.immutable
class ReportsCreateResponse429 extends ReportsCreateResponse {
  const ReportsCreateResponse429({required this.body});

  final _i5.ApiReportsPost429Response body;

  @_i3.override
  _i3.bool operator ==(_i3.Object other) {
    if (_i3.identical(this, other)) return true;
    return other is ReportsCreateResponse429 && other.body == this.body;
  }

  @_i3.override
  _i3.int get hashCode => this.body.hashCode;
}
