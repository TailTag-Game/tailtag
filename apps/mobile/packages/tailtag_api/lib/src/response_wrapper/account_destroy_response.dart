// Generated code - do not modify by hand

// ignore_for_file: no_leading_underscores_for_library_prefixes

import 'dart:core' as _i2;

import 'package:meta/meta.dart' as _i1;
import 'package:tailtag_api/src/model/api_account_delete401_body_model.dart'
    as _i3;
import 'package:tailtag_api/src/model/api_account_delete409_body_model.dart'
    as _i4;
import 'package:tailtag_api/src/model/api_account_delete503_body_model.dart'
    as _i5;

sealed class AccountDestroyResponse {
  const AccountDestroyResponse();
}

@_i1.immutable
class AccountDestroyResponse204 extends AccountDestroyResponse {
  const AccountDestroyResponse204();

  @_i2.override
  _i2.bool operator ==(_i2.Object other) {
    if (_i2.identical(this, other)) return true;
    return other is AccountDestroyResponse204;
  }

  @_i2.override
  _i2.int get hashCode => this.runtimeType.hashCode;
}

@_i1.immutable
class AccountDestroyResponse401 extends AccountDestroyResponse {
  const AccountDestroyResponse401({required this.body});

  final _i3.ApiAccountDelete401BodyModel body;

  @_i2.override
  _i2.bool operator ==(_i2.Object other) {
    if (_i2.identical(this, other)) return true;
    return other is AccountDestroyResponse401 && other.body == this.body;
  }

  @_i2.override
  _i2.int get hashCode => this.body.hashCode;
}

@_i1.immutable
class AccountDestroyResponse409 extends AccountDestroyResponse {
  const AccountDestroyResponse409({required this.body});

  final _i4.ApiAccountDelete409BodyModel body;

  @_i2.override
  _i2.bool operator ==(_i2.Object other) {
    if (_i2.identical(this, other)) return true;
    return other is AccountDestroyResponse409 && other.body == this.body;
  }

  @_i2.override
  _i2.int get hashCode => this.body.hashCode;
}

@_i1.immutable
class AccountDestroyResponse503 extends AccountDestroyResponse {
  const AccountDestroyResponse503({required this.body});

  final _i5.ApiAccountDelete503BodyModel body;

  @_i2.override
  _i2.bool operator ==(_i2.Object other) {
    if (_i2.identical(this, other)) return true;
    return other is AccountDestroyResponse503 && other.body == this.body;
  }

  @_i2.override
  _i2.int get hashCode => this.body.hashCode;
}
