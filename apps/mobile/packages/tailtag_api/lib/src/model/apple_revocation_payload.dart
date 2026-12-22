// Generated code - do not modify by hand

// ignore_for_file: no_leading_underscores_for_library_prefixes

import 'dart:convert' as _i4;
import 'dart:core' as _i3;

import 'package:meta/meta.dart' as _i2;
import 'package:tonik_util/tonik_util.dart' as _i1;

@_i2.immutable
class AppleRevocationPayload extends _i1.ObjectParameterEncodable
    implements _i1.UriEncodable {
  const AppleRevocationPayload({required this.authorizationCode});

  factory AppleRevocationPayload.fromSimple(
    _i3.String? value, {
    required _i3.bool explode,
    _i3.bool isHeader = false,
  }) {
    final _$values = value.decodeObject(
      explode: explode,
      explodeSeparator: ',',
      expectedKeys: {r'authorization_code'},
      listKeys: {},
      context: r'AppleRevocationPayload',
      isHeader: isHeader,
      percentDecodeKeys: false,
    );
    return AppleRevocationPayload(
      authorizationCode: _$values[r'authorization_code'].decodeSimpleString(
        context: r'AppleRevocationPayload.authorization_code',
      ),
    );
  }

  factory AppleRevocationPayload.fromJson(_i3.Object? json) {
    final _$map = json.decodeMap(context: r'AppleRevocationPayload');
    return AppleRevocationPayload(
      authorizationCode: _$map[r'authorization_code'].decodeJsonString(
        context: r'AppleRevocationPayload.authorization_code',
      ),
    );
  }

  factory AppleRevocationPayload.fromForm(
    _i3.String? value, {
    required _i3.bool explode,
  }) {
    final _$values = value.decodeObject(
      explode: explode,
      explodeSeparator: '&',
      expectedKeys: {r'authorization_code'},
      listKeys: {},
      context: r'AppleRevocationPayload',
    );
    return AppleRevocationPayload(
      authorizationCode: _$values[r'authorization_code'].decodeFormString(
        context: r'AppleRevocationPayload.authorization_code',
      ),
    );
  }

  final _i3.String authorizationCode;

  @_i3.override
  _i3.Object? toJson() => {r'authorization_code': this.authorizationCode};

  AppleRevocationPayload Function({_i3.String? authorizationCode})
  get copyWith {
    return ({_i3.String? authorizationCode}) => AppleRevocationPayload(
      authorizationCode: authorizationCode ?? this.authorizationCode,
    );
  }

  @_i3.override
  _i3.bool operator ==(_i3.Object other) {
    if (_i3.identical(this, other)) return true;
    return other is AppleRevocationPayload &&
        other.authorizationCode == this.authorizationCode;
  }

  @_i3.override
  _i3.int get hashCode => this.authorizationCode.hashCode;

  _i1.EncodingShape get currentEncodingShape => _i1.EncodingShape.complex;

  @_i3.override
  _i3.Map<_i3.String, _i1.PropertyValue> parameterProperties({
    _i3.bool allowEmpty = true,
  }) {
    final _$result = <_i3.String, _i1.PropertyValue>{};
    _$result[r'authorization_code'] = _i1.PropertyValue.scalar(
      this.authorizationCode,
    );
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
      r'Cannot uriEncode AppleRevocationPayload: complex types cannot be URI-encoded',
    );
  }
}
