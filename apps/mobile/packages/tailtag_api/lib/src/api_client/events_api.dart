// Generated code - do not modify by hand

// ignore_for_file: no_leading_underscores_for_library_prefixes

import 'dart:core' as _i3;

import 'package:http/http.dart' as _i6;
import 'package:tailtag_api/src/model/event_read_payload.dart' as _i7;
import 'package:tailtag_api/src/operation/events_mark_read.dart' as _i2;
import 'package:tailtag_api/src/response_wrapper/events_mark_read_response.dart'
    as _i5;
import 'package:tailtag_api/src/server/server.dart' as _i1;
import 'package:tonik_util/tonik_util.dart' as _i4;

class EventsApi {
  EventsApi(_i1.Server server)
    : _eventsMarkRead = _i2.EventsMarkRead(server.baseUrl, () => server.client);

  final _i2.EventsMarkRead _eventsMarkRead;

  /// Mark the caller's own events of one kind as read. An event that is not visible yet stays unread, for example a decline in its first 10 seconds. A repeat changes nothing and returns 204 too.
  ///
  /// Security:
  /// - HTTP Bearer
  _i3.Future<_i4.TonikResult<_i5.EventsMarkReadResponse, _i6.Response>>
  eventsMarkRead({
    required _i7.EventReadPayload body,
    _i4.TonikCancellation? cancellation,
  }) async => this._eventsMarkRead(body: body, cancellation: cancellation);
}
