// Generated code - do not modify by hand

// ignore_for_file: no_leading_underscores_for_library_prefixes

import 'dart:core' as _i3;

import 'package:meta/meta.dart' as _i1;
import 'package:tailtag_api/src/model/detail_error.dart' as _i5;
import 'package:tailtag_api/src/model/notification_error.dart' as _i4;
import 'package:tailtag_api/src/model/notification_settings.dart' as _i2;

sealed class NotificationsSettingsUpdateResponse {
  const NotificationsSettingsUpdateResponse();
}

@_i1.immutable
class NotificationsSettingsUpdateResponse200
    extends NotificationsSettingsUpdateResponse {
  const NotificationsSettingsUpdateResponse200({required this.body});

  final _i2.NotificationSettings body;

  @_i3.override
  _i3.bool operator ==(_i3.Object other) {
    if (_i3.identical(this, other)) return true;
    return other is NotificationsSettingsUpdateResponse200 &&
        other.body == this.body;
  }

  @_i3.override
  _i3.int get hashCode => this.body.hashCode;
}

@_i1.immutable
class NotificationsSettingsUpdateResponse400
    extends NotificationsSettingsUpdateResponse {
  const NotificationsSettingsUpdateResponse400({required this.body});

  final _i4.NotificationError body;

  @_i3.override
  _i3.bool operator ==(_i3.Object other) {
    if (_i3.identical(this, other)) return true;
    return other is NotificationsSettingsUpdateResponse400 &&
        other.body == this.body;
  }

  @_i3.override
  _i3.int get hashCode => this.body.hashCode;
}

@_i1.immutable
class NotificationsSettingsUpdateResponse401
    extends NotificationsSettingsUpdateResponse {
  const NotificationsSettingsUpdateResponse401();

  @_i3.override
  _i3.bool operator ==(_i3.Object other) {
    if (_i3.identical(this, other)) return true;
    return other is NotificationsSettingsUpdateResponse401;
  }

  @_i3.override
  _i3.int get hashCode => this.runtimeType.hashCode;
}

@_i1.immutable
class NotificationsSettingsUpdateResponse403
    extends NotificationsSettingsUpdateResponse {
  const NotificationsSettingsUpdateResponse403({required this.body});

  final _i5.DetailError body;

  @_i3.override
  _i3.bool operator ==(_i3.Object other) {
    if (_i3.identical(this, other)) return true;
    return other is NotificationsSettingsUpdateResponse403 &&
        other.body == this.body;
  }

  @_i3.override
  _i3.int get hashCode => this.body.hashCode;
}
