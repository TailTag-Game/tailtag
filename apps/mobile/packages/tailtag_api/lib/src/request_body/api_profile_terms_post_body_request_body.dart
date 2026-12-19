// Generated code - do not modify by hand

// ignore_for_file: no_leading_underscores_for_library_prefixes

import 'dart:core' as _i3;

import 'package:meta/meta.dart' as _i1;
import 'package:tailtag_api/src/model/profile_terms.dart' as _i2;

@_i1.immutable
sealed class ApiProfileTermsPostBodyRequestBody {
  const ApiProfileTermsPostBodyRequestBody();
}

@_i1.immutable
class ApiProfileTermsPostBodyRequestBodyJson
    extends ApiProfileTermsPostBodyRequestBody {
  const ApiProfileTermsPostBodyRequestBodyJson(this.value);

  final _i2.ProfileTerms value;

  @_i3.override
  _i3.bool operator ==(_i3.Object other) {
    if (_i3.identical(this, other)) return true;
    return other is ApiProfileTermsPostBodyRequestBodyJson &&
        other.value == this.value;
  }

  @_i3.override
  _i3.int get hashCode => this.value.hashCode;
}

@_i1.immutable
class ApiProfileTermsPostBodyRequestBodyXWwwFormUrlencoded
    extends ApiProfileTermsPostBodyRequestBody {
  const ApiProfileTermsPostBodyRequestBodyXWwwFormUrlencoded(this.value);

  final _i2.ProfileTerms value;

  @_i3.override
  _i3.bool operator ==(_i3.Object other) {
    if (_i3.identical(this, other)) return true;
    return other is ApiProfileTermsPostBodyRequestBodyXWwwFormUrlencoded &&
        other.value == this.value;
  }

  @_i3.override
  _i3.int get hashCode => this.value.hashCode;
}

@_i1.immutable
class ApiProfileTermsPostBodyRequestBodyFormData
    extends ApiProfileTermsPostBodyRequestBody {
  const ApiProfileTermsPostBodyRequestBodyFormData(this.value);

  final _i2.ProfileTerms value;

  @_i3.override
  _i3.bool operator ==(_i3.Object other) {
    if (_i3.identical(this, other)) return true;
    return other is ApiProfileTermsPostBodyRequestBodyFormData &&
        other.value == this.value;
  }

  @_i3.override
  _i3.int get hashCode => this.value.hashCode;
}
