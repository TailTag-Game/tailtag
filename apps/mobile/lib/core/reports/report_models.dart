import "package:flutter/foundation.dart";
import "package:tailtag_mobile/core/catches/catch_models.dart";

/// What a report is about.
enum ReportTarget {
  /// A fursuit.
  suit,

  /// A player.
  player,
}

/// Why a player sends a report. Each target accepts only some reasons.
enum ReportReason {
  /// The suit photo is not allowed.
  inappropriatePhoto,

  /// The suit name or the player name is not allowed.
  inappropriateName,

  /// The suit bio is not allowed.
  inappropriateBio,

  /// A player harasses another player.
  harassment,

  /// The suit or the player pretends to be someone else.
  impersonation,

  /// The suit or the player seems to be under 18.
  under18,

  /// Any other reason.
  other;

  /// The reasons that [target] accepts, in display order.
  static List<ReportReason> forTarget(ReportTarget target) => switch (target) {
    ReportTarget.suit => const [
      inappropriatePhoto,
      inappropriateName,
      inappropriateBio,
      impersonation,
      under18,
      other,
    ],
    ReportTarget.player => const [
      inappropriateName,
      harassment,
      impersonation,
      under18,
      other,
    ],
  };
}

/// Where the server finds the target of a report. A report names exactly one.
@immutable
sealed class ReportSource {
  const new();
}

/// A scanned tag. The payload goes only into the request body.
final class ReportTagSource extends ReportSource {
  /// Creates the source.
  const new(this.payload);

  /// The scanned tag.
  final TagPayload payload;
}

/// One of the player's own catch requests, or a request on one of the
/// owner's suits.
final class ReportRequestSource extends ReportSource {
  /// Creates the source.
  const new(this.requestId);

  /// The catch request ID.
  final int requestId;
}

/// One catch in the player's collection.
final class ReportCatchSource extends ReportSource {
  /// Creates the source.
  const new(this.catchId);

  /// The catch ID.
  final int catchId;
}

/// What a player reports, and where the server finds it.
@immutable
final class ReportSubject {
  /// A suit that the player just scanned.
  new suitFromScan(TagPayload payload)
    : target = ReportTarget.suit,
      source = ReportTagSource(payload);

  /// The suit of one of the player's own catch requests.
  new suitFromRequest(int requestId)
    : target = ReportTarget.suit,
      source = ReportRequestSource(requestId);

  /// The suit of one catch in the collection.
  new suitFromCatch(int catchId)
    : target = ReportTarget.suit,
      source = ReportCatchSource(catchId);

  /// The player who sent a request on one of the owner's suits.
  new playerFromRequest(int requestId)
    : target = ReportTarget.player,
      source = ReportRequestSource(requestId);

  /// Whether this is a suit or a player.
  final ReportTarget target;

  /// Where the server finds the target.
  final ReportSource source;
}
