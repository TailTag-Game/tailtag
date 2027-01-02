// Generated code - do not modify by hand

// ignore_for_file: no_leading_underscores_for_library_prefixes

import 'dart:core' as _i2;

import 'package:meta/meta.dart' as _i1;
import 'package:tailtag_api/src/model/notification_error.dart' as _i3;

sealed class NotificationsRemovePhoneResponse {
  const NotificationsRemovePhoneResponse();
}

@_i1.immutable
class NotificationsRemovePhoneResponse204
    extends NotificationsRemovePhoneResponse {
  const NotificationsRemovePhoneResponse204();

  @_i2.override
  _i2.bool operator ==(_i2.Object other) {
    if (_i2.identical(this, other)) return true;
    return other is NotificationsRemovePhoneResponse204;
  }

  @_i2.override
  _i2.int get hashCode => this.runtimeType.hashCode;
}

@_i1.immutable
class NotificationsRemovePhoneResponse400
    extends NotificationsRemovePhoneResponse {
  const NotificationsRemovePhoneResponse400({required this.body});

  final _i3.NotificationError body;

  @_i2.override
  _i2.bool operator ==(_i2.Object other) {
    if (_i2.identical(this, other)) return true;
    return other is NotificationsRemovePhoneResponse400 &&
        other.body == this.body;
  }

  @_i2.override
  _i2.int get hashCode => this.body.hashCode;
}

@_i1.immutable
class NotificationsRemovePhoneResponse401
    extends NotificationsRemovePhoneResponse {
  const NotificationsRemovePhoneResponse401();

  @_i2.override
  _i2.bool operator ==(_i2.Object other) {
    if (_i2.identical(this, other)) return true;
    return other is NotificationsRemovePhoneResponse401;
  }

  @_i2.override
  _i2.int get hashCode => this.runtimeType.hashCode;
}
