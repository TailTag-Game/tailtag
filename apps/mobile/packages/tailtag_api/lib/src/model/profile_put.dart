// Generated code - do not modify by hand

// ignore_for_file: no_leading_underscores_for_library_prefixes

import 'dart:convert' as _i4;
import 'dart:core' as _i3;

import 'package:meta/meta.dart' as _i2;
import 'package:tonik_util/tonik_util.dart' as _i1;

@_i2.immutable
class ProfilePut extends _i1.ObjectParameterEncodable
    implements _i1.UriEncodable {
  const ProfilePut({
    required this.handle,
    required this.displayName,
    this.termsVersion,
  });

  factory ProfilePut.fromSimple(
    _i3.String? value, {
    required _i3.bool explode,
    _i3.bool isHeader = false,
  }) {
    final _$values = value.decodeObject(
      explode: explode,
      explodeSeparator: ',',
      expectedKeys: {r'handle', r'display_name', r'terms_version'},
      listKeys: {},
      context: r'ProfilePut',
      isHeader: isHeader,
      percentDecodeKeys: false,
    );
    return ProfilePut(
      handle: _$values[r'handle'].decodeSimpleString(
        context: r'ProfilePut.handle',
      ),
      displayName: _$values[r'display_name'].decodeSimpleString(
        context: r'ProfilePut.display_name',
      ),
      termsVersion: _$values[r'terms_version'].decodeSimpleNullableInt(
        context: r'ProfilePut.terms_version',
      ),
    );
  }

  factory ProfilePut.fromJson(_i3.Object? json) {
    final _$map = json.decodeMap(context: r'ProfilePut');
    return ProfilePut(
      handle: _$map[r'handle'].decodeJsonString(context: r'ProfilePut.handle'),
      displayName: _$map[r'display_name'].decodeJsonString(
        context: r'ProfilePut.display_name',
      ),
      termsVersion: _$map[r'terms_version'].decodeJsonNullableInt(
        context: r'ProfilePut.terms_version',
      ),
    );
  }

  factory ProfilePut.fromForm(_i3.String? value, {required _i3.bool explode}) {
    final _$values = value.decodeObject(
      explode: explode,
      explodeSeparator: '&',
      expectedKeys: {r'handle', r'display_name', r'terms_version'},
      listKeys: {},
      context: r'ProfilePut',
    );
    return ProfilePut(
      handle: _$values[r'handle'].decodeFormString(
        context: r'ProfilePut.handle',
      ),
      displayName: _$values[r'display_name'].decodeFormString(
        context: r'ProfilePut.display_name',
      ),
      termsVersion: _$values[r'terms_version'].decodeFormNullableInt(
        context: r'ProfilePut.terms_version',
      ),
    );
  }

  final _i3.String handle;

  final _i3.String displayName;

  /// The terms of use version that the player accepts. While the terms gate is on, onboarding needs the current version.
  final _i3.int? termsVersion;

  @_i3.override
  _i3.Object? toJson() => {
    r'handle': this.handle,
    r'display_name': this.displayName,
    if (this.termsVersion != null) r'terms_version': this.termsVersion,
  };

  ProfilePut Function({
    _i3.String? handle,
    _i3.String? displayName,
    _i3.int? termsVersion,
  })
  get copyWith {
    const _i3.Object _sentinel = _i3.Object();
    return ({
      _i3.String? handle,
      _i3.String? displayName,
      _i3.Object? termsVersion = _sentinel,
    }) => ProfilePut(
      handle: handle ?? this.handle,
      displayName: displayName ?? this.displayName,
      termsVersion: _i3.identical(termsVersion, _sentinel)
          ? this.termsVersion
          : (termsVersion as _i3.int?),
    );
  }

  @_i3.override
  _i3.bool operator ==(_i3.Object other) {
    if (_i3.identical(this, other)) return true;
    return other is ProfilePut &&
        other.handle == this.handle &&
        other.displayName == this.displayName &&
        other.termsVersion == this.termsVersion;
  }

  @_i3.override
  _i3.int get hashCode {
    return _i3.Object.hashAll([
      this.handle,
      this.displayName,
      this.termsVersion,
    ]);
  }

  _i1.EncodingShape get currentEncodingShape => _i1.EncodingShape.complex;

  @_i3.override
  _i3.Map<_i3.String, _i1.PropertyValue> parameterProperties({
    _i3.bool allowEmpty = true,
  }) {
    final _$result = <_i3.String, _i1.PropertyValue>{};
    _$result[r'handle'] = _i1.PropertyValue.scalar(this.handle);
    _$result[r'display_name'] = _i1.PropertyValue.scalar(this.displayName);
    if (this.termsVersion != null) {
      _$result[r'terms_version'] = _i1.PropertyValue.scalar(
        this.termsVersion!.toString(),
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
      r'Cannot uriEncode ProfilePut: complex types cannot be URI-encoded',
    );
  }
}
