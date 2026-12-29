import "package:material_ui/material_ui.dart";
import "package:tailtag_mobile/core/ui/delayed_visibility.dart";
import "package:tailtag_mobile/core/ui/generic_error.dart";
import "package:tailtag_mobile/core/ui/tailtag_theme.dart";
import "package:tailtag_mobile/core/ui/tokens.dart";
import "package:tailtag_mobile/core/ui/ui_strings.dart";
import "package:tailtag_mobile/core/ui/widgets/focus_ring.dart";
import "package:tailtag_mobile/core/ui/widgets/status_banner.dart";
import "package:tailtag_mobile/core/ui/widgets/tailtag_button.dart";
import "package:tailtag_mobile/core/ui/widgets/tailtag_tabs.dart";
import "package:tailtag_mobile/core/ui/widgets/tailtag_text_field.dart";
import "package:tailtag_mobile/showcase/showcase_parts.dart";

/// Showcase tab for buttons, icon buttons, text fields, switches, and chips.
class ControlsPage extends StatelessWidget {
  /// Creates the tab.
  const new({super.key});

  @override
  Widget build(BuildContext context) {
    return const ShowcasePage(
      children: [
        _ButtonSection(),
        _IconButtonSection(),
        _TextFieldSection(),
        _SwitchSection(),
        _ChipSection(),
        _TabsSection(),
        _SegmentedButtonSection(),
      ],
    );
  }
}

/// The fixed states that a pressable control shows, with no tap.
const List<(String, Set<WidgetState>?)> _fixedStates = [
  ("Normal", {}),
  ("Pressed", {WidgetState.pressed}),
  ("Focused", {WidgetState.focused}),
  ("Disabled", null),
];

class _ButtonSection extends StatelessWidget {
  const new();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final variants = <(String, TailTagButtonVariant, String, Color)>[
      ("Primary", TailTagButtonVariant.primary, "Save", scheme.onPrimary),
      ("Secondary", TailTagButtonVariant.secondary, "Edit", scheme.primary),
      (
        "Secondary text, in a dialog or banner",
        TailTagButtonVariant.secondaryText,
        "Cancel",
        scheme.primary,
      ),
      (
        "Destructive, for a dialog confirm only",
        TailTagButtonVariant.destructive,
        "Rotate code",
        scheme.onError,
      ),
    ];
    return ShowcaseSection(
      title: "Button",
      children: [
        for (final (name, variant, label, content) in variants)
          ShowcaseExample(
            label: name,
            child: Wrap(
              spacing: TokenSpacing.sm,
              runSpacing: TokenSpacing.sm,
              children: [
                for (final (state, states) in _fixedStates)
                  StateCaption(
                    state,
                    child: ForcedStates(
                      states: states ?? const {},
                      pressedContent: content,
                      child: TailTagButton(
                        label: label,
                        variant: variant,
                        onPressed: states == null ? null : noop,
                      ),
                    ),
                  ),
                StateCaption(
                  "Loading",
                  child: TailTagButton(
                    label: label,
                    variant: variant,
                    loading: true,
                    onPressed: noop,
                  ),
                ),
              ],
            ),
          ),
        const ShowcaseExample(
          label: "With a leading icon",
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: TailTagButton(
              label: "Confirm catch",
              icon: Icons.check_circle_outlined,
              onPressed: noop,
            ),
          ),
        ),
        const ShowcaseExample(
          label: "Live: tap to run a 1.5 s action. The spinner waits 500 ms.",
          child: _LiveLoadingButton(),
        ),
      ],
    );
  }
}

class _LiveLoadingButton extends StatefulWidget {
  const new();

  @override
  State<_LiveLoadingButton> createState() => _LiveLoadingButtonState();
}

class _LiveLoadingButtonState extends State<_LiveLoadingButton> {
  bool _loading = false;

  Future<void> _run() async {
    setState(() => _loading = true);
    await fakeServer();
    if (mounted) {
      setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: TailTagButton(label: "Enroll", loading: _loading, onPressed: _run),
    );
  }
}

class _IconButtonSection extends StatelessWidget {
  const new();

  @override
  Widget build(BuildContext context) {
    final content = Theme.of(context).colorScheme.onSurfaceVariant;
    return ShowcaseSection(
      title: "Icon button",
      children: [
        ShowcaseExample(
          label: "Standard, with a required tooltip",
          child: Wrap(
            spacing: TokenSpacing.lg,
            children: [
              for (final (state, states) in _fixedStates)
                StateCaption(
                  state,
                  child: ForcedStates(
                    states: states ?? const {},
                    pressedContent: content,
                    child: IconButton(
                      tooltip: "Share QR code",
                      icon: Icon(Icons.adaptive.share),
                      onPressed: states == null ? null : noop,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _TextFieldSection extends StatelessWidget {
  const new();

  @override
  Widget build(BuildContext context) {
    return ShowcaseSection(
      title: "Text field",
      children: [
        ShowcaseExample(
          label: "Normal, with helper text and a counter",
          child: TailTagTextField(
            label: "Display name",
            maxLength: 50,
            helperText: "Other players see this name.",
            controller: TextEditingController(),
          ),
        ),
        ShowcaseExample(
          label: "Optional field",
          child: TailTagTextField(
            label: "Species (optional)",
            controller: TextEditingController(),
          ),
        ),
        // InputDecorator draws the real themed box in its focused look.
        const ShowcaseExample(
          label: "Focused box (fixed; tap any field to focus it for real)",
          child: InputDecorator(
            isFocused: true,
            decoration: InputDecoration(),
            child: Text("Blaze"),
          ),
        ),
        ShowcaseExample(
          label: "Error",
          child: TailTagTextField(
            label: "Fursuit name",
            controller: TextEditingController(),
            maxLength: 50,
            errorText: "Enter a name.",
          ),
        ),
        ShowcaseExample(
          label: "Long helper text: wraps to three lines",
          child: TailTagTextField(
            label: "Handle",
            controller: TextEditingController(text: "ember_sky"),
            maxLength: 32,
            helperText:
                "Other players find you by this handle. Use lowercase "
                "letters, numbers, and underscores. You can change it "
                "later from your profile, but old links stop working.",
          ),
        ),
        ShowcaseExample(
          label: "Disabled, only while the form saves",
          child: TailTagTextField(
            label: "Handle",
            enabled: false,
            controller: TextEditingController(text: "blaze_the_fox"),
            maxLength: 32,
          ),
        ),
        const ShowcaseExample(
          label: "Live: errors show on first submit, then as you type",
          child: _FormDemo(),
        ),
      ],
    );
  }
}

class _FormDemo extends StatefulWidget {
  const new();

  @override
  State<_FormDemo> createState() => _FormDemoState();
}

class _FormDemoState extends State<_FormDemo> {
  final _formKey = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _handleText = TextEditingController();
  AutovalidateMode _autovalidate = AutovalidateMode.disabled;
  bool _saving = false;
  bool _failed = false;

  @override
  void dispose() {
    _name.dispose();
    _handleText.dispose();
    super.dispose();
  }

  String? _required(String? value) {
    if (value == null || value.trim().isEmpty) {
      return "Enter a name.";
    }
    return null;
  }

  String? _handle(String? value) {
    if (value == null || value.trim().isEmpty) {
      return "Enter a handle.";
    }
    if (!RegExp(r"^[a-z0-9_]+$").hasMatch(value)) {
      return "Use lowercase letters, numbers, and underscores only.";
    }
    return null;
  }

  Future<void> _submit() async {
    setState(() {
      _autovalidate = AutovalidateMode.onUserInteraction;
      _failed = false;
    });
    if (!(_formKey.currentState?.validate() ?? false)) {
      return;
    }
    setState(() => _saving = true);
    await fakeServer();
    if (!mounted) {
      return;
    }
    setState(() => _saving = false);
    showSnack(context, "Profile saved");
  }

  Future<void> _submitAndFail() async {
    setState(() => _saving = true);
    await fakeServer();
    if (mounted) {
      setState(() {
        _saving = false;
        _failed = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Form(
      key: _formKey,
      autovalidateMode: _autovalidate,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_failed) ...[
            StatusBanner(
              tone: StatusTone.error,
              message: GenericError.noConnection.message,
              actionLabel: GenericError.noConnection.actionLabel,
              actionLoading: _saving,
              onAction: _submit,
            ),
            const SizedBox(height: TokenSpacing.lg),
          ],
          TailTagTextField(
            label: "Display name",
            enabled: !_saving,
            maxLength: 50,
            textCapitalization: TextCapitalization.words,
            textInputAction: TextInputAction.next,
            validator: _required,
            controller: _name,
          ),
          const SizedBox(height: TokenSpacing.sm),
          TailTagTextField(
            label: "Handle",
            enabled: !_saving,
            maxLength: 32,
            autocorrect: false,
            autofillHints: const [AutofillHints.username],
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _submit(),
            validator: _handle,
            helperText: "Lowercase letters, numbers, and underscores.",
            controller: _handleText,
          ),
          const SizedBox(height: TokenSpacing.lg),
          Wrap(
            spacing: TokenSpacing.sm,
            runSpacing: TokenSpacing.sm,
            children: [
              TailTagButton(
                label: "Save",
                loading: _saving,
                onPressed: _submit,
              ),
              TailTagButton(
                label: "Save offline",
                variant: TailTagButtonVariant.secondary,
                onPressed: _saving ? null : _submitAndFail,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _SwitchSection extends StatelessWidget {
  const new();

  @override
  Widget build(BuildContext context) {
    return const ShowcaseSection(
      title: "Switch",
      children: [
        ShowcaseExample(
          label: "Live: waits for the server before it moves",
          bleed: true,
          child: _ServerSwitch(
            title: "Out for catching",
            subtitle: "Other players can catch this fursuit now.",
          ),
        ),
        ShowcaseExample(
          label: "Live: turning off asks for confirmation",
          bleed: true,
          child: _ServerSwitch(
            title: "Active at Northwind Fur Meet",
            subtitle: "Shows this fursuit at the convention.",
            confirmOff: true,
          ),
        ),
        ShowcaseExample(
          label: "Live error: the server fails, so the switch stays",
          bleed: true,
          child: _ServerSwitch(
            title: "Out for catching",
            subtitle: "This example always fails.",
            fails: true,
          ),
        ),
        ShowcaseExample(
          label: "Disabled",
          bleed: true,
          child: FocusRing(
            child: SwitchListTile(
              value: false,
              onChanged: null,
              title: Text("Out for catching"),
              subtitle: Text("Activate this fursuit first."),
            ),
          ),
        ),
      ],
    );
  }
}

class _ServerSwitch extends StatefulWidget {
  const new({
    required this.title,
    required this.subtitle,
    this.confirmOff = false,
    this.fails = false,
  });

  final String title;
  final String subtitle;
  final bool confirmOff;
  final bool fails;

  @override
  State<_ServerSwitch> createState() => _ServerSwitchState();
}

class _ServerSwitchState extends State<_ServerSwitch> {
  bool _value = true;
  bool _pending = false;
  bool _failed = false;

  Future<void> _toggle(bool next) async {
    if (widget.confirmOff && !next) {
      final confirmed = await showDialog<Object>(
        context: context,
        builder: (context) => const ShowcaseConfirmDialog(
          title: "Turn off this fursuit?",
          body:
              "Its QR code stops working for good. "
              "Turning it on again makes a new code.",
          confirmLabel: "Turn off",
        ),
      );
      if (confirmed != true || !mounted) {
        return;
      }
    }
    setState(() {
      _pending = true;
      _failed = false;
    });
    await fakeServer();
    if (!mounted) {
      return;
    }
    setState(() {
      _pending = false;
      _failed = widget.fails;
      if (!widget.fails) {
        _value = next;
      }
    });
    if (!next && !widget.fails) {
      showSnack(context, "${widget.title}: off");
    }
  }

  @override
  Widget build(BuildContext context) {
    final subtitle = Text(widget.subtitle);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_failed)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: TokenSpacing.lg),
            child: StatusBanner(
              tone: StatusTone.error,
              message: GenericError.noConnection.message,
            ),
          ),
        FocusRing(
          child: SwitchListTile(
            value: _value,
            onChanged: _pending ? null : _toggle,
            title: Text(widget.title),
            subtitle: _pending
                ? DelayedVisibility(
                    replacement: subtitle,
                    child: const Row(
                      children: [
                        SizedBox.square(
                          dimension: TokenSize.iconSmall,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                        SizedBox(width: TokenSpacing.sm),
                        Flexible(child: Text(UiStrings.updating)),
                      ],
                    ),
                  )
                : subtitle,
          ),
        ),
      ],
    );
  }
}

class _ChipSection extends StatefulWidget {
  const new();

  @override
  State<_ChipSection> createState() => _ChipSectionState();
}

class _ChipSectionState extends State<_ChipSection> {
  static const List<String> _conventions = [
    "All",
    "Northwind Fur Meet",
    "Lakeside Pawcon",
    longConventionName,
  ];
  String _selected = "All";

  @override
  Widget build(BuildContext context) {
    return ShowcaseSection(
      title: "Chip",
      children: [
        ShowcaseExample(
          label: "Live: filter catch history by convention. Long names wrap.",
          child: Wrap(
            spacing: TokenSpacing.sm,
            runSpacing: TokenSpacing.sm,
            children: [
              for (final name in _conventions)
                FilterChip(
                  label: Text(
                    name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  selected: _selected == name,
                  onSelected: (_) => setState(() => _selected = name),
                ),
            ],
          ),
        ),
        ShowcaseExample(
          label: "Focused (fixed)",
          child: Wrap(
            spacing: TokenSpacing.sm,
            runSpacing: TokenSpacing.sm,
            children: [
              ForcedStates(
                states: const {WidgetState.focused},
                child: FilterChip(
                  label: const Text("Lakeside Pawcon"),
                  onSelected: (_) {},
                ),
              ),
              ForcedStates(
                states: const {WidgetState.focused},
                child: FilterChip(
                  label: const Text("All"),
                  selected: true,
                  onSelected: (_) {},
                ),
              ),
            ],
          ),
        ),
        const ShowcaseExample(
          label: "Disabled, only while the list reloads",
          child: Wrap(
            spacing: TokenSpacing.sm,
            runSpacing: TokenSpacing.sm,
            children: [
              FilterChip(label: Text("All"), selected: true, onSelected: null),
              FilterChip(label: Text("Lakeside Pawcon"), onSelected: null),
            ],
          ),
        ),
      ],
    );
  }
}

class _TabsSection extends StatelessWidget {
  const new();

  @override
  Widget build(BuildContext context) {
    return const ShowcaseSection(
      title: "Tabs",
      children: [
        ShowcaseExample(
          label:
              "Live: tap a tab, or use Tab on a keyboard for the focus ring. "
              "With large text, the tabs scroll sideways.",
          bleed: true,
          child: DefaultTabController(
            length: 2,
            child: TailTagTabs(
              tabs: [
                (label: "Received", count: 12),
                (label: "Sent", count: null),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _SegmentedButtonSection extends StatefulWidget {
  const new();

  @override
  State<_SegmentedButtonSection> createState() =>
      _SegmentedButtonSectionState();
}

class _SegmentedButtonSectionState extends State<_SegmentedButtonSection> {
  String _selected = "received";

  @override
  Widget build(BuildContext context) {
    return ShowcaseSection(
      title: "Segmented button",
      children: [
        ShowcaseExample(
          label: "Live: switches between two views in one screen (F10, F11)",
          child: SegmentedButton<String>(
            showSelectedIcon: false,
            segments: const [
              ButtonSegment(value: "received", label: Text("Received (2)")),
              ButtonSegment(value: "sent", label: Text("Sent")),
            ],
            selected: {_selected},
            onSelectionChanged: (next) =>
                setState(() => _selected = next.first),
          ),
        ),
        ShowcaseExample(
          label: "Disabled",
          child: Semantics(
            enabled: false,
            child: SegmentedButton<String>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(
                  value: "received",
                  label: Text("Received"),
                  enabled: false,
                ),
                ButtonSegment(
                  value: "sent",
                  label: Text("Sent"),
                  enabled: false,
                ),
              ],
              selected: const {"received"},
            ),
          ),
        ),
      ],
    );
  }
}
