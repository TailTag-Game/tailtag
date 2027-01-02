// Generated code - do not modify by hand

// ignore_for_file: no_leading_underscores_for_library_prefixes

import 'dart:convert' as _i5;
import 'dart:core' as _i3;

import 'package:meta/meta.dart' as _i2;
import 'package:tailtag_api/src/model/catch_request_alerts.dart' as _i4;
import 'package:tonik_util/tonik_util.dart' as _i1;

@_i2.immutable
class NotificationSettingsChange extends _i1.ObjectParameterEncodable
    implements _i1.UriEncodable {
  const NotificationSettingsChange({
    this.catchRequests,
    this.catchResults,
    this.sessionReminders,
  });

  factory NotificationSettingsChange.fromSimple(
    _i3.String? value, {
    required _i3.bool explode,
    _i3.bool isHeader = false,
  }) {
    final _$values = value.decodeObject(
      explode: explode,
      explodeSeparator: ',',
      expectedKeys: {r'catch_requests', r'catch_results', r'session_reminders'},
      listKeys: {},
      context: r'NotificationSettingsChange',
      isHeader: isHeader,
      percentDecodeKeys: false,
    );
    return NotificationSettingsChange(
      catchRequests: _$values[r'catch_requests'] == null
          ? null
          : _i4.CatchRequestAlerts.fromSimple(
              _$values[r'catch_requests'],
              explode: explode,
            ),
      catchResults: _$values[r'catch_results'].decodeSimpleNullableBool(
        context: r'NotificationSettingsChange.catch_results',
      ),
      sessionReminders: _$values[r'session_reminders'].decodeSimpleNullableBool(
        context: r'NotificationSettingsChange.session_reminders',
      ),
    );
  }

  factory NotificationSettingsChange.fromJson(_i3.Object? json) {
    final _$map = json.decodeMap(context: r'NotificationSettingsChange');
    return NotificationSettingsChange(
      catchRequests: _$map[r'catch_requests'] == null
          ? null
          : _i4.CatchRequestAlerts.fromJson(_$map[r'catch_requests']),
      catchResults: _$map[r'catch_results'].decodeJsonNullableBool(
        context: r'NotificationSettingsChange.catch_results',
      ),
      sessionReminders: _$map[r'session_reminders'].decodeJsonNullableBool(
        context: r'NotificationSettingsChange.session_reminders',
      ),
    );
  }

  factory NotificationSettingsChange.fromForm(
    _i3.String? value, {
    required _i3.bool explode,
  }) {
    final _$values = value.decodeObject(
      explode: explode,
      explodeSeparator: '&',
      expectedKeys: {r'catch_requests', r'catch_results', r'session_reminders'},
      listKeys: {},
      context: r'NotificationSettingsChange',
    );
    return NotificationSettingsChange(
      catchRequests: _$values[r'catch_requests'] == null
          ? null
          : _i4.CatchRequestAlerts.fromForm(
              _$values[r'catch_requests'],
              explode: explode,
            ),
      catchResults: _$values[r'catch_results'].decodeFormNullableBool(
        context: r'NotificationSettingsChange.catch_results',
      ),
      sessionReminders: _$values[r'session_reminders'].decodeFormNullableBool(
        context: r'NotificationSettingsChange.session_reminders',
      ),
    );
  }

  final _i4.CatchRequestAlerts? catchRequests;

  /// Alerts about approved catches of the caller.
  final _i3.bool? catchResults;

  /// The alert before a catch session of the caller ends.
  final _i3.bool? sessionReminders;

  @_i3.override
  _i3.Object? toJson() => {
    if (this.catchRequests != null)
      r'catch_requests': this.catchRequests?.toJson(),
    if (this.catchResults != null) r'catch_results': this.catchResults,
    if (this.sessionReminders != null)
      r'session_reminders': this.sessionReminders,
  };

  NotificationSettingsChange Function({
    _i4.CatchRequestAlerts? catchRequests,
    _i3.bool? catchResults,
    _i3.bool? sessionReminders,
  })
  get copyWith {
    const _i3.Object _sentinel = _i3.Object();
    return ({
      _i3.Object? catchRequests = _sentinel,
      _i3.Object? catchResults = _sentinel,
      _i3.Object? sessionReminders = _sentinel,
    }) => NotificationSettingsChange(
      catchRequests: _i3.identical(catchRequests, _sentinel)
          ? this.catchRequests
          : (catchRequests as _i4.CatchRequestAlerts?),
      catchResults: _i3.identical(catchResults, _sentinel)
          ? this.catchResults
          : (catchResults as _i3.bool?),
      sessionReminders: _i3.identical(sessionReminders, _sentinel)
          ? this.sessionReminders
          : (sessionReminders as _i3.bool?),
    );
  }

  @_i3.override
  _i3.bool operator ==(_i3.Object other) {
    if (_i3.identical(this, other)) return true;
    return other is NotificationSettingsChange &&
        other.catchRequests == this.catchRequests &&
        other.catchResults == this.catchResults &&
        other.sessionReminders == this.sessionReminders;
  }

  @_i3.override
  _i3.int get hashCode {
    return _i3.Object.hashAll([
      this.catchRequests,
      this.catchResults,
      this.sessionReminders,
    ]);
  }

  _i1.EncodingShape get currentEncodingShape => _i1.EncodingShape.complex;

  @_i3.override
  _i3.Map<_i3.String, _i1.PropertyValue> parameterProperties({
    _i3.bool allowEmpty = true,
  }) {
    final _$result = <_i3.String, _i1.PropertyValue>{};
    if (this.catchRequests != null) {
      _$result[r'catch_requests'] = _i1.PropertyValue.scalar(
        this.catchRequests!.toJson(),
      );
    }
    if (this.catchResults != null) {
      _$result[r'catch_results'] = _i1.PropertyValue.scalar(
        this.catchResults!.toString(),
      );
    }
    if (this.sessionReminders != null) {
      _$result[r'session_reminders'] = _i1.PropertyValue.scalar(
        this.sessionReminders!.toString(),
      );
    }
    return _$result;
  }

  @_i3.override
  _i3.String uriEncode({
    required _i3.bool allowEmpty,
    required _i5.Encoding textEncoding,
    _i3.bool useQueryComponent = false,
    _i3.bool allowReserved = false,
  }) {
    throw _i1.EncodingException(
      r'Cannot uriEncode NotificationSettingsChange: complex types cannot be URI-encoded',
    );
  }
}
