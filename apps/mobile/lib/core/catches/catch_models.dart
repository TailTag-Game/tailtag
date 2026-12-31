import "package:flutter/foundation.dart";

/// A scanned value that has the exact printed TailTag format.
///
/// The value is secret to the suit owner. It lives only in memory, and
/// [toString] never shows it, so no log or error report can carry it.
@immutable
final class TagPayload {
  const new _(this.value);

  /// The only format that the V0 scanner accepts:
  /// `https://tailtag.app/t#` and a 43-character URL-safe base64 token.
  static final RegExp _format = RegExp(
    r"^https://tailtag\.app/t#[A-Za-z0-9_-]{43}$",
  );

  /// [raw] as a payload, or null when it is not a TailTag. A value that
  /// fails the check never goes to the server.
  static TagPayload? parse(String raw) =>
      _format.hasMatch(raw) ? TagPayload._(raw) : null;

  /// The scanned string, sent to the server as is.
  final String value;

  @override
  bool operator ==(Object other) => other is TagPayload && other.value == value;

  @override
  int get hashCode => value.hashCode;

  @override
  String toString() => "TagPayload(<redacted>)";
}

/// A suit as a catch read shows it.
///
/// The server hides the name, bio, and photo of a suit that is no longer
/// available, so [name], [bio], and [photoUrl] are null then (#567, #574). A
/// scanned suit and the owner's own suit are always available.
@immutable
final class CatchFursuit {
  /// Creates a suit summary.
  const new({
    required this.id,
    required this.name,
    required this.photoUrl,
    this.bio,
    this.available = true,
  });

  /// The server ID.
  final int id;

  /// The suit name, or null when the suit is not [available].
  final String? name;

  /// The suit bio on preview and catch history, or null when unavailable or
  /// omitted by the endpoint.
  final String? bio;

  /// The signed photo URL, or null when the suit is not [available].
  final Uri? photoUrl;

  /// Whether the server still shows the suit.
  final bool available;
}

/// The suit that a scanned tag resolves to at the player's convention.
@immutable
final class CatchPreview {
  /// Creates a preview.
  const new({required this.fursuit, required this.conventionId});

  /// The suit.
  final CatchFursuit fursuit;

  /// The convention that the server resolved the tag against.
  final int conventionId;
}

/// The state of a request, as the player sees it.
enum CatchRequestState {
  /// The owner has not decided.
  pending,

  /// A catch exists for this request.
  approved,

  /// The owner declined.
  declined,

  /// The player withdrew it, or left the convention.
  withdrawn,

  /// It ended for a reason that the player does not see.
  unavailable,
}

/// What a sent and a received request share.
abstract interface class CatchRequestFacts {
  /// The convention of the request.
  int get conventionId;

  /// The current state.
  CatchRequestState get state;

  /// When the convention's review window closes.
  DateTime get reviewDeadlineAt;
}

/// Whether a request waits for the owner.
extension CatchRequestWaits on CatchRequestFacts {
  /// Whether the owner can still approve or decline the request.
  bool get isPending => state == CatchRequestState.pending;
}

/// One of the player's own catch requests.
@immutable
final class PlayerCatchRequest implements CatchRequestFacts {
  /// Creates a request.
  const new({
    required this.id,
    required this.fursuit,
    required this.conventionId,
    required this.state,
    required this.requestedAt,
    required this.reviewDeadlineAt,
  });

  /// The server ID.
  final int id;

  /// The suit.
  final CatchFursuit fursuit;

  /// The convention of the request.
  @override
  final int conventionId;

  /// The current state.
  @override
  final CatchRequestState state;

  /// The server time of the submission.
  final DateTime requestedAt;

  /// When the convention's review window closes.
  @override
  final DateTime reviewDeadlineAt;

  /// A copy with [state].
  PlayerCatchRequest withState(CatchRequestState state) => PlayerCatchRequest(
    id: id,
    fursuit: fursuit,
    conventionId: conventionId,
    state: state,
    requestedAt: requestedAt,
    reviewDeadlineAt: reviewDeadlineAt,
  );
}

/// The player who sent a request on one of the owner's suits.
///
/// The server hides the names of a player who is no longer available, so
/// [displayName] and [handle] are null then (#567).
@immutable
final class RequestPlayer {
  /// Creates a player.
  const new({
    required this.displayName,
    required this.handle,
    this.available = true,
  });

  /// The display name, or null when the player is not [available].
  final String? displayName;

  /// The unique handle, without "@", or null when the player is not
  /// [available].
  final String? handle;

  /// Whether the server still shows the player.
  final bool available;
}

/// One request on one of the owner's suits (#512).
@immutable
final class OwnerCatchRequest implements CatchRequestFacts {
  /// Creates a request.
  const new({
    required this.id,
    required this.fursuit,
    required this.conventionId,
    required this.player,
    required this.state,
    required this.requestedAt,
    required this.undoAvailableUntil,
    required this.priorDeclineCount,
    required this.playerBlocked,
    required this.approvalPaused,
    required this.reviewDeadlineAt,
  });

  /// The server ID.
  final int id;

  /// The suit.
  final CatchFursuit fursuit;

  /// The convention of the request.
  @override
  final int conventionId;

  /// The player who sent it.
  final RequestPlayer player;

  /// The current state.
  @override
  final CatchRequestState state;

  /// The server time of the submission.
  final DateTime requestedAt;

  /// The server's undo limit for an ordinary decline. The app never times
  /// undo with it, because the device clock can be wrong (#512 G4).
  final DateTime? undoAvailableUntil;

  /// The counted declines on earlier requests of the same player, suit,
  /// and convention.
  final int priorDeclineCount;

  /// Whether the player is blocked for this suit and convention.
  final bool playerBlocked;

  /// Whether the server refuses approval for now.
  final bool approvalPaused;

  /// When the convention's review window closes.
  @override
  final DateTime reviewDeadlineAt;

  /// The key of the player, suit, and convention. Handles are unique. A
  /// player that is not available has no handle, so the request stands for
  /// itself.
  ({String handle, int fursuitId, int conventionId}) get trio => (
    handle: player.handle ?? "request:$id",
    fursuitId: fursuit.id,
    conventionId: conventionId,
  );
}

/// The pending requests on the owner's suits in every open review window.
@immutable
final class PendingSummary {
  /// Creates a summary.
  const new({required this.pendingCount, required this.byFursuit});

  /// All pending requests, including paused ones.
  final int pendingCount;

  /// The pending count of each suit. A suit with none is left out.
  final Map<int, int> byFursuit;

  /// The pending count of suit [fursuitId].
  int forFursuit(int fursuitId) => byFursuit[fursuitId] ?? 0;
}

/// What a submission did.
enum CatchSubmitOutcome {
  /// A new request waits for the owner.
  pending,

  /// Automatic approval made a catch.
  approved,

  /// A request for this suit already waits.
  alreadyPending,

  /// The player already caught this suit at this convention.
  alreadyCaught,
}

/// The server answer to a submission.
@immutable
final class CatchSubmission {
  /// Creates an answer.
  const new({required this.outcome, this.request, this.catchConventionId});

  /// What the submission did.
  final CatchSubmitOutcome outcome;

  /// The request, when the answer carries one.
  final PlayerCatchRequest? request;

  /// The convention of the catch, when the answer carries one. An
  /// `already_caught` answer has a catch and no request.
  final int? catchConventionId;

  /// The convention that the server used for this submission, or null when
  /// the answer names none.
  int? get conventionId => request?.conventionId ?? catchConventionId;
}

/// One completed catch in the private collection.
@immutable
final class CaughtFursuit {
  /// Creates a catch.
  const new({
    required this.id,
    required this.fursuit,
    required this.conventionId,
    required this.conventionName,
    required this.caughtAt,
  });

  /// The server ID.
  final int id;

  /// The suit.
  final CatchFursuit fursuit;

  /// The convention of the catch.
  final int conventionId;

  /// The convention name.
  final String conventionName;

  /// The server time of the request that made the catch.
  final DateTime caughtAt;
}

/// One page of the collection.
@immutable
final class CatchHistoryPage {
  /// Creates a page.
  const new({
    required this.items,
    required this.hasNext,
    required this.catchCount,
  });

  /// The catches, newest first.
  final List<CaughtFursuit> items;

  /// Whether a later page exists.
  final bool hasNext;

  /// The number of catches on all pages.
  final int catchCount;
}
