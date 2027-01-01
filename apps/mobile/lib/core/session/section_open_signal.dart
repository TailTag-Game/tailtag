import "package:flutter_riverpod/flutter_riverpod.dart";
import "package:flutter_riverpod/misc.dart";

/// Home-shell sections that stay mounted and read again when opened again
/// (#511 AC25, AC29; #572).
enum OpenSection {
  /// The Home section (#637 G9).
  home,

  /// The Catches section.
  catches,

  /// The Requests section (whichever tab is currently mounted).
  requests,

  /// The Requests section, opened from another section with the bar. It fires
  /// together with [requests].
  requestsReturned,

  /// The Requests Received tab, opened directly from Home.
  requestsReceived,
}

/// Counts each explicit reopen of one [OpenSection].
///
/// A mounted screen listens to its signal and refreshes when visible. An
/// unmounted screen misses the signal and reads once in `initState` instead,
/// so remounting never sends two reads (#572).
final class SectionOpenSignal extends Notifier<int> {
  /// Creates the signal for [section].
  new(this.section);

  /// The section this signal belongs to.
  final OpenSection section;

  @override
  int build() => 0;

  /// Reports one reopen of [section].
  void fire() => state++;
}

/// The reopen signal for each [OpenSection].
final NotifierProviderFamily<SectionOpenSignal, int, OpenSection>
sectionOpenSignalProvider =
    NotifierProvider.family<SectionOpenSignal, int, OpenSection>(
      SectionOpenSignal.new,
    );
