import "dart:math";

import "package:flutter/widgets.dart";

/// Crockford base32: digits and capital letters without I, L, O, and U, so
/// that a player can read a code aloud without mixing up 0 and O or 1 and I.
const String _alphabet = "0123456789ABCDEFGHJKMNPQRSTVWXYZ";

/// The shape of a report code, as the diagnostics filter checks it.
final RegExp reportCodePattern = RegExp(
  r"^[0-9A-HJKMNP-TV-Z]{4}-[0-9A-HJKMNP-TV-Z]{4}$",
);

/// Makes the report code for one launch, as `XXXX-XXXX` (#581).
///
/// The code identifies one launch and nothing else. The app keeps it in
/// memory only and never writes it to its own storage.
String generateReportCode(Random random) {
  final buffer = StringBuffer();
  for (var index = 0; index < 8; index++) {
    if (index == 4) {
      buffer.write("-");
    }
    buffer.write(_alphabet[random.nextInt(_alphabet.length)]);
  }
  return buffer.toString();
}

/// Makes the report code of this launch available to the widgets that show
/// it. The code is null when diagnostics are off, so nothing shows.
class ReportCodeScope extends InheritedWidget {
  /// Provides [code] to [child].
  const new({required this.code, required super.child, super.key});

  /// The report code of this launch, or null when diagnostics are off.
  final String? code;

  /// The nearest report code, or null when there is none.
  static String? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ReportCodeScope>()?.code;

  @override
  bool updateShouldNotify(ReportCodeScope oldWidget) => code != oldWidget.code;
}

/// User-facing report code text.
abstract final class ReportCodeStrings {
  /// The label before the code.
  static String line(String code) => "Report code: $code";

  /// The account menu item that sends a test error, in local release builds
  /// made with the test define only.
  static const sendTestError = "Send test error";
}
