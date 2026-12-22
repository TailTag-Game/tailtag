// Generated code - do not modify by hand

// ignore_for_file: no_leading_underscores_for_library_prefixes

import 'dart:core' as _i2;

import 'package:meta/meta.dart' as _i1;
import 'package:tailtag_api/src/model/api_account_apple_revocation_post401_body_model.dart'
    as _i4;
import 'package:tailtag_api/src/model/apple_revocation_error.dart' as _i3;

sealed class AccountAppleRevocationCreateResponse {
  const AccountAppleRevocationCreateResponse();
}

@_i1.immutable
class AccountAppleRevocationCreateResponse204
    extends AccountAppleRevocationCreateResponse {
  const AccountAppleRevocationCreateResponse204();

  @_i2.override
  _i2.bool operator ==(_i2.Object other) {
    if (_i2.identical(this, other)) return true;
    return other is AccountAppleRevocationCreateResponse204;
  }

  @_i2.override
  _i2.int get hashCode => this.runtimeType.hashCode;
}

@_i1.immutable
class AccountAppleRevocationCreateResponse400
    extends AccountAppleRevocationCreateResponse {
  const AccountAppleRevocationCreateResponse400({required this.body});

  final _i3.AppleRevocationError body;

  @_i2.override
  _i2.bool operator ==(_i2.Object other) {
    if (_i2.identical(this, other)) return true;
    return other is AccountAppleRevocationCreateResponse400 &&
        other.body == this.body;
  }

  @_i2.override
  _i2.int get hashCode => this.body.hashCode;
}

@_i1.immutable
class AccountAppleRevocationCreateResponse401
    extends AccountAppleRevocationCreateResponse {
  const AccountAppleRevocationCreateResponse401({required this.body});

  final _i4.ApiAccountAppleRevocationPost401BodyModel body;

  @_i2.override
  _i2.bool operator ==(_i2.Object other) {
    if (_i2.identical(this, other)) return true;
    return other is AccountAppleRevocationCreateResponse401 &&
        other.body == this.body;
  }

  @_i2.override
  _i2.int get hashCode => this.body.hashCode;
}

@_i1.immutable
class AccountAppleRevocationCreateResponse409
    extends AccountAppleRevocationCreateResponse {
  const AccountAppleRevocationCreateResponse409({required this.body});

  final _i3.AppleRevocationError body;

  @_i2.override
  _i2.bool operator ==(_i2.Object other) {
    if (_i2.identical(this, other)) return true;
    return other is AccountAppleRevocationCreateResponse409 &&
        other.body == this.body;
  }

  @_i2.override
  _i2.int get hashCode => this.body.hashCode;
}

@_i1.immutable
class AccountAppleRevocationCreateResponse503
    extends AccountAppleRevocationCreateResponse {
  const AccountAppleRevocationCreateResponse503({required this.body});

  final _i3.AppleRevocationError body;

  @_i2.override
  _i2.bool operator ==(_i2.Object other) {
    if (_i2.identical(this, other)) return true;
    return other is AccountAppleRevocationCreateResponse503 &&
        other.body == this.body;
  }

  @_i2.override
  _i2.int get hashCode => this.body.hashCode;
}
