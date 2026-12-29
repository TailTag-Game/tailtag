// Generated code - do not modify by hand

// ignore_for_file: no_leading_underscores_for_library_prefixes

import 'dart:core' as _i10;

import 'package:http/http.dart' as _i13;
import 'package:tailtag_api/src/model/api_fursuits_id_patch_body_body_model.dart'
    as _i18;
import 'package:tailtag_api/src/model/api_fursuits_id_photo_put_body_body_model.dart'
    as _i20;
import 'package:tailtag_api/src/model/api_fursuits_id_tag_replace_post_body_body_model.dart'
    as _i23;
import 'package:tailtag_api/src/model/api_fursuits_post_body_body_model.dart'
    as _i15;
import 'package:tailtag_api/src/operation/fursuit_tag_replace.dart' as _i8;
import 'package:tailtag_api/src/operation/fursuit_tag_retrieve.dart' as _i7;
import 'package:tailtag_api/src/operation/fursuits_create.dart' as _i3;
import 'package:tailtag_api/src/operation/fursuits_list.dart' as _i2;
import 'package:tailtag_api/src/operation/fursuits_replace_photo.dart' as _i6;
import 'package:tailtag_api/src/operation/fursuits_retrieve.dart' as _i4;
import 'package:tailtag_api/src/operation/fursuits_stats.dart' as _i9;
import 'package:tailtag_api/src/operation/fursuits_update.dart' as _i5;
import 'package:tailtag_api/src/response_wrapper/fursuit_tag_replace_response.dart'
    as _i22;
import 'package:tailtag_api/src/response_wrapper/fursuit_tag_retrieve_response.dart'
    as _i21;
import 'package:tailtag_api/src/response_wrapper/fursuits_create_response.dart'
    as _i14;
import 'package:tailtag_api/src/response_wrapper/fursuits_list_response.dart'
    as _i12;
import 'package:tailtag_api/src/response_wrapper/fursuits_replace_photo_response.dart'
    as _i19;
import 'package:tailtag_api/src/response_wrapper/fursuits_retrieve_response.dart'
    as _i16;
import 'package:tailtag_api/src/response_wrapper/fursuits_stats_response.dart'
    as _i24;
import 'package:tailtag_api/src/response_wrapper/fursuits_update_response.dart'
    as _i17;
import 'package:tailtag_api/src/server/server.dart' as _i1;
import 'package:tonik_util/tonik_util.dart' as _i11;

class FursuitsApi {
  FursuitsApi(_i1.Server server)
    : _fursuitsList = _i2.FursuitsList(server.baseUrl, () => server.client),
      _fursuitsCreate = _i3.FursuitsCreate(server.baseUrl, () => server.client),
      _fursuitsRetrieve = _i4.FursuitsRetrieve(
        server.baseUrl,
        () => server.client,
      ),
      _fursuitsUpdate = _i5.FursuitsUpdate(server.baseUrl, () => server.client),
      _fursuitsReplacePhoto = _i6.FursuitsReplacePhoto(
        server.baseUrl,
        () => server.client,
      ),
      _fursuitTagRetrieve = _i7.FursuitTagRetrieve(
        server.baseUrl,
        () => server.client,
      ),
      _fursuitTagReplace = _i8.FursuitTagReplace(
        server.baseUrl,
        () => server.client,
      ),
      _fursuitsStats = _i9.FursuitsStats(server.baseUrl, () => server.client);

  final _i2.FursuitsList _fursuitsList;

  final _i3.FursuitsCreate _fursuitsCreate;

  final _i4.FursuitsRetrieve _fursuitsRetrieve;

  final _i5.FursuitsUpdate _fursuitsUpdate;

  final _i6.FursuitsReplacePhoto _fursuitsReplacePhoto;

  final _i7.FursuitTagRetrieve _fursuitTagRetrieve;

  final _i8.FursuitTagReplace _fursuitTagReplace;

  final _i9.FursuitsStats _fursuitsStats;

  /// List owned records or create one required-photo record.
  ///
  /// Security:
  /// - HTTP Bearer
  _i10.Future<_i11.TonikResult<_i12.FursuitsListResponse, _i13.Response>>
  fursuitsList({_i11.TonikCancellation? cancellation}) async =>
      this._fursuitsList(cancellation: cancellation);

  /// List owned records or create one required-photo record.
  ///
  /// Security:
  /// - HTTP Bearer
  _i10.Future<_i11.TonikResult<_i14.FursuitsCreateResponse, _i13.Response>>
  fursuitsCreate({
    _i15.ApiFursuitsPostBodyBodyModel? body,
    _i11.TonikCancellation? cancellation,
  }) async => this._fursuitsCreate(body: body, cancellation: cancellation);

  /// Retrieve a private player record, or change its name, bio, or approval mode.
  ///
  /// Security:
  /// - HTTP Bearer
  _i10.Future<_i11.TonikResult<_i16.FursuitsRetrieveResponse, _i13.Response>>
  fursuitsRetrieve({
    required _i10.int id,
    _i11.TonikCancellation? cancellation,
  }) async => this._fursuitsRetrieve(id: id, cancellation: cancellation);

  /// Retrieve a private player record, or change its name, bio, or approval mode.
  ///
  /// Security:
  /// - HTTP Bearer
  _i10.Future<_i11.TonikResult<_i17.FursuitsUpdateResponse, _i13.Response>>
  fursuitsUpdate({
    required _i18.ApiFursuitsIdPatchBodyBodyModel body,
    required _i10.int id,
    _i11.TonikCancellation? cancellation,
  }) async =>
      this._fursuitsUpdate(body: body, id: id, cancellation: cancellation);

  /// Replace the required photo of a private player record.
  ///
  /// Security:
  /// - HTTP Bearer
  _i10.Future<
    _i11.TonikResult<_i19.FursuitsReplacePhotoResponse, _i13.Response>
  >
  fursuitsReplacePhoto({
    required _i10.int id,
    _i20.ApiFursuitsIdPhotoPutBodyBodyModel? body,
    _i11.TonikCancellation? cancellation,
  }) async => this._fursuitsReplacePhoto(
    body: body,
    id: id,
    cancellation: cancellation,
  );

  /// Return the current reusable tag for an owned suit. The first read creates the first tag. After an operator revocation, the read returns state revoked and no payload, and never creates a replacement.
  ///
  /// Security:
  /// - HTTP Bearer
  _i10.Future<_i11.TonikResult<_i21.FursuitTagRetrieveResponse, _i13.Response>>
  fursuitTagRetrieve({
    required _i10.int id,
    _i11.TonikCancellation? cancellation,
  }) async => this._fursuitTagRetrieve(id: id, cancellation: cancellation);

  /// Replace the tag when expected_version matches the current tag_version. Old copies stop working. A stale version returns tag_version_conflict and changes nothing. After a lost response, read the tag again and never replace again automatically.
  ///
  /// Security:
  /// - HTTP Bearer
  _i10.Future<_i11.TonikResult<_i22.FursuitTagReplaceResponse, _i13.Response>>
  fursuitTagReplace({
    required _i23.ApiFursuitsIdTagReplacePostBodyBodyModel body,
    required _i10.int id,
    _i11.TonikCancellation? cancellation,
  }) async =>
      this._fursuitTagReplace(body: body, id: id, cancellation: cancellation);

  /// Count the catches and catch sessions of each suit of the caller, over all conventions, in ascending suit ID.
  ///
  /// Security:
  /// - HTTP Bearer
  _i10.Future<_i11.TonikResult<_i24.FursuitsStatsResponse, _i13.Response>>
  fursuitsStats({_i11.TonikCancellation? cancellation}) async =>
      this._fursuitsStats(cancellation: cancellation);
}
