// Generated code - do not modify by hand

// ignore_for_file: no_leading_underscores_for_library_prefixes

import 'dart:core' as _i3;

import 'package:http/http.dart' as _i6;
import 'package:tailtag_api/src/operation/account_destroy.dart' as _i2;
import 'package:tailtag_api/src/response_wrapper/account_destroy_response.dart'
    as _i5;
import 'package:tailtag_api/src/server/server.dart' as _i1;
import 'package:tonik_util/tonik_util.dart' as _i4;

class AccountApi {
  AccountApi(_i1.Server server)
    : _accountDestroy = _i2.AccountDestroy(server.baseUrl, () => server.client);

  final _i2.AccountDestroy _accountDestroy;

  /// Deletes the authenticated player's TailTag data, Clerk user, and stored images. Catches, catch requests, and blocks that involve the player's suits are deleted too. After a 204 the same session token gets 401 with code account_deleted, and no request can cancel the deletion.
  ///
  /// Security:
  /// - HTTP Bearer
  _i3.Future<_i4.TonikResult<_i5.AccountDestroyResponse, _i6.Response>>
  accountDestroy({_i4.TonikCancellation? cancellation}) async =>
      this._accountDestroy(cancellation: cancellation);
}
