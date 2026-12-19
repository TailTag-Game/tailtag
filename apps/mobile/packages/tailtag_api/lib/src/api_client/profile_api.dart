// Generated code - do not modify by hand

// ignore_for_file: no_leading_underscores_for_library_prefixes

import 'dart:core' as _i8;

import 'package:http/http.dart' as _i11;
import 'package:tailtag_api/src/model/avatar_put.dart' as _i17;
import 'package:tailtag_api/src/operation/profile_avatar_destroy.dart' as _i6;
import 'package:tailtag_api/src/operation/profile_avatar_update.dart' as _i5;
import 'package:tailtag_api/src/operation/profile_partial_update.dart' as _i4;
import 'package:tailtag_api/src/operation/profile_retrieve.dart' as _i2;
import 'package:tailtag_api/src/operation/profile_terms_create.dart' as _i7;
import 'package:tailtag_api/src/operation/profile_update.dart' as _i3;
import 'package:tailtag_api/src/request_body/api_profile_patch_body_request_body.dart'
    as _i15;
import 'package:tailtag_api/src/request_body/api_profile_put_body_request_body.dart'
    as _i13;
import 'package:tailtag_api/src/request_body/api_profile_terms_post_body_request_body.dart'
    as _i20;
import 'package:tailtag_api/src/response_wrapper/profile_avatar_destroy_response.dart'
    as _i18;
import 'package:tailtag_api/src/response_wrapper/profile_avatar_update_response.dart'
    as _i16;
import 'package:tailtag_api/src/response_wrapper/profile_partial_update_response.dart'
    as _i14;
import 'package:tailtag_api/src/response_wrapper/profile_retrieve_response.dart'
    as _i10;
import 'package:tailtag_api/src/response_wrapper/profile_terms_create_response.dart'
    as _i19;
import 'package:tailtag_api/src/response_wrapper/profile_update_response.dart'
    as _i12;
import 'package:tailtag_api/src/server/server.dart' as _i1;
import 'package:tonik_util/tonik_util.dart' as _i9;

class ProfileApi {
  ProfileApi(_i1.Server server)
    : _profileRetrieve = _i2.ProfileRetrieve(
        server.baseUrl,
        () => server.client,
      ),
      _profileUpdate = _i3.ProfileUpdate(server.baseUrl, () => server.client),
      _profilePartialUpdate = _i4.ProfilePartialUpdate(
        server.baseUrl,
        () => server.client,
      ),
      _profileAvatarUpdate = _i5.ProfileAvatarUpdate(
        server.baseUrl,
        () => server.client,
      ),
      _profileAvatarDestroy = _i6.ProfileAvatarDestroy(
        server.baseUrl,
        () => server.client,
      ),
      _profileTermsCreate = _i7.ProfileTermsCreate(
        server.baseUrl,
        () => server.client,
      );

  final _i2.ProfileRetrieve _profileRetrieve;

  final _i3.ProfileUpdate _profileUpdate;

  final _i4.ProfilePartialUpdate _profilePartialUpdate;

  final _i5.ProfileAvatarUpdate _profileAvatarUpdate;

  final _i6.ProfileAvatarDestroy _profileAvatarDestroy;

  final _i7.ProfileTermsCreate _profileTermsCreate;

  /// Read or mutate the authenticated user's private player profile.
  ///
  /// Security:
  /// - HTTP Bearer
  _i8.Future<_i9.TonikResult<_i10.ProfileRetrieveResponse, _i11.Response>>
  profileRetrieve({_i9.TonikCancellation? cancellation}) async =>
      this._profileRetrieve(cancellation: cancellation);

  /// Completely replace handle and display_name while preserving the independently managed avatar state. A current terms_version records terms of use acceptance.
  ///
  /// Security:
  /// - HTTP Bearer
  _i8.Future<_i9.TonikResult<_i12.ProfileUpdateResponse, _i11.Response>>
  profileUpdate({
    required _i13.ApiProfilePutBodyRequestBody body,
    _i9.TonikCancellation? cancellation,
  }) async => this._profileUpdate(body: body, cancellation: cancellation);

  /// Read or mutate the authenticated user's private player profile.
  ///
  /// Security:
  /// - HTTP Bearer
  _i8.Future<_i9.TonikResult<_i14.ProfilePartialUpdateResponse, _i11.Response>>
  profilePartialUpdate({
    _i15.ApiProfilePatchBodyRequestBody? body,
    _i9.TonikCancellation? cancellation,
  }) async =>
      this._profilePartialUpdate(body: body, cancellation: cancellation);

  /// Replace the independently managed avatar using multipart/form-data.
  ///
  /// Security:
  /// - HTTP Bearer
  _i8.Future<_i9.TonikResult<_i16.ProfileAvatarUpdateResponse, _i11.Response>>
  profileAvatarUpdate({
    required _i17.AvatarPut body,
    _i9.TonikCancellation? cancellation,
  }) async => this._profileAvatarUpdate(body: body, cancellation: cancellation);

  /// Mutate the authenticated user's independently managed avatar.
  ///
  /// Security:
  /// - HTTP Bearer
  _i8.Future<_i9.TonikResult<_i18.ProfileAvatarDestroyResponse, _i11.Response>>
  profileAvatarDestroy({_i9.TonikCancellation? cancellation}) async =>
      this._profileAvatarDestroy(cancellation: cancellation);

  /// Record terms of use acceptance. A repeat keeps the first acceptance time.
  ///
  /// Security:
  /// - HTTP Bearer
  _i8.Future<_i9.TonikResult<_i19.ProfileTermsCreateResponse, _i11.Response>>
  profileTermsCreate({
    required _i20.ApiProfileTermsPostBodyRequestBody body,
    _i9.TonikCancellation? cancellation,
  }) async => this._profileTermsCreate(body: body, cancellation: cancellation);
}
