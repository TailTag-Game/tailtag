// Generated code - do not modify by hand

// ignore_for_file: no_leading_underscores_for_library_prefixes

import 'dart:convert' as _i4;
import 'dart:core' as _i3;

import 'package:meta/meta.dart' as _i2;
import 'package:tonik_util/tonik_util.dart' as _i1;

/// available is false when the suit or its owner's profile is disabled. Then name, bio, and photo_url are null (#567, #574).
@_i2.immutable
class CatchHistoryResponseSchemaResultsArrayFursuitModel
    extends _i1.ObjectParameterEncodable
    implements _i1.UriEncodable {
  const CatchHistoryResponseSchemaResultsArrayFursuitModel({
    this.id,
    this.available,
    this.name,
    this.bio,
    this.photoUrl,
  });

  factory CatchHistoryResponseSchemaResultsArrayFursuitModel.fromSimple(
    _i3.String? value, {
    required _i3.bool explode,
    _i3.bool isHeader = false,
  }) {
    final _$values = value.decodeObject(
      explode: explode,
      explodeSeparator: ',',
      expectedKeys: {r'id', r'available', r'name', r'bio', r'photo_url'},
      listKeys: {},
      context: r'CatchHistoryResponseSchemaResultsArrayFursuitModel',
      isHeader: isHeader,
      percentDecodeKeys: false,
    );
    return CatchHistoryResponseSchemaResultsArrayFursuitModel(
      id: _$values[r'id'].decodeSimpleInt(
        context: r'CatchHistoryResponseSchemaResultsArrayFursuitModel.id',
      ),
      available: _$values[r'available'].decodeSimpleBool(
        context:
            r'CatchHistoryResponseSchemaResultsArrayFursuitModel.available',
      ),
      name: _$values[r'name'].decodeSimpleNullableString(
        context: r'CatchHistoryResponseSchemaResultsArrayFursuitModel.name',
      ),
      bio: _$values[r'bio'].decodeSimpleNullableString(
        context: r'CatchHistoryResponseSchemaResultsArrayFursuitModel.bio',
      ),
      photoUrl: _$values[r'photo_url'].decodeSimpleNullableUri(
        context:
            r'CatchHistoryResponseSchemaResultsArrayFursuitModel.photo_url',
      ),
    );
  }

  factory CatchHistoryResponseSchemaResultsArrayFursuitModel.fromJson(
    _i3.Object? json,
  ) {
    final _$map = json.decodeMap(
      context: r'CatchHistoryResponseSchemaResultsArrayFursuitModel',
    );
    return CatchHistoryResponseSchemaResultsArrayFursuitModel(
      id: _$map[r'id'].decodeJsonInt(
        context: r'CatchHistoryResponseSchemaResultsArrayFursuitModel.id',
      ),
      available: _$map[r'available'].decodeJsonBool(
        context:
            r'CatchHistoryResponseSchemaResultsArrayFursuitModel.available',
      ),
      name: _$map[r'name'].decodeJsonNullableString(
        context: r'CatchHistoryResponseSchemaResultsArrayFursuitModel.name',
      ),
      bio: _$map[r'bio'].decodeJsonNullableString(
        context: r'CatchHistoryResponseSchemaResultsArrayFursuitModel.bio',
      ),
      photoUrl: _$map[r'photo_url'].decodeJsonNullableUri(
        context:
            r'CatchHistoryResponseSchemaResultsArrayFursuitModel.photo_url',
      ),
    );
  }

  factory CatchHistoryResponseSchemaResultsArrayFursuitModel.fromForm(
    _i3.String? value, {
    required _i3.bool explode,
  }) {
    final _$values = value.decodeObject(
      explode: explode,
      explodeSeparator: '&',
      expectedKeys: {r'id', r'available', r'name', r'bio', r'photo_url'},
      listKeys: {},
      context: r'CatchHistoryResponseSchemaResultsArrayFursuitModel',
    );
    return CatchHistoryResponseSchemaResultsArrayFursuitModel(
      id: _$values[r'id'].decodeFormInt(
        context: r'CatchHistoryResponseSchemaResultsArrayFursuitModel.id',
      ),
      available: _$values[r'available'].decodeFormBool(
        context:
            r'CatchHistoryResponseSchemaResultsArrayFursuitModel.available',
      ),
      name: _$values[r'name'].decodeFormNullableString(
        context: r'CatchHistoryResponseSchemaResultsArrayFursuitModel.name',
      ),
      bio: _$values[r'bio'].decodeFormNullableString(
        context: r'CatchHistoryResponseSchemaResultsArrayFursuitModel.bio',
      ),
      photoUrl: _$values[r'photo_url'].decodeFormNullableUri(
        context:
            r'CatchHistoryResponseSchemaResultsArrayFursuitModel.photo_url',
      ),
    );
  }

  final _i3.int? id;

  final _i3.bool? available;

  final _i3.String? name;

  final _i3.String? bio;

  final _i3.Uri? photoUrl;

  @_i3.override
  _i3.Object? toJson() => <_i3.String, _i3.Object?>{};

  CatchHistoryResponseSchemaResultsArrayFursuitModel Function({
    _i3.int? id,
    _i3.bool? available,
    _i3.String? name,
    _i3.String? bio,
    _i3.Uri? photoUrl,
  })
  get copyWith {
    const _i3.Object _sentinel = _i3.Object();
    return ({
      _i3.Object? id = _sentinel,
      _i3.Object? available = _sentinel,
      _i3.Object? name = _sentinel,
      _i3.Object? bio = _sentinel,
      _i3.Object? photoUrl = _sentinel,
    }) => CatchHistoryResponseSchemaResultsArrayFursuitModel(
      id: _i3.identical(id, _sentinel) ? this.id : (id as _i3.int?),
      available: _i3.identical(available, _sentinel)
          ? this.available
          : (available as _i3.bool?),
      name: _i3.identical(name, _sentinel) ? this.name : (name as _i3.String?),
      bio: _i3.identical(bio, _sentinel) ? this.bio : (bio as _i3.String?),
      photoUrl: _i3.identical(photoUrl, _sentinel)
          ? this.photoUrl
          : (photoUrl as _i3.Uri?),
    );
  }

  @_i3.override
  _i3.bool operator ==(_i3.Object other) {
    if (_i3.identical(this, other)) return true;
    return other is CatchHistoryResponseSchemaResultsArrayFursuitModel &&
        other.id == this.id &&
        other.available == this.available &&
        other.name == this.name &&
        other.bio == this.bio &&
        other.photoUrl == this.photoUrl;
  }

  @_i3.override
  _i3.int get hashCode {
    return _i3.Object.hashAll([
      this.id,
      this.available,
      this.name,
      this.bio,
      this.photoUrl,
    ]);
  }

  _i1.EncodingShape get currentEncodingShape => _i1.EncodingShape.complex;

  @_i3.override
  _i3.Map<_i3.String, _i1.PropertyValue> parameterProperties({
    _i3.bool allowEmpty = true,
  }) {
    return <_i3.String, _i1.PropertyValue>{};
  }

  @_i3.override
  _i3.String uriEncode({
    required _i3.bool allowEmpty,
    required _i4.Encoding textEncoding,
    _i3.bool useQueryComponent = false,
    _i3.bool allowReserved = false,
  }) {
    throw _i1.EncodingException(
      r'Cannot uriEncode CatchHistoryResponseSchemaResultsArrayFursuitModel: complex types cannot be URI-encoded',
    );
  }
}
