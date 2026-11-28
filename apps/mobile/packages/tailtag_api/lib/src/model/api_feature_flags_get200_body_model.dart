// Generated code - do not modify by hand

// ignore_for_file: no_leading_underscores_for_library_prefixes

import 'dart:convert' as _i4;
import 'dart:core' as _i3;

import 'package:meta/meta.dart' as _i2;
import 'package:tonik_util/tonik_util.dart' as _i1;

@_i2.immutable
class ApiFeatureFlagsGet200BodyModel extends _i1.ObjectParameterEncodable
    implements _i1.UriEncodable {
  const ApiFeatureFlagsGet200BodyModel({required this.passkeysEnabled});

  factory ApiFeatureFlagsGet200BodyModel.fromSimple(
    _i3.String? value, {
    required _i3.bool explode,
    _i3.bool isHeader = false,
  }) {
    final _$values = value.decodeObject(
      explode: explode,
      explodeSeparator: ',',
      expectedKeys: {r'passkeys_enabled'},
      listKeys: {},
      context: r'ApiFeatureFlagsGet200BodyModel',
      isHeader: isHeader,
      percentDecodeKeys: false,
    );
    return ApiFeatureFlagsGet200BodyModel(
      passkeysEnabled: _$values[r'passkeys_enabled'].decodeSimpleBool(
        context: r'ApiFeatureFlagsGet200BodyModel.passkeys_enabled',
      ),
    );
  }

  factory ApiFeatureFlagsGet200BodyModel.fromJson(_i3.Object? json) {
    final _$map = json.decodeMap(context: r'ApiFeatureFlagsGet200BodyModel');
    return ApiFeatureFlagsGet200BodyModel(
      passkeysEnabled: _$map[r'passkeys_enabled'].decodeJsonBool(
        context: r'ApiFeatureFlagsGet200BodyModel.passkeys_enabled',
      ),
    );
  }

  factory ApiFeatureFlagsGet200BodyModel.fromForm(
    _i3.String? value, {
    required _i3.bool explode,
  }) {
    final _$values = value.decodeObject(
      explode: explode,
      explodeSeparator: '&',
      expectedKeys: {r'passkeys_enabled'},
      listKeys: {},
      context: r'ApiFeatureFlagsGet200BodyModel',
    );
    return ApiFeatureFlagsGet200BodyModel(
      passkeysEnabled: _$values[r'passkeys_enabled'].decodeFormBool(
        context: r'ApiFeatureFlagsGet200BodyModel.passkeys_enabled',
      ),
    );
  }

  final _i3.bool passkeysEnabled;

  @_i3.override
  _i3.Object? toJson() => {r'passkeys_enabled': this.passkeysEnabled};

  ApiFeatureFlagsGet200BodyModel Function({_i3.bool? passkeysEnabled})
  get copyWith {
    return ({_i3.bool? passkeysEnabled}) => ApiFeatureFlagsGet200BodyModel(
      passkeysEnabled: passkeysEnabled ?? this.passkeysEnabled,
    );
  }

  @_i3.override
  _i3.bool operator ==(_i3.Object other) {
    if (_i3.identical(this, other)) return true;
    return other is ApiFeatureFlagsGet200BodyModel &&
        other.passkeysEnabled == this.passkeysEnabled;
  }

  @_i3.override
  _i3.int get hashCode => this.passkeysEnabled.hashCode;

  _i1.EncodingShape get currentEncodingShape => _i1.EncodingShape.complex;

  @_i3.override
  _i3.Map<_i3.String, _i1.PropertyValue> parameterProperties({
    _i3.bool allowEmpty = true,
  }) {
    final _$result = <_i3.String, _i1.PropertyValue>{};
    _$result[r'passkeys_enabled'] = _i1.PropertyValue.scalar(
      this.passkeysEnabled.toString(),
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
      r'Cannot uriEncode ApiFeatureFlagsGet200BodyModel: complex types cannot be URI-encoded',
    );
  }
}
