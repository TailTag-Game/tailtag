// Generated code - do not modify by hand

// ignore_for_file: no_leading_underscores_for_library_prefixes

import 'dart:convert' as _i4;
import 'dart:core' as _i3;

import 'package:meta/meta.dart' as _i2;
import 'package:tonik_util/tonik_util.dart' as _i1;

@_i2.immutable
class PhonePayload extends _i1.ObjectParameterEncodable
    implements _i1.UriEncodable {
  const PhonePayload({required this.installationId});

  factory PhonePayload.fromSimple(
    _i3.String? value, {
    required _i3.bool explode,
    _i3.bool isHeader = false,
  }) {
    final _$values = value.decodeObject(
      explode: explode,
      explodeSeparator: ',',
      expectedKeys: {r'installation_id'},
      listKeys: {},
      context: r'PhonePayload',
      isHeader: isHeader,
      percentDecodeKeys: false,
    );
    return PhonePayload(
      installationId: _$values[r'installation_id'].decodeSimpleString(
        context: r'PhonePayload.installation_id',
      ),
    );
  }

  factory PhonePayload.fromJson(_i3.Object? json) {
    final _$map = json.decodeMap(context: r'PhonePayload');
    return PhonePayload(
      installationId: _$map[r'installation_id'].decodeJsonString(
        context: r'PhonePayload.installation_id',
      ),
    );
  }

  factory PhonePayload.fromForm(
    _i3.String? value, {
    required _i3.bool explode,
  }) {
    final _$values = value.decodeObject(
      explode: explode,
      explodeSeparator: '&',
      expectedKeys: {r'installation_id'},
      listKeys: {},
      context: r'PhonePayload',
    );
    return PhonePayload(
      installationId: _$values[r'installation_id'].decodeFormString(
        context: r'PhonePayload.installation_id',
      ),
    );
  }

  /// The Firebase installation ID of this copy of the app. It is private data. Never send a push token.
  final _i3.String installationId;

  @_i3.override
  _i3.Object? toJson() => {r'installation_id': this.installationId};

  PhonePayload Function({_i3.String? installationId}) get copyWith {
    return ({_i3.String? installationId}) =>
        PhonePayload(installationId: installationId ?? this.installationId);
  }

  @_i3.override
  _i3.bool operator ==(_i3.Object other) {
    if (_i3.identical(this, other)) return true;
    return other is PhonePayload && other.installationId == this.installationId;
  }

  @_i3.override
  _i3.int get hashCode => this.installationId.hashCode;

  _i1.EncodingShape get currentEncodingShape => _i1.EncodingShape.complex;

  @_i3.override
  _i3.Map<_i3.String, _i1.PropertyValue> parameterProperties({
    _i3.bool allowEmpty = true,
  }) {
    final _$result = <_i3.String, _i1.PropertyValue>{};
    _$result[r'installation_id'] = _i1.PropertyValue.scalar(
      this.installationId,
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
      r'Cannot uriEncode PhonePayload: complex types cannot be URI-encoded',
    );
  }
}
