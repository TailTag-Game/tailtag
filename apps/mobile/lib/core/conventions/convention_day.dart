import "package:tailtag_mobile/core/conventions/convention.dart";

/// The current day of a convention, for example day 2 of 4. The first day has
/// number 1.
typedef ConventionDay = ({int number, int total});

/// The day of [convention] at [now], or null when no day shows (#637 G10).
///
/// A day shows only while the convention is active, from its first day to its
/// last day in its own time zone.
ConventionDay? conventionDayAt(Convention convention, DateTime now) {
  final offset = _utcOffset(convention);
  if (offset == null || !convention.isOpen) {
    return null;
  }
  final today = _localDay(now, offset);
  final first = _calendarDay(convention.startDate);
  final last = _calendarDay(convention.endDate);
  if (today.isBefore(first) || today.isAfter(last)) {
    return null;
  }
  return (
    number: today.difference(first).inDays + 1,
    total: last.difference(first).inDays + 1,
  );
}

/// The next instant after [now] at which [conventionDayAt] can change: the
/// next midnight in the time zone of [convention]. It is null when no later
/// day can show.
DateTime? nextConventionDayChange(Convention convention, DateTime now) {
  final offset = _utcOffset(convention);
  if (offset == null || !convention.isOpen) {
    return null;
  }
  final today = _localDay(now, offset);
  if (today.isAfter(_calendarDay(convention.endDate))) {
    return null;
  }
  return today.add(const Duration(days: 1)).subtract(offset);
}

/// The UTC offset of the time zone of [convention], or null without one.
///
/// Dart has no time zone data. The server gives the review deadline as an
/// instant and as the local day that starts at that instant, so their
/// difference is the offset (#511 G8, #637 G2). If the clocks change between
/// now and the deadline, the day changes one hour early or late.
Duration? _utcOffset(Convention convention) {
  final deadline = convention.reviewDeadlineAt;
  final localDay = convention.reviewDeadlineLocalDate;
  if (convention.timeZone == null || deadline == null || localDay == null) {
    return null;
  }
  final offset = _calendarDay(localDay).difference(deadline.toUtc());
  // A deadline that does not start a local day gives no real offset. A wrong
  // day is worse than no day.
  final real =
      offset >= const Duration(hours: -12) &&
      offset <= const Duration(hours: 14) &&
      offset.inMicroseconds % const Duration(minutes: 15).inMicroseconds == 0;
  return real ? offset : null;
}

/// The calendar day of [now] at [offset], as midnight UTC.
DateTime _localDay(DateTime now, Duration offset) =>
    _calendarDay(now.toUtc().add(offset));

/// [date] without its time and zone, so that days count without clock changes.
DateTime _calendarDay(DateTime date) =>
    DateTime.utc(date.year, date.month, date.day);
