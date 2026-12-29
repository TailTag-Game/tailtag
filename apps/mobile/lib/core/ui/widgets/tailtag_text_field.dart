import "package:flutter/services.dart";
import "package:material_ui/material_ui.dart";
import "package:tailtag_mobile/core/ui/tokens.dart";

/// The TailTag text field: a label above a filled box with a thin edge.
///
/// The Material label sits inside the box or on its edge, and a theme cannot
/// move it out. So this widget draws the label itself, and the theme styles
/// the box. The screen reader reads the label as part of the field.
///
/// Inside a `Form`, it validates and saves like a `TextFormField`.
class TailTagTextField extends FormField<String> {
  /// Creates a text field for [controller].
  new({
    required this.label,
    required this.controller,
    String? helperText,
    String? errorText,
    ValueChanged<String>? onChanged,
    ValueChanged<String>? onSubmitted,
    TapRegionCallback? onTapOutside,
    bool autofocus = false,
    int? maxLength,
    InputCounterWidgetBuilder? buildCounter,
    List<TextInputFormatter>? inputFormatters,
    int? minLines,
    int? maxLines = 1,
    TextInputType? keyboardType,
    TextInputAction? textInputAction,
    TextCapitalization textCapitalization = TextCapitalization.none,
    TextAlign textAlign = TextAlign.start,
    TextStyle? style,
    bool autocorrect = true,
    bool enableSuggestions = true,
    Iterable<String>? autofillHints = const <String>[],
    super.validator,
    super.enabled,
    super.key,
  }) : super(
         initialValue: controller.text,
         forceErrorText: errorText,
         builder: (field) {
           final error = field.errorText;
           return Column(
             mainAxisSize: MainAxisSize.min,
             crossAxisAlignment: CrossAxisAlignment.stretch,
             spacing: TokenSpacing.xs,
             children: [
               _Label(label, enabled: enabled, hasError: error != null),
               // The label joins the semantics node of the field.
               Semantics(
                 label: label,
                 child: TextField(
                   controller: controller,
                   enabled: enabled,
                   decoration: InputDecoration(
                     helperText: helperText,
                     errorText: error,
                   ),
                   onChanged: (value) {
                     field.didChange(value);
                     onChanged?.call(value);
                   },
                   onSubmitted: onSubmitted,
                   onTapOutside: onTapOutside,
                   autofocus: autofocus,
                   maxLength: maxLength,
                   buildCounter: buildCounter,
                   inputFormatters: inputFormatters,
                   minLines: minLines,
                   maxLines: maxLines,
                   keyboardType: keyboardType,
                   textInputAction: textInputAction,
                   textCapitalization: textCapitalization,
                   textAlign: textAlign,
                   style: style,
                   autocorrect: autocorrect,
                   enableSuggestions: enableSuggestions,
                   autofillHints: autofillHints,
                 ),
               ),
             ],
           );
         },
       );

  /// The label. It has at most three words and is always visible.
  final String label;

  /// Holds the text.
  final TextEditingController controller;

  @override
  FormFieldState<String> createState() => _TailTagTextFieldState();
}

/// Keeps the form value equal to the controller text, also when code and not
/// the player changes the text.
class _TailTagTextFieldState extends FormFieldState<String> {
  TextEditingController get _controller =>
      (widget as TailTagTextField).controller;

  /// The text when the field first showed. [FormField.initialValue] follows
  /// the controller on each rebuild, so it cannot serve for a reset.
  late final String _firstText;

  @override
  void initState() {
    super.initState();
    _firstText = _controller.text;
    _controller.addListener(_onControllerChanged);
  }

  @override
  void reset() {
    _controller.text = _firstText;
    super.reset();
    setValue(_firstText);
  }

  @override
  void didUpdateWidget(TailTagTextField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != _controller) {
      oldWidget.controller.removeListener(_onControllerChanged);
      _controller.addListener(_onControllerChanged);
      setValue(_controller.text);
    }
  }

  @override
  void dispose() {
    _controller.removeListener(_onControllerChanged);
    super.dispose();
  }

  void _onControllerChanged() {
    if (_controller.text != value) {
      didChange(_controller.text);
    }
  }
}

class _Label extends StatelessWidget {
  const new(this.text, {required this.enabled, required this.hasError});

  final String text;
  final bool enabled;
  final bool hasError;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return ExcludeSemantics(
      child: Text(
        text,
        style: theme.textTheme.labelMedium?.copyWith(
          color: !enabled
              ? scheme.onSurface.withValues(alpha: 0.38)
              : hasError
              ? scheme.error
              : scheme.onSurfaceVariant,
        ),
      ),
    );
  }
}
