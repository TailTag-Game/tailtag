// Generated code - do not modify by hand

// ignore_for_file: no_leading_underscores_for_library_prefixes

import 'dart:core' as _i4;

import 'package:http/http.dart' as _i7;
import 'package:tailtag_api/src/model/apple_revocation_payload.dart' as _i9;
import 'package:tailtag_api/src/operation/account_apple_revocation_create.dart'
    as _i3;
import 'package:tailtag_api/src/operation/account_destroy.dart' as _i2;
import 'package:tailtag_api/src/response_wrapper/account_apple_revocation_create_response.dart'
    as _i8;
import 'package:tailtag_api/src/response_wrapper/account_destroy_response.dart'
    as _i6;
import 'package:tailtag_api/src/server/server.dart' as _i1;
import 'package:tonik_util/tonik_util.dart' as _i5;

class AccountApi {
  AccountApi(_i1.Server server)
    : _accountDestroy = _i2.AccountDestroy(server.baseUrl, () => server.client),
      _accountAppleRevocationCreate = _i3.AccountAppleRevocationCreate(
        server.baseUrl,
        () => server.client,
      );

  final _i2.AccountDestroy _accountDestroy;

  final _i3.AccountAppleRevocationCreate _accountAppleRevocationCreate;

  /// Deletes the authenticated player's TailTag data, Clerk user, and stored images. Catches, catch requests, and blocks that involve the player's suits are deleted too. After a 204 the same session token gets 401 with code account_deleted, and no request can cancel the deletion.
  ///
  /// Security:
  /// - HTTP Bearer
  _i4.Future<_i5.TonikResult<_i6.AccountDestroyResponse, _i7.Response>>
  accountDestroy({_i5.TonikCancellation? cancellation}) async =>
      this._accountDestroy(cancellation: cancellation);

  /// Exchanges a fresh Sign in with Apple authorization code and revokes the grant, so that TailTag leaves the player's Apple Account. The app calls it just before DELETE /api/account/. The server stores no Apple token.
  ///
  /// Security:
  /// - HTTP Bearer
  _i4.Future<
    _i5.TonikResult<_i8.AccountAppleRevocationCreateResponse, _i7.Response>
  >
  accountAppleRevocationCreate({
    required _i9.AppleRevocationPayload body,
    _i5.TonikCancellation? cancellation,
  }) async => this._accountAppleRevocationCreate(
    body: body,
    cancellation: cancellation,
  );
}
