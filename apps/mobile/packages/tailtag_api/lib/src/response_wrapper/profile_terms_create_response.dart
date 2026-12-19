// Generated code - do not modify by hand

// ignore_for_file: no_leading_underscores_for_library_prefixes

import 'dart:core' as _i3;

import 'package:meta/meta.dart' as _i1;
import 'package:tailtag_api/src/model/api_profile_terms_post200_body_model.dart'
    as _i2;

sealed class ProfileTermsCreateResponse {
  const ProfileTermsCreateResponse();
}

@_i1.immutable
class ProfileTermsCreateResponse200 extends ProfileTermsCreateResponse {
  const ProfileTermsCreateResponse200({required this.body});

  final _i2.ApiProfileTermsPost200BodyModel body;

  @_i3.override
  _i3.bool operator ==(_i3.Object other) {
    if (_i3.identical(this, other)) return true;
    return other is ProfileTermsCreateResponse200 && other.body == this.body;
  }

  @_i3.override
  _i3.int get hashCode => this.body.hashCode;
}

@_i1.immutable
class ProfileTermsCreateResponse400 extends ProfileTermsCreateResponse {
  const ProfileTermsCreateResponse400();

  @_i3.override
  _i3.bool operator ==(_i3.Object other) {
    if (_i3.identical(this, other)) return true;
    return other is ProfileTermsCreateResponse400;
  }

  @_i3.override
  _i3.int get hashCode => this.runtimeType.hashCode;
}

@_i1.immutable
class ProfileTermsCreateResponse401 extends ProfileTermsCreateResponse {
  const ProfileTermsCreateResponse401();

  @_i3.override
  _i3.bool operator ==(_i3.Object other) {
    if (_i3.identical(this, other)) return true;
    return other is ProfileTermsCreateResponse401;
  }

  @_i3.override
  _i3.int get hashCode => this.runtimeType.hashCode;
}

@_i1.immutable
class ProfileTermsCreateResponse403 extends ProfileTermsCreateResponse {
  const ProfileTermsCreateResponse403();

  @_i3.override
  _i3.bool operator ==(_i3.Object other) {
    if (_i3.identical(this, other)) return true;
    return other is ProfileTermsCreateResponse403;
  }

  @_i3.override
  _i3.int get hashCode => this.runtimeType.hashCode;
}
