import "dart:async";
import "dart:convert";

import "package:flutter/services.dart";
import "package:flutter_riverpod/flutter_riverpod.dart";
import "package:flutter_test/flutter_test.dart";
import "package:http/http.dart" as http;
import "package:material_ui/material_ui.dart";
import "package:tailtag_mobile/app/app.dart";
import "package:tailtag_mobile/app/router.dart";
import "package:tailtag_mobile/core/auth/auth_providers.dart";
import "package:tailtag_mobile/core/catches/camera_permission.dart";
import "package:tailtag_mobile/core/catches/catch_providers.dart";
import "package:tailtag_mobile/core/catches/catch_repository.dart";
import "package:tailtag_mobile/core/catches/qr_scanner.dart";
import "package:tailtag_mobile/core/config/app_config.dart";
import "package:tailtag_mobile/core/config/app_config_provider.dart";
import "package:tailtag_mobile/core/conventions/convention_providers.dart";
import "package:tailtag_mobile/core/conventions/convention_repository.dart";
import "package:tailtag_mobile/core/diagnostics/report_code.dart";
import "package:tailtag_mobile/core/feature_flags/feature_flags_providers.dart";
import "package:tailtag_mobile/core/feature_flags/feature_flags_repository.dart";
import "package:tailtag_mobile/core/fursuits/fursuit.dart";
import "package:tailtag_mobile/core/fursuits/fursuit_providers.dart";
import "package:tailtag_mobile/core/fursuits/fursuit_repository.dart";
import "package:tailtag_mobile/core/fursuits/photo_crop_math.dart";
import "package:tailtag_mobile/core/fursuits/photo_cropper.dart";
import "package:tailtag_mobile/core/fursuits/photo_source.dart";
import "package:tailtag_mobile/core/fursuits/tag_share.dart";
import "package:tailtag_mobile/core/privacy/privacy_policy.dart";
import "package:tailtag_mobile/core/reports/report_providers.dart";
import "package:tailtag_mobile/core/reports/report_repository.dart";
import "package:tailtag_mobile/core/session/account_deletion_providers.dart";
import "package:tailtag_mobile/core/session/account_deletion_repository.dart";
import "package:tailtag_mobile/core/session/current_user_providers.dart";
import "package:tailtag_mobile/core/session/current_user_repository.dart";
import "package:tailtag_mobile/core/session/player_profile_providers.dart";
import "package:tailtag_mobile/core/session/player_profile_repository.dart";
import "package:tailtag_mobile/core/ui/delayed_visibility.dart";
import "package:tailtag_mobile/core/ui/tokens.dart";
import "package:tailtag_mobile/features/conventions/home_controller.dart";

import "api_test_support.dart";
import "auth_test_support.dart";

/// One answer to a `/api/profile/` request, in the server's response shape.
final class ProfileReply {
  /// Creates an answer with [status] and [body].
  const new({
    this.status = 200,
    this.body = _completeBody,
    this.fails = false,
    this.held = false,
  });

  static const _completeBody =
      '{"handle": "finn_42", "display_name": "Finn", "avatar_url": null, '
      '"onboarding_complete": true, "is_enabled": true, '
      '"handle_change_available_at": null, '
      '"terms_acceptance_required": false}';

  /// An enabled, completed profile.
  static const complete = ProfileReply();

  /// An enabled profile with no onboarding yet.
  static const incomplete = ProfileReply(
    body:
        '{"handle": null, "display_name": null, "avatar_url": null, '
        '"onboarding_complete": false, "is_enabled": true, '
        '"handle_change_available_at": null, '
        '"terms_acceptance_required": true}',
  );

  /// A disabled profile that finished onboarding.
  static const disabled = ProfileReply(
    body:
        '{"handle": "finn_42", "display_name": "Finn", "avatar_url": null, '
        '"onboarding_complete": true, "is_enabled": false, '
        '"handle_change_available_at": null, '
        '"terms_acceptance_required": false}',
  );

  /// An enabled, onboarded profile that has not accepted the current terms
  /// of use (#567).
  static const termsRequired = ProfileReply(
    body:
        '{"handle": "finn_42", "display_name": "Finn", "avatar_url": null, '
        '"onboarding_complete": true, "is_enabled": true, '
        '"handle_change_available_at": null, '
        '"terms_acceptance_required": true}',
  );

  /// A disabled profile with no onboarding yet.
  static const disabledIncomplete = ProfileReply(
    body:
        '{"handle": null, "display_name": null, "avatar_url": null, '
        '"onboarding_complete": false, "is_enabled": false, '
        '"handle_change_available_at": null, '
        '"terms_acceptance_required": true}',
  );

  /// The connection breaks before an answer arrives.
  static const brokenConnection = ProfileReply(fails: true);

  /// The answer waits until the test calls `releaseProfile`.
  static const stalled = ProfileReply(held: true);

  final int status;
  final String body;
  final bool fails;
  final bool held;
}

/// A `Convention` in the server's response shape. With [reviewOpen] it has
/// a time zone and an open review window that closes at [deadlineAt], the
/// start of the local day [deadlineDate].
String conventionJson({
  int id = 10,
  String name = "Test Con",
  String status = "active",
  String start = "2026-11-08",
  String end = "2026-11-10",
  bool reviewOpen = false,
  String deadlineAt = "2026-11-13T05:00:00Z",
  String deadlineDate = "2026-11-13",
}) => reviewOpen
    ? '{"id": $id, "name": "$name", "status": "$status", '
          '"start_date": "$start", "end_date": "$end", '
          '"time_zone": "America/New_York", '
          '"review_deadline_at": "$deadlineAt", '
          '"review_deadline_local_date": "$deadlineDate", "review_open": true}'
    : '{"id": $id, "name": "$name", "status": "$status", '
          '"start_date": "$start", "end_date": "$end", '
          '"time_zone": null, "review_deadline_at": null, '
          '"review_deadline_local_date": null, "review_open": false}';

/// A `ConventionEnrollment` in the server's response shape.
String enrollmentJson({int id = 7, String? convention, bool selected = true}) =>
    '{"id": $id, "convention": ${convention ?? conventionJson()}, '
    '"is_active": $selected, "created_at": "2026-10-01T12:00:00Z"}';

/// One answer to a `/api/conventions/` request.
final class ConventionReply {
  /// Creates an answer with [status] and [body].
  const new({
    this.status = 200,
    this.body = "{}",
    this.fails = false,
    this.held = false,
    this.headers = const {},
  });

  /// An array answer of [items].
  factory list(List<String> items) =>
      ConventionReply(body: "[${items.join(", ")}]");

  /// The `{enrollment: ...}` answer of `/api/conventions/active/`. A null
  /// [enrollment] means no selection.
  factory selection(String? enrollment) =>
      ConventionReply(body: '{"enrollment": ${enrollment ?? "null"}}');

  /// The connection breaks before an answer arrives.
  static const brokenConnection = ConventionReply(fails: true);

  /// The answer waits until the test calls `releaseConvention`.
  static const stalled = ConventionReply(held: true);

  final int status;
  final String body;
  final bool fails;
  final bool held;

  /// Extra response headers, such as `retry-after`.
  final Map<String, String> headers;
}

/// A network for the entry reads, whose answers the test controls.
///
/// Each `GET /api/me/` gets the next queued status at once. When that queue
/// is empty, the request waits until the test calls [release].
///
/// Each `/api/profile/` and `/api/profile/terms/` request gets the next
/// [ProfileReply]. When that queue
/// is empty, the answer is a completed profile. When the selection queue is
/// empty, the answer is a selected convention, so a test about identity or
/// sign-out reaches the home.
final class ScriptedNetwork extends http.BaseClient {
  /// Creates a network that answers `GET /api/me/` with [statuses] and
  /// `/api/profile/` with [profiles], in order.
  new([List<int> statuses = const [], List<ProfileReply> profiles = const []])
    : _queue = [...statuses],
      _profiles = [...profiles];

  /// Creates a network with answers for the convention requests too, in
  /// order.
  factory withConventions(
    List<int> statuses,
    List<ProfileReply> profiles, {
    List<ConventionReply> selections = const [],
    List<ConventionReply> conventions = const [],
    List<ConventionReply> enrollments = const [],
    List<ConventionReply> writes = const [],
  }) => ScriptedNetwork(statuses, profiles)
    .._selections.addAll(selections)
    .._conventions.addAll(conventions)
    .._enrollments.addAll(enrollments)
    .._writes.addAll(writes);

  final List<int> _queue;
  final List<ProfileReply> _profiles;
  final List<ConventionReply> _selections = [];
  final List<ConventionReply> _conventions = [];
  final List<ConventionReply> _enrollments = [];
  final List<ConventionReply> _writes = [];
  final List<ConventionReply> _accountReplies = [];
  final Map<String, List<ConventionReply>> _suitReplies = {};
  final Map<String, List<ConventionReply>> _catchReplies = {};
  final List<Completer<http.StreamedResponse>> _heldCatches = [];
  final List<Completer<http.StreamedResponse>> _heldSuits = [];
  final List<ConventionReply> _avatarReplies = [];
  final List<Completer<http.StreamedResponse>> _heldAvatars = [];
  final List<Completer<http.StreamedResponse>> _heldConventions = [];
  final List<Completer<http.StreamedResponse>> _held = [];
  final List<Completer<http.StreamedResponse>> _heldProfiles = [];

  /// The number of `GET /api/me/` requests sent so far.
  int requests = 0;

  /// The answer to each `GET /api/feature-flags/`. Passkeys are on by
  /// default, so tests about other flows see every passkey control (#548).
  /// Flag reads stay out of [log].
  ConventionReply flags = const ConventionReply(
    body:
        '{"passkeys_enabled": true, "terms_required": false, '
        '"notifications_enabled": false}',
  );

  /// The number of `GET /api/feature-flags/` requests sent so far.
  int flagReads = 0;

  final List<Completer<http.StreamedResponse>> _heldFlags = [];

  /// Answers held flag read [index] with [reply].
  void releaseFlags(int index, ConventionReply reply) =>
      _heldFlags[index].complete(_replyWith(reply.status, reply.body));

  /// Each request as `METHOD path`, in the order that it was sent.
  final List<String> log = [];

  /// The JSON body of each `PUT /api/profile/`, in order.
  final List<Map<String, Object?>> profilePuts = [];

  /// The JSON body of each `PATCH /api/profile/`, in order (#570).
  final List<Map<String, Object?>> profilePatches = [];

  /// The JSON body of each `POST /api/profile/terms/`, in order (#567).
  final List<Map<String, Object?>> termsAccepts = [];

  /// The number of `GET /api/profile/` requests sent so far.
  int profileGets = 0;

  /// The number of held profile requests whose abort trigger fired.
  int profileAborts = 0;

  /// Each convention write as `METHOD path` and its JSON body, in order.
  final List<({String request, Map<String, Object?> body})> conventionWrites =
      [];

  /// The number of held convention requests whose abort trigger fired.
  int conventionAborts = 0;

  /// Each suit request as `METHOD path` and its body text, in order. Suit
  /// requests are those under `/api/fursuits/` and the participation
  /// routes under `/api/conventions/{id}/fursuit-activations/`.
  final List<({String request, String body})> suitRequests = [];

  /// Queues [reply] for the next suit [request], such as
  /// `GET /api/fursuits/`. With no queued reply, a list read answers `[]`
  /// and any other suit request answers 500.
  void enqueueSuit(String request, ConventionReply reply) =>
      (_suitReplies[request] ??= []).add(reply);

  /// Each catch request under `/api/catches/`, each report on
  /// `/api/reports/`, and each single convention read, as `METHOD path?query`
  /// and its body text, in order.
  final List<({String request, String body})> catchRequests = [];

  /// Queues [reply] for the next catch [request], such as
  /// `POST /api/catches/requests/` or `GET /api/conventions/12/`. With no
  /// queued reply, a list read answers an empty list, the pending summary
  /// answers no pending requests, a single convention read answers 404, and
  /// any other request answers 500.
  void enqueueCatch(String request, ConventionReply reply) =>
      (_catchReplies[request] ??= []).add(reply);

  /// Answers held catch request [index] with [reply].
  void releaseCatch(int index, ConventionReply reply) => _heldCatches[index]
      .complete(_replyWith(reply.status, reply.body, reply.headers));

  /// Each read that only the home sends (#637), as `METHOD path?query`: its
  /// newest catches, its count of requests to review, and its first suit
  /// reads. They stay out of [catchRequests] and [suitRequests] and take no
  /// reply that a test queued for another screen.
  final List<String> homeRequests = [];

  final Map<String, List<ConventionReply>> _homeReplies = {};

  /// Queues [reply] for the next home read of [path], such as
  /// `/api/catches/`. With no queued reply, the home gets empty data.
  ///
  /// The home and the suit screens send the same suit reads. The first one of
  /// each path is the one of the home, and later ones answer [enqueueSuit].
  void enqueueHome(String path, ConventionReply reply) =>
      (_homeReplies[path] ??= []).add(reply);

  bool _isHomeRead(http.BaseRequest request) {
    if (request.method != "GET") {
      return false;
    }
    final path = request.url.path;
    final query = request.url.queryParameters;
    return switch (path) {
      "/api/catches/" => query["page_size"] == "$homeRowLimit",
      "/api/catches/incoming-requests/summary/" => query.containsKey(
        "convention_id",
      ),
      _ =>
        (path == "/api/fursuits/" || path.endsWith("/fursuit-activations/")) &&
            !homeRequests.contains("GET $path"),
    };
  }

  Future<http.StreamedResponse> _sendHome(http.BaseRequest request) async {
    final path = request.url.path;
    final query = request.url.query;
    homeRequests.add(query.isEmpty ? "GET $path" : "GET $path?$query");
    final queue = _homeReplies[path];
    final reply = queue != null && queue.isNotEmpty
        ? queue.removeAt(0)
        : ConventionReply(
            body: switch (path) {
              "/api/catches/" =>
                '{"catch_count": 0, "next": null, "previous": null, '
                    '"results": []}',
              "/api/catches/incoming-requests/summary/" =>
                '{"pending_count": 0, "fursuits": []}',
              _ => "[]",
            },
          );
    if (reply.fails) {
      throw http.ClientException("connection broke", request.url);
    }
    if (!reply.held) {
      return _replyWith(reply.status, reply.body);
    }
    final held = Completer<http.StreamedResponse>();
    _heldHome.add(held);
    return await held.future;
  }

  final List<Completer<http.StreamedResponse>> _heldHome = [];

  /// Answers held home read [index] with [reply].
  void releaseHome(int index, ConventionReply reply) =>
      _heldHome[index].complete(_replyWith(reply.status, reply.body));

  /// Whether [request] is the pending summary read. The home and the suit
  /// screens send it on their own (#512), so tests about other traffic
  /// leave it out. Every other review request stays visible.
  static bool _isReviewRead(String request) =>
      request.split("?").first == "GET /api/catches/incoming-requests/summary/";

  /// [log] without the pending summary reads.
  List<String> get logWithoutReview =>
      log.where((item) => !_isReviewRead(item)).toList();

  /// [catchRequests] without the pending summary reads.
  List<({String request, String body})> get catchRequestsWithoutReview =>
      catchRequests.where((item) => !_isReviewRead(item.request)).toList();

  /// The number of catch requests sent to [request], without the query.
  int catchCount(String request) => catchRequests
      .where((item) => item.request.split("?").first == request)
      .length;

  /// Answers held suit request [index] with [reply].
  void releaseSuit(int index, ConventionReply reply) =>
      _heldSuits[index].complete(_replyWith(reply.status, reply.body));

  /// The number of requests sent to [request], such as
  /// `GET /api/profile/`.
  int count(String request) => log.where((item) => item == request).length;

  /// Each `/api/profile/avatar/` request as `METHOD path` and its raw body
  /// bytes, in order (#560).
  final List<({String request, List<int> body})> avatarRequests = [];

  /// The number of held avatar requests whose abort trigger fired.
  int avatarAborts = 0;

  /// Queues [reply] for the next `/api/profile/avatar/` request. With no
  /// queued reply, the request answers 500.
  void enqueueAvatar(ConventionReply reply) => _avatarReplies.add(reply);

  /// Answers held avatar request [index] with [reply].
  void releaseAvatar(int index, ConventionReply reply) =>
      _heldAvatars[index].complete(_replyWith(reply.status, reply.body));

  /// Queues [reply] for the next `DELETE /api/account/` (#555). With no
  /// queued reply, the request answers 500.
  void enqueueAccount(ConventionReply reply) => _accountReplies.add(reply);

  final List<ConventionReply> _appleReplies = [];

  /// The JSON body of each `POST /api/account/apple-revocation/`, in order
  /// (#561).
  final List<Map<String, Object?>> appleRevocations = [];

  /// Queues [reply] for the next Apple revocation. With no queued reply, the
  /// request answers 500.
  void enqueueAppleRevocation(ConventionReply reply) =>
      _appleReplies.add(reply);

  /// Queues [reply] for the next selection read.
  void enqueueSelection(ConventionReply reply) => _selections.add(reply);

  /// Queues [reply] for the next conventions read.
  void enqueueConventions(ConventionReply reply) => _conventions.add(reply);

  /// Queues [reply] for the next enrollments read.
  void enqueueEnrollments(ConventionReply reply) => _enrollments.add(reply);

  /// Queues [reply] for the next convention write.
  void enqueueWrite(ConventionReply reply) => _writes.add(reply);

  /// Answers held convention request [index] with [reply].
  void releaseConvention(int index, ConventionReply reply) =>
      _heldConventions[index].complete(_replyWith(reply.status, reply.body));

  /// Queues [status] for the next `GET /api/me/`.
  void enqueue(int status) => _queue.add(status);

  /// Queues [reply] for the next `/api/profile/` request.
  void enqueueProfile(ProfileReply reply) => _profiles.add(reply);

  /// Answers held `GET /api/me/` request [index] with [status].
  void release(int index, int status) => _held[index].complete(_reply(status));

  /// Answers held `/api/profile/` request [index] with [reply].
  void releaseProfile(int index, ProfileReply reply) =>
      _heldProfiles[index].complete(_replyWith(reply.status, reply.body));

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    if (request.url.path == "/api/feature-flags/") {
      flagReads++;
      if (flags.held) {
        final held = Completer<http.StreamedResponse>();
        _heldFlags.add(held);
        return await held.future;
      }
      return _replyWith(flags.status, flags.body);
    }
    if (_isHomeRead(request)) {
      return await _sendHome(request);
    }
    log.add("${request.method} ${request.url.path}");
    if (request.url.path == "/api/profile/" ||
        request.url.path == "/api/profile/terms/") {
      return await _sendProfile(request);
    }
    if (request.url.path == "/api/profile/avatar/") {
      return await _sendAvatar(request);
    }
    if (request.url.path == "/api/account/apple-revocation/") {
      final body = await request.finalize().bytesToString();
      appleRevocations.add(jsonDecode(body) as Map<String, Object?>);
      final reply = _appleReplies.isNotEmpty
          ? _appleReplies.removeAt(0)
          : const ConventionReply(status: 500);
      if (reply.fails) {
        throw http.ClientException("connection broke", request.url);
      }
      return _replyWith(reply.status, reply.body);
    }
    if (request.url.path == "/api/account/") {
      final reply = _accountReplies.isNotEmpty
          ? _accountReplies.removeAt(0)
          : const ConventionReply(status: 500);
      if (reply.fails) {
        throw http.ClientException("connection broke", request.url);
      }
      return _replyWith(reply.status, reply.body);
    }
    if (request.url.path.startsWith("/api/catches/") ||
        request.url.path == "/api/reports/" ||
        RegExp(r"^/api/conventions/[0-9]+/$").hasMatch(request.url.path)) {
      return await _sendCatch(request);
    }
    if (request.url.path.startsWith("/api/fursuits/") ||
        request.url.path.contains("/fursuit-activations/")) {
      return await _sendSuit(request);
    }
    if (request.url.path.startsWith("/api/conventions/")) {
      return await _sendConvention(request);
    }
    requests++;
    if (_queue.isNotEmpty) {
      return _reply(_queue.removeAt(0));
    }
    final held = Completer<http.StreamedResponse>();
    _held.add(held);
    return await held.future;
  }

  Future<http.StreamedResponse> _sendProfile(http.BaseRequest request) async {
    final bytes = await request.finalize().toBytes();
    if (request.method == "PUT") {
      profilePuts.add(jsonDecode(utf8.decode(bytes)) as Map<String, Object?>);
    } else if (request.method == "PATCH") {
      profilePatches.add(
        jsonDecode(utf8.decode(bytes)) as Map<String, Object?>,
      );
    } else if (request.method == "POST") {
      termsAccepts.add(jsonDecode(utf8.decode(bytes)) as Map<String, Object?>);
    } else {
      profileGets++;
    }
    final reply = _profiles.isNotEmpty
        ? _profiles.removeAt(0)
        : ProfileReply.complete;
    if (reply.fails) {
      throw http.ClientException("connection broke", request.url);
    }
    if (!reply.held) {
      return _replyWith(reply.status, reply.body);
    }
    final held = Completer<http.StreamedResponse>();
    _heldProfiles.add(held);
    if (request case http.Abortable(:final abortTrigger?)) {
      unawaited(abortTrigger.then((_) => profileAborts++));
    }
    return await held.future;
  }

  Future<http.StreamedResponse> _sendAvatar(http.BaseRequest request) async {
    final bytes = await request.finalize().toBytes();
    avatarRequests.add((
      request: "${request.method} ${request.url.path}",
      body: bytes,
    ));
    final reply = _avatarReplies.isNotEmpty
        ? _avatarReplies.removeAt(0)
        : const ConventionReply(status: 500);
    if (reply.fails) {
      throw http.ClientException("connection broke", request.url);
    }
    if (!reply.held) {
      return _replyWith(reply.status, reply.body);
    }
    final held = Completer<http.StreamedResponse>();
    _heldAvatars.add(held);
    if (request case http.Abortable(:final abortTrigger?)) {
      unawaited(abortTrigger.then((_) => avatarAborts++));
    }
    return await held.future;
  }

  Future<http.StreamedResponse> _sendConvention(
    http.BaseRequest request,
  ) async {
    final bytes = await request.finalize().toBytes();
    final path = request.url.path;
    final ConventionReply reply;
    if (request.method == "GET") {
      final (queue, fallback) = switch (path) {
        "/api/conventions/" => (_conventions, ConventionReply.list(const [])),
        "/api/conventions/enrollments/" => (
          _enrollments,
          ConventionReply.list(const []),
        ),
        _ => (_selections, ConventionReply.selection(enrollmentJson())),
      };
      reply = queue.isNotEmpty ? queue.removeAt(0) : fallback;
    } else {
      conventionWrites.add((
        request: "${request.method} $path",
        body: jsonDecode(utf8.decode(bytes)) as Map<String, Object?>,
      ));
      reply = _writes.isNotEmpty
          ? _writes.removeAt(0)
          : ConventionReply(status: 201, body: enrollmentJson());
    }
    if (reply.fails) {
      throw http.ClientException("connection broke", request.url);
    }
    if (!reply.held) {
      return _replyWith(reply.status, reply.body);
    }
    final held = Completer<http.StreamedResponse>();
    _heldConventions.add(held);
    if (request case http.Abortable(:final abortTrigger?)) {
      unawaited(abortTrigger.then((_) => conventionAborts++));
    }
    return await held.future;
  }

  Future<http.StreamedResponse> _sendSuit(http.BaseRequest request) async {
    final bytes = await request.finalize().toBytes();
    final key = "${request.method} ${request.url.path}";
    suitRequests.add((request: key, body: latin1.decode(bytes)));
    final queue = _suitReplies[key];
    final reply = queue != null && queue.isNotEmpty
        ? queue.removeAt(0)
        : request.method == "GET" && request.url.path.endsWith("s/")
        ? ConventionReply.list(const [])
        : const ConventionReply(status: 500);
    if (reply.fails) {
      throw http.ClientException("connection broke", request.url);
    }
    if (!reply.held) {
      return _replyWith(reply.status, reply.body);
    }
    final held = Completer<http.StreamedResponse>();
    _heldSuits.add(held);
    return await held.future;
  }

  Future<http.StreamedResponse> _sendCatch(http.BaseRequest request) async {
    final bytes = await request.finalize().toBytes();
    final path = request.url.path;
    final key = "${request.method} $path";
    final query = request.url.query;
    catchRequests.add((
      request: query.isEmpty ? key : "$key?$query",
      body: utf8.decode(bytes),
    ));
    final queue = _catchReplies[key];
    final ConventionReply reply;
    if (queue != null && queue.isNotEmpty) {
      reply = queue.removeAt(0);
    } else if (key == "GET /api/catches/requests/" ||
        key == "GET /api/catches/incoming-requests/") {
      reply = const ConventionReply(body: '{"results": []}');
    } else if (key == "GET /api/catches/incoming-requests/summary/") {
      reply = const ConventionReply(
        body: '{"pending_count": 0, "fursuits": []}',
      );
    } else if (key == "GET /api/catches/") {
      reply = const ConventionReply(
        body:
            '{"catch_count": 0, "next": null, "previous": null, '
            '"results": []}',
      );
    } else if (path.startsWith("/api/conventions/")) {
      reply = const ConventionReply(status: 404, body: '{"detail": "x"}');
    } else {
      reply = const ConventionReply(status: 500);
    }
    if (reply.fails) {
      throw http.ClientException("connection broke", request.url);
    }
    if (!reply.held) {
      return _replyWith(reply.status, reply.body, reply.headers);
    }
    final held = Completer<http.StreamedResponse>();
    _heldCatches.add(held);
    return await held.future;
  }

  static http.StreamedResponse _reply(int status) =>
      _replyWith(status, status == 200 ? '{"id": 42}' : "{}");

  static http.StreamedResponse _replyWith(
    int status,
    String body, [
    Map<String, String> headers = const {},
  ]) => http.StreamedResponse(
    Stream.value(utf8.encode(body)),
    status,
    headers: {"content-type": "application/json", ...headers},
  );
}

/// The running app over [session] and [network], with its container.
final class AppHarness {
  /// Creates the harness.
  const new(this.tester, this.container, this.session, this.network);

  final WidgetTester tester;
  final ProviderContainer container;
  final FakeAuthSession session;
  final ScriptedNetwork network;

  /// The router's current path.
  String get path => container
      .read(routerProvider)
      .routerDelegate
      .currentConfiguration
      .uri
      .path;

  /// Lets async work finish, the loading delay pass, and page transitions
  /// end. Loading spinners never settle, so it pumps fixed times.
  Future<void> settle() async {
    for (var i = 0; i < 3; i++) {
      await tester.pump();
    }
    await tester.pump(loadingIndicatorDelay);
    await tester.pump(const Duration(seconds: 1));
  }

  /// Scrolls the widget with [key] into view, taps it, and settles. The
  /// bottom navigation bar can cover a control low on a small test screen.
  Future<void> tap(String key) async {
    final target = find.byKey(Key(key));
    await tester.ensureVisible(target);
    await tester.pump();
    await tester.tap(target);
    await settle();
  }

  /// Sends the catch of the scan preview: a full slide of the button, or a tap
  /// where large text shows the plain button (#577).
  Future<void> sendCatch() async {
    final slide = find.byKey(const Key("scan-slide"));
    if (slide.evaluate().isEmpty) {
      await tap("scan-confirm");
      return;
    }
    await tester.drag(slide, const Offset(0, -96));
    await settle();
  }
}

/// Pumps the whole app with only the network and the native session faked.
Future<AppHarness> pumpApp(
  WidgetTester tester, {
  required FakeAuthSession session,
  ScriptedNetwork? network,
  PhotoSource? photoSource,
  PhotoCropper? photoCropper,
  TagShare? tagShare,
  FakeQrScanners? scanners,
  FakeCameraPermission? camera,
  LinkOpener? linkOpener,
  String? reportCode,
}) async {
  final net = network ?? ScriptedNetwork();
  final transport = createTestTransport(net, tokenProvider: session);
  final container = ProviderContainer(
    overrides: [
      authSessionProvider.overrideWithValue(session),
      currentUserRepositoryProvider.overrideWithValue(
        CurrentUserRepository(transport),
      ),
      playerProfileRepositoryProvider.overrideWithValue(
        PlayerProfileRepository(transport),
      ),
      conventionRepositoryProvider.overrideWithValue(
        ConventionRepository(transport),
      ),
      fursuitRepositoryProvider.overrideWithValue(FursuitRepository(transport)),
      catchRepositoryProvider.overrideWithValue(CatchRepository(transport)),
      reportRepositoryProvider.overrideWithValue(ReportRepository(transport)),
      featureFlagsRepositoryProvider.overrideWithValue(
        FeatureFlagsRepository(transport),
      ),
      accountDeletionRepositoryProvider.overrideWithValue(
        AccountDeletionRepository(transport),
      ),
      // The camera and its permission are faked in every app test.
      qrScannerFactoryProvider.overrideWithValue(
        (scanners ?? FakeQrScanners()).create,
      ),
      cameraPermissionProvider.overrideWithValue(
        camera ?? FakeCameraPermission(),
      ),
      if (photoSource != null)
        photoSourceProvider.overrideWithValue(photoSource),
      // Flow tests bypass the real crop screen unless they inject their own
      // cropper; photo_crop_screen_test exercises InAppPhotoCropper directly.
      photoCropperProvider.overrideWithValue(
        photoCropper ?? FakePhotoCropper(),
      ),
      // The share sheet and its files are faked in every app test.
      tagShareProvider.overrideWithValue(tagShare ?? FakeTagShare()),
      // The system browser is faked in every app test (#562).
      appConfigProvider.overrideWithValue(testAppConfig),
      linkOpenerProvider.overrideWithValue(linkOpener ?? FakeLinkOpener()),
    ],
  );
  addTearDown(container.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: ReportCodeScope(code: reportCode, child: const TailTagApp()),
    ),
  );
  final harness = AppHarness(tester, container, session, net);
  await harness.settle();
  return harness;
}

/// Answers the engine's platform-view calls, so a native view such as the
/// Apple button can be created in a widget test. The engine is the real
/// boundary here, so a fake is the only way to run it in a test.
void fakePlatformViews() {
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        ..setMockMethodCallHandler(
          SystemChannels.platform_views,
          (call) async => null,
        );
  addTearDown(
    () =>
        messenger.setMockMethodCallHandler(SystemChannels.platform_views, null),
  );
}

/// The device photo picker, faked at the plugin boundary. Each pick returns
/// the next queued result: a [PickedPhoto], null for a cancel, or an
/// exception to throw.
final class FakePhotoSource implements PhotoSource {
  /// The queued results, in order.
  final List<Object?> results = [];

  /// The origin of each pick, in order.
  final List<PhotoOrigin> calls = [];

  @override
  Future<PickedPhoto?> pick(PhotoOrigin origin) async {
    calls.add(origin);
    final result = results.isEmpty ? null : results.removeAt(0);
    if (result is Exception) {
      throw result;
    }
    return result as PickedPhoto?;
  }
}

/// The in-app photo cropper, faked at the cropper seam for flow tests (#569).
///
/// Each call records the picked photo and requested [PhotoCropShape] and
/// returns the next queued [PhotoCropOutcome], passing the picked photo
/// through unchanged when [outcomes] is empty.
final class FakePhotoCropper implements PhotoCropper {
  /// The queued outcomes, in order.
  final List<PhotoCropOutcome> outcomes = [];

  /// The recorded crop calls, in order.
  final List<({PickedPhoto photo, PhotoCropShape shape})> calls = [];

  @override
  Future<PhotoCropOutcome> crop(
    BuildContext context,
    PickedPhoto photo, {
    required PhotoCropShape shape,
  }) async {
    calls.add((photo: photo, shape: shape));
    if (outcomes.isEmpty) {
      return PhotoCropped(photo);
    }
    return outcomes.removeAt(0);
  }
}

/// The configuration of every app test. Its API host names the privacy
/// policy URL.
final AppConfig testAppConfig = AppConfig.parse({
  apiBaseUrlKey: "https://api.tailtag.test",
  clerkPublishableKeyKey: "pk_test_abc123",
});

/// The system browser, faked at the plugin boundary. It records each URL and
/// answers with [opens].
final class FakeLinkOpener implements LinkOpener {
  /// Each URL that the app asked to open, in order.
  final List<Uri> opened = [];

  /// Whether the browser opens.
  bool opens = true;

  @override
  Future<bool> open(Uri url) async {
    opened.add(url);
    return opens;
  }
}

/// The share sheet, faked at the plugin boundary. It records the file facts
/// of each image it receives, and each cleanup. It keeps no image bytes, so
/// no QR image outlives the test.
final class FakeTagShare implements TagShare {
  /// Each share: the file name, the pixel size, and the MIME type.
  final List<({String fileName, int width, int height, String mimeType})>
  shares = [];

  /// The number of cleanups.
  int clears = 0;

  /// The error that the next share throws, or null.
  Exception? failNext;

  @override
  Future<void> share(
    TagImage image, {
    Rect? origin,
    bool Function()? isCurrent,
  }) async {
    final error = failNext;
    failNext = null;
    if (error != null) {
      throw error;
    }
    shares.add((
      fileName: image.fileName,
      width: image.width,
      height: image.height,
      mimeType: image.mimeType,
    ));
  }

  @override
  Future<void> clear() async => clears++;
}

/// The camera sessions of the scanner, faked at the plugin boundary. A test
/// reads a code with [read].
final class FakeQrScanners {
  /// Every session made so far, oldest first.
  final List<FakeQrScanner> sessions = [];

  /// Makes a session.
  QrScanner create() {
    final session = FakeQrScanner();
    sessions.add(session);
    return session;
  }

  /// The newest session whose view shows.
  FakeQrScanner get live => sessions.lastWhere((session) => session.shown);

  /// Reads [raw] through the newest shown session.
  void read(String raw) => live.read(raw);
}

/// One fake camera session. Its view is an empty box.
final class FakeQrScanner implements QrScanner {
  ValueChanged<String>? _onCode;
  VoidCallback? _onError;

  /// Whether the view was built.
  bool shown = false;

  /// Whether the session was freed.
  bool disposed = false;

  /// The number of flashlight toggles.
  int torchToggles = 0;

  /// Reports [raw] as a read QR code.
  void read(String raw) => _onCode?.call(raw);

  /// Reports a camera or reader failure.
  void fail() => _onError?.call();

  @override
  Widget buildView({
    required ValueChanged<String> onCode,
    required VoidCallback onError,
  }) {
    shown = true;
    _onCode = onCode;
    _onError = onError;
    return const SizedBox.expand(key: Key("fake-camera"));
  }

  /// The number of camera stops.
  int stops = 0;

  /// The number of camera starts after a stop.
  int starts = 0;

  @override
  Future<void> toggleTorch() async => torchToggles++;

  @override
  Future<void> stop() async => stops++;

  @override
  Future<void> start() async => starts++;

  @override
  Future<void> dispose() async => disposed = true;
}

/// The camera permission, faked at the plugin boundary.
final class FakeCameraPermission implements CameraPermission {
  /// Creates a permission with the [access] that a status read returns.
  new({this.access = CameraAccess.granted});

  /// What a status read returns.
  CameraAccess access;

  /// What the system prompt returns.
  CameraAccess promptAnswer = CameraAccess.granted;

  /// The number of system prompts.
  int prompts = 0;

  /// The number of times Settings opened.
  int settingsOpened = 0;

  @override
  Future<CameraAccess> status() async => access;

  @override
  Future<CameraAccess> request() async {
    prompts++;
    return access = promptAnswer;
  }

  @override
  Future<void> openSettings() async => settingsOpened++;
}

/// Checks that [control] is at least `size.minTarget` high and that each of
/// [texts] draws fully inside it. At a large text scale, a control that
/// clips its text fails here even when the guideline checks pass.
void expectHoldsText(WidgetTester tester, Finder control, List<Finder> texts) {
  final box = tester.getRect(control);
  expect(box.height, greaterThanOrEqualTo(TokenSize.minTarget));
  for (final text in texts) {
    final rect = tester.getRect(text);
    expect(
      rect.top >= box.top - 0.5 && rect.bottom <= box.bottom + 0.5,
      isTrue,
      reason: "$text draws outside $control",
    );
  }
}
