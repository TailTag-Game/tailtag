// Generated code - do not modify by hand

// ignore_for_file: no_leading_underscores_for_library_prefixes

import 'dart:convert' as _i6;
import 'dart:core' as _i3;

import 'package:meta/meta.dart' as _i2;
import 'package:tailtag_api/src/model/report_payload_reason_model.dart' as _i5;
import 'package:tailtag_api/src/model/report_payload_target_model.dart' as _i4;
import 'package:tonik_util/tonik_util.dart' as _i1;

/// Exactly one source. A suit takes tag_payload, catch_request_id, or catch_id. A player takes catch_request_id.
@_i2.immutable
class ReportPayload extends _i1.ObjectParameterEncodable
    implements _i1.UriEncodable {
  const ReportPayload({
    required this.target,
    required this.reason,
    this.tagPayload,
    this.catchRequestId,
    this.catchId,
    this.note,
  });

  factory ReportPayload.fromSimple(
    _i3.String? value, {
    required _i3.bool explode,
    _i3.bool isHeader = false,
  }) {
    final _$values = value.decodeObject(
      explode: explode,
      explodeSeparator: ',',
      expectedKeys: {
        r'target',
        r'tag_payload',
        r'catch_request_id',
        r'catch_id',
        r'reason',
        r'note',
      },
      listKeys: {},
      context: r'ReportPayload',
      isHeader: isHeader,
      percentDecodeKeys: false,
    );
    return ReportPayload(
      target: _i4.ReportPayloadTargetModel.fromSimple(
        _$values[r'target'],
        explode: explode,
      ),
      tagPayload: _$values[r'tag_payload'].decodeSimpleNullableString(
        context: r'ReportPayload.tag_payload',
      ),
      catchRequestId: _$values[r'catch_request_id'].decodeSimpleNullableInt(
        context: r'ReportPayload.catch_request_id',
      ),
      catchId: _$values[r'catch_id'].decodeSimpleNullableInt(
        context: r'ReportPayload.catch_id',
      ),
      reason: _i5.ReportPayloadReasonModel.fromSimple(
        _$values[r'reason'],
        explode: explode,
      ),
      note: _$values[r'note'].decodeSimpleNullableString(
        context: r'ReportPayload.note',
      ),
    );
  }

  factory ReportPayload.fromJson(_i3.Object? json) {
    final _$map = json.decodeMap(context: r'ReportPayload');
    return ReportPayload(
      target: _i4.ReportPayloadTargetModel.fromJson(_$map[r'target']),
      tagPayload: _$map[r'tag_payload'].decodeJsonNullableString(
        context: r'ReportPayload.tag_payload',
      ),
      catchRequestId: _$map[r'catch_request_id'].decodeJsonNullableInt(
        context: r'ReportPayload.catch_request_id',
      ),
      catchId: _$map[r'catch_id'].decodeJsonNullableInt(
        context: r'ReportPayload.catch_id',
      ),
      reason: _i5.ReportPayloadReasonModel.fromJson(_$map[r'reason']),
      note: _$map[r'note'].decodeJsonNullableString(
        context: r'ReportPayload.note',
      ),
    );
  }

  factory ReportPayload.fromForm(
    _i3.String? value, {
    required _i3.bool explode,
  }) {
    final _$values = value.decodeObject(
      explode: explode,
      explodeSeparator: '&',
      expectedKeys: {
        r'target',
        r'tag_payload',
        r'catch_request_id',
        r'catch_id',
        r'reason',
        r'note',
      },
      listKeys: {},
      context: r'ReportPayload',
    );
    return ReportPayload(
      target: _i4.ReportPayloadTargetModel.fromForm(
        _$values[r'target'],
        explode: explode,
      ),
      tagPayload: _$values[r'tag_payload'].decodeFormNullableString(
        context: r'ReportPayload.tag_payload',
      ),
      catchRequestId: _$values[r'catch_request_id'].decodeFormNullableInt(
        context: r'ReportPayload.catch_request_id',
      ),
      catchId: _$values[r'catch_id'].decodeFormNullableInt(
        context: r'ReportPayload.catch_id',
      ),
      reason: _i5.ReportPayloadReasonModel.fromForm(
        _$values[r'reason'],
        explode: explode,
      ),
      note: _$values[r'note'].decodeFormNullableString(
        context: r'ReportPayload.note',
      ),
    );
  }

  final _i4.ReportPayloadTargetModel target;

  final _i3.String? tagPayload;

  final _i3.int? catchRequestId;

  final _i3.int? catchId;

  final _i5.ReportPayloadReasonModel reason;

  final _i3.String? note;

  @_i3.override
  _i3.Object? toJson() => {
    r'target': this.target.toJson(),
    if (this.tagPayload != null) r'tag_payload': this.tagPayload,
    if (this.catchRequestId != null) r'catch_request_id': this.catchRequestId,
    if (this.catchId != null) r'catch_id': this.catchId,
    r'reason': this.reason.toJson(),
    if (this.note != null) r'note': this.note,
  };

  ReportPayload Function({
    _i4.ReportPayloadTargetModel? target,
    _i3.String? tagPayload,
    _i3.int? catchRequestId,
    _i3.int? catchId,
    _i5.ReportPayloadReasonModel? reason,
    _i3.String? note,
  })
  get copyWith {
    const _i3.Object _sentinel = _i3.Object();
    return ({
      _i4.ReportPayloadTargetModel? target,
      _i3.Object? tagPayload = _sentinel,
      _i3.Object? catchRequestId = _sentinel,
      _i3.Object? catchId = _sentinel,
      _i5.ReportPayloadReasonModel? reason,
      _i3.Object? note = _sentinel,
    }) => ReportPayload(
      target: target ?? this.target,
      tagPayload: _i3.identical(tagPayload, _sentinel)
          ? this.tagPayload
          : (tagPayload as _i3.String?),
      catchRequestId: _i3.identical(catchRequestId, _sentinel)
          ? this.catchRequestId
          : (catchRequestId as _i3.int?),
      catchId: _i3.identical(catchId, _sentinel)
          ? this.catchId
          : (catchId as _i3.int?),
      reason: reason ?? this.reason,
      note: _i3.identical(note, _sentinel) ? this.note : (note as _i3.String?),
    );
  }

  @_i3.override
  _i3.bool operator ==(_i3.Object other) {
    if (_i3.identical(this, other)) return true;
    return other is ReportPayload &&
        other.target == this.target &&
        other.tagPayload == this.tagPayload &&
        other.catchRequestId == this.catchRequestId &&
        other.catchId == this.catchId &&
        other.reason == this.reason &&
        other.note == this.note;
  }

  @_i3.override
  _i3.int get hashCode {
    return _i3.Object.hashAll([
      this.target,
      this.tagPayload,
      this.catchRequestId,
      this.catchId,
      this.reason,
      this.note,
    ]);
  }

  _i1.EncodingShape get currentEncodingShape => _i1.EncodingShape.complex;

  @_i3.override
  _i3.Map<_i3.String, _i1.PropertyValue> parameterProperties({
    _i3.bool allowEmpty = true,
  }) {
    final _$result = <_i3.String, _i1.PropertyValue>{};
    _$result[r'target'] = _i1.PropertyValue.scalar(this.target.toJson());
    if (this.tagPayload != null) {
      _$result[r'tag_payload'] = _i1.PropertyValue.scalar(this.tagPayload!);
    }
    if (this.catchRequestId != null) {
      _$result[r'catch_request_id'] = _i1.PropertyValue.scalar(
        this.catchRequestId!.toString(),
      );
    }
    if (this.catchId != null) {
      _$result[r'catch_id'] = _i1.PropertyValue.scalar(
        this.catchId!.toString(),
      );
    }
    _$result[r'reason'] = _i1.PropertyValue.scalar(this.reason.toJson());
    if (this.note != null) {
      _$result[r'note'] = _i1.PropertyValue.scalar(this.note!);
    }
    return _$result;
  }

  @_i3.override
  _i3.String uriEncode({
    required _i3.bool allowEmpty,
    required _i6.Encoding textEncoding,
    _i3.bool useQueryComponent = false,
    _i3.bool allowReserved = false,
  }) {
    throw _i1.EncodingException(
      r'Cannot uriEncode ReportPayload: complex types cannot be URI-encoded',
    );
  }
}
