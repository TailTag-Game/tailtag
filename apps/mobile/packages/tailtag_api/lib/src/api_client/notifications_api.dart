// Generated code - do not modify by hand

// ignore_for_file: no_leading_underscores_for_library_prefixes

import 'dart:core' as _i6;

import 'package:http/http.dart' as _i9;
import 'package:tailtag_api/src/model/notification_settings_change.dart'
    as _i14;
import 'package:tailtag_api/src/model/phone_payload.dart' as _i10;
import 'package:tailtag_api/src/operation/notifications_register_phone.dart'
    as _i2;
import 'package:tailtag_api/src/operation/notifications_remove_phone.dart'
    as _i3;
import 'package:tailtag_api/src/operation/notifications_settings_retrieve.dart'
    as _i4;
import 'package:tailtag_api/src/operation/notifications_settings_update.dart'
    as _i5;
import 'package:tailtag_api/src/response_wrapper/notifications_register_phone_response.dart'
    as _i8;
import 'package:tailtag_api/src/response_wrapper/notifications_remove_phone_response.dart'
    as _i11;
import 'package:tailtag_api/src/response_wrapper/notifications_settings_retrieve_response.dart'
    as _i12;
import 'package:tailtag_api/src/response_wrapper/notifications_settings_update_response.dart'
    as _i13;
import 'package:tailtag_api/src/server/server.dart' as _i1;
import 'package:tonik_util/tonik_util.dart' as _i7;

class NotificationsApi {
  NotificationsApi(_i1.Server server)
    : _notificationsRegisterPhone = _i2.NotificationsRegisterPhone(
        server.baseUrl,
        () => server.client,
      ),
      _notificationsRemovePhone = _i3.NotificationsRemovePhone(
        server.baseUrl,
        () => server.client,
      ),
      _notificationsSettingsRetrieve = _i4.NotificationsSettingsRetrieve(
        server.baseUrl,
        () => server.client,
      ),
      _notificationsSettingsUpdate = _i5.NotificationsSettingsUpdate(
        server.baseUrl,
        () => server.client,
      );

  final _i2.NotificationsRegisterPhone _notificationsRegisterPhone;

  final _i3.NotificationsRemovePhone _notificationsRemovePhone;

  final _i4.NotificationsSettingsRetrieve _notificationsSettingsRetrieve;

  final _i5.NotificationsSettingsUpdate _notificationsSettingsUpdate;

  /// Register the caller's own phone, or refresh it. If another player registered the same phone, then it moves to the caller. A caller with 10 other phones loses the one with the oldest refresh. The answer is the same in each case.
  ///
  /// Security:
  /// - HTTP Bearer
  _i6.Future<
    _i7.TonikResult<_i8.NotificationsRegisterPhoneResponse, _i9.Response>
  >
  notificationsRegisterPhone({
    required _i10.PhonePayload body,
    _i7.TonikCancellation? cancellation,
  }) async =>
      this._notificationsRegisterPhone(body: body, cancellation: cancellation);

  /// Remove the caller's own phone. An unknown phone, or the phone of another player, changes nothing and returns 204 too. A disabled player can also do this.
  ///
  /// Security:
  /// - HTTP Bearer
  _i6.Future<
    _i7.TonikResult<_i11.NotificationsRemovePhoneResponse, _i9.Response>
  >
  notificationsRemovePhone({
    required _i10.PhonePayload body,
    _i7.TonikCancellation? cancellation,
  }) async =>
      this._notificationsRemovePhone(body: body, cancellation: cancellation);

  /// Return the caller's settings, or the defaults.
  ///
  /// Security:
  /// - HTTP Bearer
  _i6.Future<
    _i7.TonikResult<_i12.NotificationsSettingsRetrieveResponse, _i9.Response>
  >
  notificationsSettingsRetrieve({_i7.TonikCancellation? cancellation}) async =>
      this._notificationsSettingsRetrieve(cancellation: cancellation);

  /// Change one or more settings. The others stay as they are.
  ///
  /// Security:
  /// - HTTP Bearer
  _i6.Future<
    _i7.TonikResult<_i13.NotificationsSettingsUpdateResponse, _i9.Response>
  >
  notificationsSettingsUpdate({
    required _i14.NotificationSettingsChange body,
    _i7.TonikCancellation? cancellation,
  }) async =>
      this._notificationsSettingsUpdate(body: body, cancellation: cancellation);
}
