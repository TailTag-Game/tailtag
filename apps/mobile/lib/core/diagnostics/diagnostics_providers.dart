import "package:flutter_riverpod/flutter_riverpod.dart";
import "package:tailtag_mobile/core/diagnostics/diagnostics_reporter.dart";

/// The diagnostics of this launch. Off by default; `runTailTagApp` overrides
/// it with a `DiagnosticsReporter` only in a release build with a DSN.
final diagnosticsProvider = Provider<Diagnostics>(
  (ref) => const NoDiagnostics(),
);
