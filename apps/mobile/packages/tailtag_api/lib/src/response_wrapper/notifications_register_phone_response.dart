// Generated code - do not modify by hand

// ignore_for_file: no_leading_underscores_for_library_prefixes

import 'dart:core' as _i2;

import 'package:meta/meta.dart' as _i1;
import 'package:tailtag_api/src/model/detail_error.dart' as _i4;
import 'package:tailtag_api/src/model/notification_error.dart' as _i3;

sealed class NotificationsRegisterPhoneResponse {
  const NotificationsRegisterPhoneResponse();
}

@_i1.immutable
class NotificationsRegisterPhoneResponse204
    extends NotificationsRegisterPhoneResponse {
  const NotificationsRegisterPhoneResponse204();

  @_i2.override
  _i2.bool operator ==(_i2.Object other) {
    if (_i2.identical(this, other)) return true;
    return other is NotificationsRegisterPhoneResponse204;
  }

  @_i2.override
  _i2.int get hashCode => this.runtimeType.hashCode;
}

@_i1.immutable
class NotificationsRegisterPhoneResponse400
    extends NotificationsRegisterPhoneResponse {
  const NotificationsRegisterPhoneResponse400({required this.body});

  final _i3.NotificationError body;

  @_i2.override
  _i2.bool operator ==(_i2.Object other) {
    if (_i2.identical(this, other)) return true;
    return other is NotificationsRegisterPhoneResponse400 &&
        other.body == this.body;
  }

  @_i2.override
  _i2.int get hashCode => this.body.hashCode;
}

@_i1.immutable
class NotificationsRegisterPhoneResponse401
    extends NotificationsRegisterPhoneResponse {
  const NotificationsRegisterPhoneResponse401();

  @_i2.override
  _i2.bool operator ==(_i2.Object other) {
    if (_i2.identical(this, other)) return true;
    return other is NotificationsRegisterPhoneResponse401;
  }

  @_i2.override
  _i2.int get hashCode => this.runtimeType.hashCode;
}

@_i1.immutable
class NotificationsRegisterPhoneResponse403
    extends NotificationsRegisterPhoneResponse {
  const NotificationsRegisterPhoneResponse403({required this.body});

  final _i4.DetailError body;

  @_i2.override
  _i2.bool operator ==(_i2.Object other) {
    if (_i2.identical(this, other)) return true;
    return other is NotificationsRegisterPhoneResponse403 &&
        other.body == this.body;
  }

  @_i2.override
  _i2.int get hashCode => this.body.hashCode;
}
