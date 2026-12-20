import "package:flutter/services.dart";

/// Keeps text within [limit] Unicode code points, the unit that the server
/// counts. A longer paste is cut at the limit.
final class CodePointLimitFormatter extends TextInputFormatter {
  /// Creates a formatter capped at [limit] Unicode code points.
  const new(this.limit);

  /// The maximum number of Unicode code points allowed.
  final int limit;

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    if (newValue.composing.isValid && !newValue.composing.isCollapsed) {
      return newValue;
    }
    final runes = newValue.text.runes;
    if (runes.length <= limit) {
      return newValue;
    }
    final text = String.fromCharCodes(runes.take(limit));
    return TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }
}
