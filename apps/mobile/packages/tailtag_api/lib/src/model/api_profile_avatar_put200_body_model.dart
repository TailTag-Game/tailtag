// Generated code - do not modify by hand

// ignore_for_file: no_leading_underscores_for_library_prefixes

import 'dart:convert' as _i4;
import 'dart:core' as _i3;

import 'package:meta/meta.dart' as _i2;
import 'package:tonik_util/tonik_util.dart' as _i1;

@_i2.immutable
class ApiProfileAvatarPut200BodyModel extends _i1.ObjectParameterEncodable
    implements _i1.UriEncodable {
  const ApiProfileAvatarPut200BodyModel({
    this.handle,
    this.displayName,
    this.avatarUrl,
    this.onboardingComplete,
    this.isEnabled,
    this.handleChangeAvailableAt,
    this.termsAcceptanceRequired,
  });

  factory ApiProfileAvatarPut200BodyModel.fromSimple(
    _i3.String? value, {
    required _i3.bool explode,
    _i3.bool isHeader = false,
  }) {
    final _$values = value.decodeObject(
      explode: explode,
      explodeSeparator: ',',
      expectedKeys: {
        r'handle',
        r'display_name',
        r'avatar_url',
        r'onboarding_complete',
        r'is_enabled',
        r'handle_change_available_at',
        r'terms_acceptance_required',
      },
      listKeys: {},
      context: r'ApiProfileAvatarPut200BodyModel',
      isHeader: isHeader,
      percentDecodeKeys: false,
    );
    return ApiProfileAvatarPut200BodyModel(
      handle: _$values[r'handle'].decodeSimpleNullableString(
        context: r'ApiProfileAvatarPut200BodyModel.handle',
      ),
      displayName: _$values[r'display_name'].decodeSimpleNullableString(
        context: r'ApiProfileAvatarPut200BodyModel.display_name',
      ),
      avatarUrl: _$values[r'avatar_url'].decodeSimpleNullableUri(
        context: r'ApiProfileAvatarPut200BodyModel.avatar_url',
      ),
      onboardingComplete: _$values[r'onboarding_complete'].decodeSimpleBool(
        context: r'ApiProfileAvatarPut200BodyModel.onboarding_complete',
      ),
      isEnabled: _$values[r'is_enabled'].decodeSimpleBool(
        context: r'ApiProfileAvatarPut200BodyModel.is_enabled',
      ),
      handleChangeAvailableAt: _$values[r'handle_change_available_at']
          .decodeSimpleNullableDateTime(
            context:
                r'ApiProfileAvatarPut200BodyModel.handle_change_available_at',
          ),
      termsAcceptanceRequired: _$values[r'terms_acceptance_required']
          .decodeSimpleBool(
            context:
                r'ApiProfileAvatarPut200BodyModel.terms_acceptance_required',
          ),
    );
  }

  factory ApiProfileAvatarPut200BodyModel.fromJson(_i3.Object? json) {
    final _$map = json.decodeMap(context: r'ApiProfileAvatarPut200BodyModel');
    return ApiProfileAvatarPut200BodyModel(
      handle: _$map[r'handle'].decodeJsonNullableString(
        context: r'ApiProfileAvatarPut200BodyModel.handle',
      ),
      displayName: _$map[r'display_name'].decodeJsonNullableString(
        context: r'ApiProfileAvatarPut200BodyModel.display_name',
      ),
      avatarUrl: _$map[r'avatar_url'].decodeJsonNullableUri(
        context: r'ApiProfileAvatarPut200BodyModel.avatar_url',
      ),
      onboardingComplete: _$map[r'onboarding_complete'].decodeJsonBool(
        context: r'ApiProfileAvatarPut200BodyModel.onboarding_complete',
      ),
      isEnabled: _$map[r'is_enabled'].decodeJsonBool(
        context: r'ApiProfileAvatarPut200BodyModel.is_enabled',
      ),
      handleChangeAvailableAt: _$map[r'handle_change_available_at']
          .decodeJsonNullableDateTime(
            context:
                r'ApiProfileAvatarPut200BodyModel.handle_change_available_at',
          ),
      termsAcceptanceRequired: _$map[r'terms_acceptance_required']
          .decodeJsonBool(
            context:
                r'ApiProfileAvatarPut200BodyModel.terms_acceptance_required',
          ),
    );
  }

  factory ApiProfileAvatarPut200BodyModel.fromForm(
    _i3.String? value, {
    required _i3.bool explode,
  }) {
    final _$values = value.decodeObject(
      explode: explode,
      explodeSeparator: '&',
      expectedKeys: {
        r'handle',
        r'display_name',
        r'avatar_url',
        r'onboarding_complete',
        r'is_enabled',
        r'handle_change_available_at',
        r'terms_acceptance_required',
      },
      listKeys: {},
      context: r'ApiProfileAvatarPut200BodyModel',
    );
    return ApiProfileAvatarPut200BodyModel(
      handle: _$values[r'handle'].decodeFormNullableString(
        context: r'ApiProfileAvatarPut200BodyModel.handle',
      ),
      displayName: _$values[r'display_name'].decodeFormNullableString(
        context: r'ApiProfileAvatarPut200BodyModel.display_name',
      ),
      avatarUrl: _$values[r'avatar_url'].decodeFormNullableUri(
        context: r'ApiProfileAvatarPut200BodyModel.avatar_url',
      ),
      onboardingComplete: _$values[r'onboarding_complete'].decodeFormBool(
        context: r'ApiProfileAvatarPut200BodyModel.onboarding_complete',
      ),
      isEnabled: _$values[r'is_enabled'].decodeFormBool(
        context: r'ApiProfileAvatarPut200BodyModel.is_enabled',
      ),
      handleChangeAvailableAt: _$values[r'handle_change_available_at']
          .decodeFormNullableDateTime(
            context:
                r'ApiProfileAvatarPut200BodyModel.handle_change_available_at',
          ),
      termsAcceptanceRequired: _$values[r'terms_acceptance_required']
          .decodeFormBool(
            context:
                r'ApiProfileAvatarPut200BodyModel.terms_acceptance_required',
          ),
    );
  }

  final _i3.String? handle;

  final _i3.String? displayName;

  final _i3.Uri? avatarUrl;

  final _i3.bool? onboardingComplete;

  final _i3.bool? isEnabled;

  final _i3.DateTime? handleChangeAvailableAt;

  final _i3.bool? termsAcceptanceRequired;

  @_i3.override
  _i3.Object? toJson() => <_i3.String, _i3.Object?>{};

  ApiProfileAvatarPut200BodyModel Function({
    _i3.String? handle,
    _i3.String? displayName,
    _i3.Uri? avatarUrl,
    _i3.bool? onboardingComplete,
    _i3.bool? isEnabled,
    _i3.DateTime? handleChangeAvailableAt,
    _i3.bool? termsAcceptanceRequired,
  })
  get copyWith {
    const _i3.Object _sentinel = _i3.Object();
    return ({
      _i3.Object? handle = _sentinel,
      _i3.Object? displayName = _sentinel,
      _i3.Object? avatarUrl = _sentinel,
      _i3.Object? onboardingComplete = _sentinel,
      _i3.Object? isEnabled = _sentinel,
      _i3.Object? handleChangeAvailableAt = _sentinel,
      _i3.Object? termsAcceptanceRequired = _sentinel,
    }) => ApiProfileAvatarPut200BodyModel(
      handle: _i3.identical(handle, _sentinel)
          ? this.handle
          : (handle as _i3.String?),
      displayName: _i3.identical(displayName, _sentinel)
          ? this.displayName
          : (displayName as _i3.String?),
      avatarUrl: _i3.identical(avatarUrl, _sentinel)
          ? this.avatarUrl
          : (avatarUrl as _i3.Uri?),
      onboardingComplete: _i3.identical(onboardingComplete, _sentinel)
          ? this.onboardingComplete
          : (onboardingComplete as _i3.bool?),
      isEnabled: _i3.identical(isEnabled, _sentinel)
          ? this.isEnabled
          : (isEnabled as _i3.bool?),
      handleChangeAvailableAt: _i3.identical(handleChangeAvailableAt, _sentinel)
          ? this.handleChangeAvailableAt
          : (handleChangeAvailableAt as _i3.DateTime?),
      termsAcceptanceRequired: _i3.identical(termsAcceptanceRequired, _sentinel)
          ? this.termsAcceptanceRequired
          : (termsAcceptanceRequired as _i3.bool?),
    );
  }

  @_i3.override
  _i3.bool operator ==(_i3.Object other) {
    if (_i3.identical(this, other)) return true;
    return other is ApiProfileAvatarPut200BodyModel &&
        other.handle == this.handle &&
        other.displayName == this.displayName &&
        other.avatarUrl == this.avatarUrl &&
        other.onboardingComplete == this.onboardingComplete &&
        other.isEnabled == this.isEnabled &&
        other.handleChangeAvailableAt == this.handleChangeAvailableAt &&
        other.termsAcceptanceRequired == this.termsAcceptanceRequired;
  }

  @_i3.override
  _i3.int get hashCode {
    return _i3.Object.hashAll([
      this.handle,
      this.displayName,
      this.avatarUrl,
      this.onboardingComplete,
      this.isEnabled,
      this.handleChangeAvailableAt,
      this.termsAcceptanceRequired,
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
      r'Cannot uriEncode ApiProfileAvatarPut200BodyModel: complex types cannot be URI-encoded',
    );
  }
}
