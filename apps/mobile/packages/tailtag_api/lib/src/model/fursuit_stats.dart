// Generated code - do not modify by hand

// ignore_for_file: no_leading_underscores_for_library_prefixes

import 'dart:convert' as _i4;
import 'dart:core' as _i3;

import 'package:meta/meta.dart' as _i2;
import 'package:tonik_util/tonik_util.dart' as _i1;

/// Numbers over all conventions. last_session_started_at is null when the suit never had a catch session.
@_i2.immutable
class FursuitStats extends _i1.ObjectParameterEncodable
    implements _i1.UriEncodable {
  const FursuitStats({
    required this.fursuitId,
    required this.catchCount,
    required this.sessionCount,
    required this.lastSessionStartedAt,
  });

  factory FursuitStats.fromSimple(
    _i3.String? value, {
    required _i3.bool explode,
    _i3.bool isHeader = false,
  }) {
    final _$values = value.decodeObject(
      explode: explode,
      explodeSeparator: ',',
      expectedKeys: {
        r'fursuit_id',
        r'catch_count',
        r'session_count',
        r'last_session_started_at',
      },
      listKeys: {},
      context: r'FursuitStats',
      isHeader: isHeader,
      percentDecodeKeys: false,
    );
    return FursuitStats(
      fursuitId: _$values[r'fursuit_id'].decodeSimpleInt(
        context: r'FursuitStats.fursuit_id',
      ),
      catchCount: _$values[r'catch_count'].decodeSimpleInt(
        context: r'FursuitStats.catch_count',
      ),
      sessionCount: _$values[r'session_count'].decodeSimpleInt(
        context: r'FursuitStats.session_count',
      ),
      lastSessionStartedAt: _$values[r'last_session_started_at']
          .decodeSimpleNullableDateTime(
            context: r'FursuitStats.last_session_started_at',
          ),
    );
  }

  factory FursuitStats.fromJson(_i3.Object? json) {
    final _$map = json.decodeMap(context: r'FursuitStats');
    return FursuitStats(
      fursuitId: _$map[r'fursuit_id'].decodeJsonInt(
        context: r'FursuitStats.fursuit_id',
      ),
      catchCount: _$map[r'catch_count'].decodeJsonInt(
        context: r'FursuitStats.catch_count',
      ),
      sessionCount: _$map[r'session_count'].decodeJsonInt(
        context: r'FursuitStats.session_count',
      ),
      lastSessionStartedAt: _$map[r'last_session_started_at']
          .decodeJsonNullableDateTime(
            context: r'FursuitStats.last_session_started_at',
          ),
    );
  }

  factory FursuitStats.fromForm(
    _i3.String? value, {
    required _i3.bool explode,
  }) {
    final _$values = value.decodeObject(
      explode: explode,
      explodeSeparator: '&',
      expectedKeys: {
        r'fursuit_id',
        r'catch_count',
        r'session_count',
        r'last_session_started_at',
      },
      listKeys: {},
      context: r'FursuitStats',
    );
    return FursuitStats(
      fursuitId: _$values[r'fursuit_id'].decodeFormInt(
        context: r'FursuitStats.fursuit_id',
      ),
      catchCount: _$values[r'catch_count'].decodeFormInt(
        context: r'FursuitStats.catch_count',
      ),
      sessionCount: _$values[r'session_count'].decodeFormInt(
        context: r'FursuitStats.session_count',
      ),
      lastSessionStartedAt: _$values[r'last_session_started_at']
          .decodeFormNullableDateTime(
            context: r'FursuitStats.last_session_started_at',
          ),
    );
  }

  final _i3.int fursuitId;

  final _i3.int catchCount;

  final _i3.int sessionCount;

  final _i3.DateTime? lastSessionStartedAt;

  @_i3.override
  _i3.Object? toJson() => {
    r'fursuit_id': this.fursuitId,
    r'catch_count': this.catchCount,
    r'session_count': this.sessionCount,
    r'last_session_started_at': this.lastSessionStartedAt
        ?.toTimeZonedIso8601String(),
  };

  FursuitStats Function({
    _i3.int? fursuitId,
    _i3.int? catchCount,
    _i3.int? sessionCount,
    _i3.DateTime? lastSessionStartedAt,
  })
  get copyWith {
    const _i3.Object _sentinel = _i3.Object();
    return ({
      _i3.int? fursuitId,
      _i3.int? catchCount,
      _i3.int? sessionCount,
      _i3.Object? lastSessionStartedAt = _sentinel,
    }) => FursuitStats(
      fursuitId: fursuitId ?? this.fursuitId,
      catchCount: catchCount ?? this.catchCount,
      sessionCount: sessionCount ?? this.sessionCount,
      lastSessionStartedAt: _i3.identical(lastSessionStartedAt, _sentinel)
          ? this.lastSessionStartedAt
          : (lastSessionStartedAt as _i3.DateTime?),
    );
  }

  @_i3.override
  _i3.bool operator ==(_i3.Object other) {
    if (_i3.identical(this, other)) return true;
    return other is FursuitStats &&
        other.fursuitId == this.fursuitId &&
        other.catchCount == this.catchCount &&
        other.sessionCount == this.sessionCount &&
        other.lastSessionStartedAt == this.lastSessionStartedAt;
  }

  @_i3.override
  _i3.int get hashCode {
    return _i3.Object.hashAll([
      this.fursuitId,
      this.catchCount,
      this.sessionCount,
      this.lastSessionStartedAt,
    ]);
  }

  _i1.EncodingShape get currentEncodingShape => _i1.EncodingShape.complex;

  @_i3.override
  _i3.Map<_i3.String, _i1.PropertyValue> parameterProperties({
    _i3.bool allowEmpty = true,
  }) {
    final _$result = <_i3.String, _i1.PropertyValue>{};
    _$result[r'fursuit_id'] = _i1.PropertyValue.scalar(
      this.fursuitId.toString(),
    );
    _$result[r'catch_count'] = _i1.PropertyValue.scalar(
      this.catchCount.toString(),
    );
    _$result[r'session_count'] = _i1.PropertyValue.scalar(
      this.sessionCount.toString(),
    );
    if (this.lastSessionStartedAt != null) {
      _$result[r'last_session_started_at'] = _i1.PropertyValue.scalar(
        this.lastSessionStartedAt!.toTimeZonedIso8601String(),
      );
    }
    return _$result;
  }

  @_i3.override
  _i3.String uriEncode({
    required _i3.bool allowEmpty,
    required _i4.Encoding textEncoding,
    _i3.bool useQueryComponent = false,
    _i3.bool allowReserved = false,
  }) {
    throw _i1.EncodingException(
      r'Cannot uriEncode FursuitStats: complex types cannot be URI-encoded',
    );
  }
}
