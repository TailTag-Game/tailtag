import "package:flutter_test/flutter_test.dart";
import "package:tailtag_mobile/core/conventions/convention.dart";
import "package:tailtag_mobile/core/conventions/convention_day.dart";

/// A convention from Nov 5 to Nov 8, 2026, in a zone that is [offset] from
/// UTC. The deadline is the start of the third local day after the end.
Convention _convention({
  Duration offset = const Duration(hours: -5),
  ConventionStatus status = ConventionStatus.active,
  bool zone = true,
  int lastDay = 8,
  Duration deadlineShift = Duration.zero,
}) => Convention(
  id: 1,
  name: "Test Con",
  status: status,
  startDate: DateTime(2026, 11, 5),
  endDate: DateTime(2026, 11, lastDay),
  timeZone: zone ? "Some/Zone" : null,
  reviewDeadlineAt: zone
      ? DateTime.utc(2026, 11, lastDay + 3).subtract(offset).add(deadlineShift)
      : null,
  reviewDeadlineLocalDate: zone ? DateTime(2026, 11, lastDay + 3) : null,
);

void main() {
  // Local midnight at UTC-5 is 05:00 UTC.
  final days = <({String label, DateTime now, ConventionDay? day})>[
    (
      label: "the last second before the first day",
      now: DateTime.utc(2026, 11, 5, 4, 59, 59),
      day: null,
    ),
    (
      label: "the start of the first day",
      now: DateTime.utc(2026, 11, 5, 5),
      day: (number: 1, total: 4),
    ),
    (
      label: "the second day",
      now: DateTime.utc(2026, 11, 6, 20),
      day: (number: 2, total: 4),
    ),
    (
      label: "the last second of the last day",
      now: DateTime.utc(2026, 11, 9, 4, 59, 59),
      day: (number: 4, total: 4),
    ),
    (
      label: "the start of the day after",
      now: DateTime.utc(2026, 11, 9, 5),
      day: null,
    ),
  ];
  for (final c in days) {
    test("the day at ${c.label} is ${c.day}", () {
      expect(conventionDayAt(_convention(), c.now), c.day);
      // The clock of the phone can be in any zone. The instant decides.
      expect(conventionDayAt(_convention(), c.now.toLocal()), c.day);
    });
  }

  test("the zone of the convention decides the day", () {
    final now = DateTime.utc(2026, 11, 6, 11);
    int? dayAt(Duration offset) =>
        conventionDayAt(_convention(offset: offset), now)?.number;

    expect(dayAt(const Duration(hours: 13)), 3);
    expect(dayAt(const Duration(hours: 5, minutes: 45)), 2);
    expect(dayAt(const Duration(hours: -12)), 1);
  });

  test("a convention of one day is day 1 of 1", () {
    final day = conventionDayAt(
      _convention(lastDay: 5),
      DateTime.utc(2026, 11, 5, 12),
    );

    expect(day, (number: 1, total: 1));
  });

  test("no day shows without a zone, without an active status, or with a "
      "deadline that starts no local day", () {
    final now = DateTime.utc(2026, 11, 6, 12);
    final hidden = [
      _convention(zone: false),
      for (final status in ConventionStatus.values)
        if (status != ConventionStatus.active) _convention(status: status),
      _convention(deadlineShift: const Duration(minutes: 7)),
      _convention(deadlineShift: const Duration(hours: 20)),
    ];
    for (final convention in hidden) {
      expect(conventionDayAt(convention, now), isNull);
      expect(nextConventionDayChange(convention, now), isNull);
    }
  });

  test("the next change is the next local midnight, up to the end of the last "
      "day", () {
    DateTime? next(DateTime now) => nextConventionDayChange(_convention(), now);

    expect(next(DateTime.utc(2026, 11, 4, 12)), DateTime.utc(2026, 11, 5, 5));
    expect(next(DateTime.utc(2026, 11, 6, 5)), DateTime.utc(2026, 11, 7, 5));
    expect(next(DateTime.utc(2026, 11, 9, 4)), DateTime.utc(2026, 11, 9, 5));
    expect(next(DateTime.utc(2026, 11, 9, 5)), isNull);
  });
}
