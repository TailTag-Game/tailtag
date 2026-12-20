import "package:flutter/services.dart";
import "package:flutter_test/flutter_test.dart";
import "package:tailtag_mobile/core/ui/code_point_limit.dart";

void main() {
  group("CodePointLimitFormatter", () {
    const formatter = CodePointLimitFormatter(5);

    test("keeps text within the Unicode code-point limit unchanged", () {
      const value = TextEditingValue(
        text: "🦊🐾hi!",
        selection: TextSelection.collapsed(offset: 7),
      );
      expect(formatter.formatEditUpdate(TextEditingValue.empty, value), value);
    });

    test("truncates pasted text by Unicode code points, not UTF-16 units", () {
      const value = TextEditingValue(
        text: "🦊🐾abcde",
        selection: TextSelection.collapsed(offset: 9),
      );
      final formatted = formatter.formatEditUpdate(
        TextEditingValue.empty,
        value,
      );
      expect(formatted.text, "🦊🐾abc");
      expect(formatted.text.runes.length, 5);
      expect(formatted.selection, const TextSelection.collapsed(offset: 7));
    });

    test("waits for active IME composition to finish before truncating", () {
      const composing = TextEditingValue(
        text: "abcdにほんご",
        selection: TextSelection.collapsed(offset: 8),
        composing: TextRange(start: 4, end: 8),
      );
      expect(
        formatter.formatEditUpdate(TextEditingValue.empty, composing),
        composing,
      );

      const committed = TextEditingValue(
        text: "abcdにほんご",
        selection: TextSelection.collapsed(offset: 8),
      );
      final formatted = formatter.formatEditUpdate(composing, committed);
      expect(formatted.text, "abcdに");
      expect(formatted.text.runes.length, 5);
    });
  });
}
