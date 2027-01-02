// Generated code - do not modify by hand

// ignore_for_file: no_leading_underscores_for_library_prefixes

import 'dart:convert' as _i5;
import 'dart:core' as _i3;

import 'package:meta/meta.dart' as _i2;
import 'package:tailtag_api/src/model/event_read_payload_kind_model.dart'
    as _i4;
import 'package:tonik_util/tonik_util.dart' as _i1;

@_i2.immutable
class EventReadPayload extends _i1.ObjectParameterEncodable
    implements _i1.UriEncodable {
  const EventReadPayload({required this.kind});

  factory EventReadPayload.fromSimple(
    _i3.String? value, {
    required _i3.bool explode,
    _i3.bool isHeader = false,
  }) {
    final _$values = value.decodeObject(
      explode: explode,
      explodeSeparator: ',',
      expectedKeys: {r'kind'},
      listKeys: {},
      context: r'EventReadPayload',
      isHeader: isHeader,
      percentDecodeKeys: false,
    );
    return EventReadPayload(
      kind: _i4.EventReadPayloadKindModel.fromSimple(
        _$values[r'kind'],
        explode: explode,
      ),
    );
  }

  factory EventReadPayload.fromJson(_i3.Object? json) {
    final _$map = json.decodeMap(context: r'EventReadPayload');
    return EventReadPayload(
      kind: _i4.EventReadPayloadKindModel.fromJson(_$map[r'kind']),
    );
  }

  factory EventReadPayload.fromForm(
    _i3.String? value, {
    required _i3.bool explode,
  }) {
    final _$values = value.decodeObject(
      explode: explode,
      explodeSeparator: '&',
      expectedKeys: {r'kind'},
      listKeys: {},
      context: r'EventReadPayload',
    );
    return EventReadPayload(
      kind: _i4.EventReadPayloadKindModel.fromForm(
        _$values[r'kind'],
        explode: explode,
      ),
    );
  }

  final _i4.EventReadPayloadKindModel kind;

  @_i3.override
  _i3.Object? toJson() => {r'kind': this.kind.toJson()};

  EventReadPayload Function({_i4.EventReadPayloadKindModel? kind})
  get copyWith {
    return ({_i4.EventReadPayloadKindModel? kind}) =>
        EventReadPayload(kind: kind ?? this.kind);
  }

  @_i3.override
  _i3.bool operator ==(_i3.Object other) {
    if (_i3.identical(this, other)) return true;
    return other is EventReadPayload && other.kind == this.kind;
  }

  @_i3.override
  _i3.int get hashCode => this.kind.hashCode;

  _i1.EncodingShape get currentEncodingShape => _i1.EncodingShape.complex;

  @_i3.override
  _i3.Map<_i3.String, _i1.PropertyValue> parameterProperties({
    _i3.bool allowEmpty = true,
  }) {
    final _$result = <_i3.String, _i1.PropertyValue>{};
    _$result[r'kind'] = _i1.PropertyValue.scalar(this.kind.toJson());
    return _$result;
  }

  @_i3.override
  _i3.String uriEncode({
    required _i3.bool allowEmpty,
    required _i5.Encoding textEncoding,
    _i3.bool useQueryComponent = false,
    _i3.bool allowReserved = false,
  }) {
    throw _i1.EncodingException(
      r'Cannot uriEncode EventReadPayload: complex types cannot be URI-encoded',
    );
  }
}
