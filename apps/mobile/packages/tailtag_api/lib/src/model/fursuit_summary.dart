// Generated code - do not modify by hand

// ignore_for_file: no_leading_underscores_for_library_prefixes

import 'dart:convert' as _i4;
import 'dart:core' as _i3;

import 'package:meta/meta.dart' as _i2;
import 'package:tonik_util/tonik_util.dart' as _i1;

/// available is false when the suit or its owner's profile is disabled. Then name and photo_url are null (#567). The owner always sees their own suit.
@_i2.immutable
class FursuitSummary extends _i1.ObjectParameterEncodable
    implements _i1.UriEncodable {
  const FursuitSummary({
    required this.id,
    required this.tailtagId,
    required this.available,
    required this.name,
    required this.photoUrl,
  });

  factory FursuitSummary.fromSimple(
    _i3.String? value, {
    required _i3.bool explode,
    _i3.bool isHeader = false,
  }) {
    final _$values = value.decodeObject(
      explode: explode,
      explodeSeparator: ',',
      expectedKeys: {r'id', r'tailtag_id', r'available', r'name', r'photo_url'},
      listKeys: {},
      context: r'FursuitSummary',
      isHeader: isHeader,
      percentDecodeKeys: false,
    );
    return FursuitSummary(
      id: _$values[r'id'].decodeSimpleInt(context: r'FursuitSummary.id'),
      tailtagId: _$values[r'tailtag_id'].decodeSimpleString(
        context: r'FursuitSummary.tailtag_id',
      ),
      available: _$values[r'available'].decodeSimpleBool(
        context: r'FursuitSummary.available',
      ),
      name: _$values[r'name'].decodeSimpleNullableString(
        context: r'FursuitSummary.name',
      ),
      photoUrl: _$values[r'photo_url'].decodeSimpleNullableUri(
        context: r'FursuitSummary.photo_url',
      ),
    );
  }

  factory FursuitSummary.fromJson(_i3.Object? json) {
    final _$map = json.decodeMap(context: r'FursuitSummary');
    return FursuitSummary(
      id: _$map[r'id'].decodeJsonInt(context: r'FursuitSummary.id'),
      tailtagId: _$map[r'tailtag_id'].decodeJsonString(
        context: r'FursuitSummary.tailtag_id',
      ),
      available: _$map[r'available'].decodeJsonBool(
        context: r'FursuitSummary.available',
      ),
      name: _$map[r'name'].decodeJsonNullableString(
        context: r'FursuitSummary.name',
      ),
      photoUrl: _$map[r'photo_url'].decodeJsonNullableUri(
        context: r'FursuitSummary.photo_url',
      ),
    );
  }

  factory FursuitSummary.fromForm(
    _i3.String? value, {
    required _i3.bool explode,
  }) {
    final _$values = value.decodeObject(
      explode: explode,
      explodeSeparator: '&',
      expectedKeys: {r'id', r'tailtag_id', r'available', r'name', r'photo_url'},
      listKeys: {},
      context: r'FursuitSummary',
    );
    return FursuitSummary(
      id: _$values[r'id'].decodeFormInt(context: r'FursuitSummary.id'),
      tailtagId: _$values[r'tailtag_id'].decodeFormString(
        context: r'FursuitSummary.tailtag_id',
      ),
      available: _$values[r'available'].decodeFormBool(
        context: r'FursuitSummary.available',
      ),
      name: _$values[r'name'].decodeFormNullableString(
        context: r'FursuitSummary.name',
      ),
      photoUrl: _$values[r'photo_url'].decodeFormNullableUri(
        context: r'FursuitSummary.photo_url',
      ),
    );
  }

  final _i3.int id;

  final _i3.String tailtagId;

  final _i3.bool available;

  final _i3.String? name;

  final _i3.Uri? photoUrl;

  @_i3.override
  _i3.Object? toJson() => {
    r'id': this.id,
    r'tailtag_id': this.tailtagId,
    r'available': this.available,
    r'name': this.name,
    r'photo_url': this.photoUrl?.toString(),
  };

  FursuitSummary Function({
    _i3.int? id,
    _i3.String? tailtagId,
    _i3.bool? available,
    _i3.String? name,
    _i3.Uri? photoUrl,
  })
  get copyWith {
    const _i3.Object _sentinel = _i3.Object();
    return ({
      _i3.int? id,
      _i3.String? tailtagId,
      _i3.bool? available,
      _i3.Object? name = _sentinel,
      _i3.Object? photoUrl = _sentinel,
    }) => FursuitSummary(
      id: id ?? this.id,
      tailtagId: tailtagId ?? this.tailtagId,
      available: available ?? this.available,
      name: _i3.identical(name, _sentinel) ? this.name : (name as _i3.String?),
      photoUrl: _i3.identical(photoUrl, _sentinel)
          ? this.photoUrl
          : (photoUrl as _i3.Uri?),
    );
  }

  @_i3.override
  _i3.bool operator ==(_i3.Object other) {
    if (_i3.identical(this, other)) return true;
    return other is FursuitSummary &&
        other.id == this.id &&
        other.tailtagId == this.tailtagId &&
        other.available == this.available &&
        other.name == this.name &&
        other.photoUrl == this.photoUrl;
  }

  @_i3.override
  _i3.int get hashCode {
    return _i3.Object.hashAll([
      this.id,
      this.tailtagId,
      this.available,
      this.name,
      this.photoUrl,
    ]);
  }

  _i1.EncodingShape get currentEncodingShape => _i1.EncodingShape.complex;

  @_i3.override
  _i3.Map<_i3.String, _i1.PropertyValue> parameterProperties({
    _i3.bool allowEmpty = true,
  }) {
    final _$result = <_i3.String, _i1.PropertyValue>{};
    _$result[r'id'] = _i1.PropertyValue.scalar(this.id.toString());
    _$result[r'tailtag_id'] = _i1.PropertyValue.scalar(this.tailtagId);
    _$result[r'available'] = _i1.PropertyValue.scalar(
      this.available.toString(),
    );
    if (this.name != null) {
      _$result[r'name'] = _i1.PropertyValue.scalar(this.name!);
    }
    if (this.photoUrl != null) {
      _$result[r'photo_url'] = _i1.PropertyValue.scalar(
        this.photoUrl!.toString(),
      );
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
      r'Cannot uriEncode FursuitSummary: complex types cannot be URI-encoded',
    );
  }
}
