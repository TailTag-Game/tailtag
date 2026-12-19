// Generated code - do not modify by hand

// ignore_for_file: no_leading_underscores_for_library_prefixes

import 'dart:convert' as _i4;
import 'dart:core' as _i3;

import 'package:meta/meta.dart' as _i2;
import 'package:tonik_util/tonik_util.dart' as _i1;

@_i2.immutable
class ProfileTerms extends _i1.ObjectParameterEncodable
    implements _i1.UriEncodable {
  const ProfileTerms({required this.termsVersion});

  factory ProfileTerms.fromSimple(
    _i3.String? value, {
    required _i3.bool explode,
    _i3.bool isHeader = false,
  }) {
    final _$values = value.decodeObject(
      explode: explode,
      explodeSeparator: ',',
      expectedKeys: {r'terms_version'},
      listKeys: {},
      context: r'ProfileTerms',
      isHeader: isHeader,
      percentDecodeKeys: false,
    );
    return ProfileTerms(
      termsVersion: _$values[r'terms_version'].decodeSimpleInt(
        context: r'ProfileTerms.terms_version',
      ),
    );
  }

  factory ProfileTerms.fromJson(_i3.Object? json) {
    final _$map = json.decodeMap(context: r'ProfileTerms');
    return ProfileTerms(
      termsVersion: _$map[r'terms_version'].decodeJsonInt(
        context: r'ProfileTerms.terms_version',
      ),
    );
  }

  factory ProfileTerms.fromForm(
    _i3.String? value, {
    required _i3.bool explode,
  }) {
    final _$values = value.decodeObject(
      explode: explode,
      explodeSeparator: '&',
      expectedKeys: {r'terms_version'},
      listKeys: {},
      context: r'ProfileTerms',
    );
    return ProfileTerms(
      termsVersion: _$values[r'terms_version'].decodeFormInt(
        context: r'ProfileTerms.terms_version',
      ),
    );
  }

  /// The terms of use version that the player accepts.
  final _i3.int termsVersion;

  @_i3.override
  _i3.Object? toJson() => {r'terms_version': this.termsVersion};

  ProfileTerms Function({_i3.int? termsVersion}) get copyWith {
    return ({_i3.int? termsVersion}) =>
        ProfileTerms(termsVersion: termsVersion ?? this.termsVersion);
  }

  @_i3.override
  _i3.bool operator ==(_i3.Object other) {
    if (_i3.identical(this, other)) return true;
    return other is ProfileTerms && other.termsVersion == this.termsVersion;
  }

  @_i3.override
  _i3.int get hashCode => this.termsVersion.hashCode;

  _i1.EncodingShape get currentEncodingShape => _i1.EncodingShape.complex;

  @_i3.override
  _i3.Map<_i3.String, _i1.PropertyValue> parameterProperties({
    _i3.bool allowEmpty = true,
  }) {
    final _$result = <_i3.String, _i1.PropertyValue>{};
    _$result[r'terms_version'] = _i1.PropertyValue.scalar(
      this.termsVersion.toString(),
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
      r'Cannot uriEncode ProfileTerms: complex types cannot be URI-encoded',
    );
  }
}
