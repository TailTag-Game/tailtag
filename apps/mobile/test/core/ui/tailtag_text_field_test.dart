import "package:flutter_test/flutter_test.dart";
import "package:material_ui/material_ui.dart";
import "package:tailtag_mobile/core/ui/tokens.dart";
import "package:tailtag_mobile/core/ui/widgets/tailtag_text_field.dart";

import "support/ui_test_app.dart";

Color? _labelColor(WidgetTester tester) =>
    tester.widget<Text>(find.text("Handle")).style?.color;

void main() {
  testWidgets("the label sits above the box, and the screen reader reads it "
      "one time with the value and the helper text", (tester) async {
    final semantics = tester.ensureSemantics();
    final controller = TextEditingController(text: "ember_sky");
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      themed(
        TailTagTextField(
          label: "Handle",
          controller: controller,
          helperText: "Other players find you by it.",
          maxLength: 32,
        ),
      ),
    );

    expect(
      tester.getRect(find.text("Handle")).bottom,
      lessThanOrEqualTo(tester.getRect(find.byType(InputDecorator)).top),
    );
    expect(find.bySemanticsLabel(RegExp("Handle")), findsOneWidget);
    expect(
      tester.getSemantics(find.byType(EditableText)),
      isSemantics(label: "Handle", value: "ember_sky", isTextField: true),
    );
    expect(
      find.bySemanticsLabel("Other players find you by it."),
      findsOneWidget,
    );
    expect(find.bySemanticsLabel("23 characters remaining"), findsOneWidget);
    semantics.dispose();
  });

  testWidgets("in a form, an error colors the label and clears when code "
      "changes the text", (tester) async {
    final form = GlobalKey<FormState>();
    final controller = TextEditingController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      themed(
        Form(
          key: form,
          autovalidateMode: AutovalidateMode.onUserInteraction,
          child: TailTagTextField(
            label: "Handle",
            controller: controller,
            validator: (value) =>
                (value ?? "").isEmpty ? "Enter a handle." : null,
          ),
        ),
      ),
    );
    expect(_labelColor(tester), TokenColors.onSurfaceVariant);

    expect(form.currentState!.validate(), isFalse);
    await tester.pump();
    expect(find.text("Enter a handle."), findsOneWidget);
    expect(_labelColor(tester), TokenColors.error);

    controller.text = "ember_sky";
    await tester.pumpAndSettle();
    expect(find.text("Enter a handle."), findsNothing);
    expect(_labelColor(tester), TokenColors.onSurfaceVariant);
    expect(form.currentState!.validate(), isTrue);
  });

  testWidgets("a form reset brings back the first text, in the box and in the "
      "form", (tester) async {
    final form = GlobalKey<FormState>();
    final controller = TextEditingController(text: "ember_sky");
    addTearDown(controller.dispose);
    String? validated;
    Widget field({String? helperText}) => themed(
      Form(
        key: form,
        child: TailTagTextField(
          label: "Handle",
          controller: controller,
          helperText: helperText,
          validator: (value) {
            validated = value;
            return null;
          },
        ),
      ),
    );
    await tester.pumpWidget(field());

    await tester.enterText(find.byType(TextField), "blaze");
    // A rebuild must not make the new text the first text.
    await tester.pumpWidget(field(helperText: "Other players see it."));
    form.currentState!.reset();
    await tester.pump();

    expect(controller.text, "ember_sky");
    form.currentState!.validate();
    expect(validated, "ember_sky");
  });

  testWidgets("a server error shows, and a disabled field takes no text", (
    tester,
  ) async {
    final controller = TextEditingController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      themed(
        TailTagTextField(
          label: "Handle",
          controller: controller,
          errorText: "This handle is taken.",
        ),
      ),
    );
    expect(find.text("This handle is taken."), findsOneWidget);

    await tester.pumpWidget(
      themed(
        TailTagTextField(
          label: "Handle",
          controller: controller,
          enabled: false,
        ),
      ),
    );
    expect(find.text("This handle is taken."), findsNothing);
    expect(tester.widget<TextField>(find.byType(TextField)).enabled, isFalse);
  });
}
