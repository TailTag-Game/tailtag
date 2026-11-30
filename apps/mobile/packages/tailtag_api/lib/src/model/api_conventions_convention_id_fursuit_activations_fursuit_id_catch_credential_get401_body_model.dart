// Generated code - do not modify by hand

// ignore_for_file: no_leading_underscores_for_library_prefixes

import 'dart:convert' as _i4;
import 'dart:core' as _i3;

import 'package:meta/meta.dart' as _i2;
import 'package:tonik_util/tonik_util.dart' as _i1;

@_i2.immutable
class ApiConventionsConventionIdFursuitActivationsFursuitIdCatchCredentialGet401BodyModel
    extends _i1.ObjectParameterEncodable
    implements _i1.UriEncodable {
  const ApiConventionsConventionIdFursuitActivationsFursuitIdCatchCredentialGet401BodyModel({
    required this.detail,
    this.code,
  });

  factory ApiConventionsConventionIdFursuitActivationsFursuitIdCatchCredentialGet401BodyModel.fromSimple(
    _i3.String? value, {
    required _i3.bool explode,
    _i3.bool isHeader = false,
  }) {
    final _$values = value.decodeObject(
      explode: explode,
      explodeSeparator: ',',
      expectedKeys: {r'detail', r'code'},
      listKeys: {},
      context: r'ApiConventionsConventionIdFursuitActivationsFursuitIdCatchCredentialGet401BodyModel',
      isHeader: isHeader,
      percentDecodeKeys: false,
    );
    return ApiConventionsConventionIdFursuitActivationsFursuitIdCatchCredentialGet401BodyModel(
      detail: _$values[r'detail'].decodeSimpleString(
        context: r'ApiConventionsConventionIdFursuitActivationsFursuitIdCatchCredentialGet401BodyModel.detail',
      ),
      code: _$values[r'code'].decodeSimpleNullableString(
        context: r'ApiConventionsConventionIdFursuitActivationsFursuitIdCatchCredentialGet401BodyModel.code',
      ),
    );
  }

  factory ApiConventionsConventionIdFursuitActivationsFursuitIdCatchCredentialGet401BodyModel.fromJson(
    _i3.Object? json,
  ) {
    final _$map = json.decodeMap(
      context: r'ApiConventionsConventionIdFursuitActivationsFursuitIdCatchCredentialGet401BodyModel',
    );
    return ApiConventionsConventionIdFursuitActivationsFursuitIdCatchCredentialGet401BodyModel(
      detail: _$map[r'detail'].decodeJsonString(
        context: r'ApiConventionsConventionIdFursuitActivationsFursuitIdCatchCredentialGet401BodyModel.detail',
      ),
      code: _$map[r'code'].decodeJsonNullableString(
        context: r'ApiConventionsConventionIdFursuitActivationsFursuitIdCatchCredentialGet401BodyModel.code',
      ),
    );
  }

  factory ApiConventionsConventionIdFursuitActivationsFursuitIdCatchCredentialGet401BodyModel.fromForm(
    _i3.String? value, {
    required _i3.bool explode,
  }) {
    final _$values = value.decodeObject(
      explode: explode,
      explodeSeparator: '&',
      expectedKeys: {r'detail', r'code'},
      listKeys: {},
      context: r'ApiConventionsConventionIdFursuitActivationsFursuitIdCatchCredentialGet401BodyModel',
    );
    return ApiConventionsConventionIdFursuitActivationsFursuitIdCatchCredentialGet401BodyModel(
      detail: _$values[r'detail'].decodeFormString(
        context: r'ApiConventionsConventionIdFursuitActivationsFursuitIdCatchCredentialGet401BodyModel.detail',
      ),
      code: _$values[r'code'].decodeFormNullableString(
        context: r'ApiConventionsConventionIdFursuitActivationsFursuitIdCatchCredentialGet401BodyModel.code',
      ),
    );
  }

  final _i3.String detail;

  final _i3.String? code;

  @_i3.override
  _i3.Object? toJson() => {
    r'detail': this.detail,
    if (this.code != null) r'code': this.code,
  };

  ApiConventionsConventionIdFursuitActivationsFursuitIdCatchCredentialGet401BodyModel
  Function({_i3.String? detail, _i3.String? code})
  get copyWith {
    const _i3.Object _sentinel = _i3.Object();
    return ({_i3.String? detail, _i3.Object? code = _sentinel}) =>
        ApiConventionsConventionIdFursuitActivationsFursuitIdCatchCredentialGet401BodyModel(
          detail: detail ?? this.detail,
          code: _i3.identical(code, _sentinel)
              ? this.code
              : (code as _i3.String?),
        );
  }

  @_i3.override
  _i3.bool operator ==(_i3.Object other) {
    if (_i3.identical(this, other)) return true;
    return other
            is ApiConventionsConventionIdFursuitActivationsFursuitIdCatchCredentialGet401BodyModel &&
        other.detail == this.detail &&
        other.code == this.code;
  }

  @_i3.override
  _i3.int get hashCode {
    return _i3.Object.hashAll([this.detail, this.code]);
  }

  _i1.EncodingShape get currentEncodingShape => _i1.EncodingShape.complex;

  @_i3.override
  _i3.Map<_i3.String, _i1.PropertyValue> parameterProperties({
    _i3.bool allowEmpty = true,
  }) {
    final _$result = <_i3.String, _i1.PropertyValue>{};
    _$result[r'detail'] = _i1.PropertyValue.scalar(this.detail);
    if (this.code != null) {
      _$result[r'code'] = _i1.PropertyValue.scalar(this.code!);
    }
    return _$result;
  }

  @_i3.override
  _i3.String uriEncode({
    required _i3.bool allowEmpty,
    required _i4.Encoding textEncoding,
    _i3.bool useQueryComponent = false,
    _i3.bool allowReserved = false,
  }) {
    throw _i1.EncodingException(
      r'Cannot uriEncode ApiConventionsConventionIdFursuitActivationsFursuitIdCatchCredentialGet401BodyModel: complex types cannot be URI-encoded',
    );
  }
}
