import "dart:typed_data";

import "package:material_ui/material_ui.dart";
import "package:tailtag_mobile/core/fursuits/fursuit.dart";
import "package:tailtag_mobile/core/ui/code_point_limit.dart";
import "package:tailtag_mobile/core/ui/tokens.dart";
import "package:tailtag_mobile/core/ui/widgets/focus_ring.dart";
import "package:tailtag_mobile/core/ui/widgets/row_icon.dart";
import "package:tailtag_mobile/core/ui/widgets/tailtag_avatar.dart";
import "package:tailtag_mobile/core/ui/widgets/tailtag_button.dart";
import "package:tailtag_mobile/core/ui/widgets/tailtag_text_field.dart";
import "package:tailtag_mobile/features/fursuits/fursuit_strings.dart";

/// Closes the keyboard. A sheet, the picker, and the next screen must not
/// open over it.
///
/// It unfocuses the focused field itself. Unfocusing the screen's scope
/// would keep the field in the scope's focus history, so the field would
/// take focus back, and the keyboard would open again, when the sheet
/// closes or the screen changes.
void closeSuitKeyboard() => FocusManager.instance.primaryFocus?.unfocus();

/// Scrolls the form part with [key] into view after the next frame, so that
/// the owner sees a new message there, also at a large text scale.
void showSuitFormPart(GlobalKey key) {
  WidgetsBinding.instance.addPostFrameCallback((_) {
    final context = key.currentContext;
    if (context != null && context.mounted) {
      Scrollable.ensureVisible(
        context,
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : kThemeAnimationDuration,
        curve: Easing.standard,
      );
    }
  });
}

/// The photo of the add form and the edit form.
///
/// With no photo it is a full-width box that adds one. With a picked or a
/// saved photo it shows the photo in a circle with a "Change photo" action.
class SuitPhotoField extends StatelessWidget {
  /// Creates the field.
  const new({
    required this.fieldKey,
    required this.picked,
    required this.name,
    required this.onPick,
    this.savedUrl,
    this.message,
    super.key,
  });

  /// The prefix of the test keys, for example "edit-photo".
  final String fieldKey;

  /// The photo that the owner picked and did not save yet, or null.
  final PickedPhoto? picked;

  /// The suit name, for the placeholder of a photo that does not load.
  final String name;

  /// The saved photo, or null in the add form.
  final Uri? savedUrl;

  /// What went wrong with the photo, or null.
  final String? message;

  /// Opens the photo choices. When null, the field is disabled.
  final VoidCallback? onPick;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final picked = this.picked;
    final message = this.message;
    final saved = TailTagAvatar(
      name: name,
      kind: AvatarKind.fursuit,
      imageUrl: savedUrl?.toString(),
      size: AvatarSize.large,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: TokenSpacing.sm,
      children: [
        if (picked == null && savedUrl == null)
          _AddPhotoBox(boxKey: Key(fieldKey), onTap: onPick)
        else ...[
          Center(
            child: picked == null
                ? saved
                : ClipOval(
                    child: Image.memory(
                      Uint8List.fromList(picked.bytes),
                      key: Key("$fieldKey-preview"),
                      width: TokenSize.avatarLarge,
                      height: TokenSize.avatarLarge,
                      fit: BoxFit.cover,
                      excludeFromSemantics: true,
                      errorBuilder: (context, error, stackTrace) => saved,
                    ),
                  ),
          ),
          Center(
            child: TailTagButton(
              key: Key(fieldKey),
              label: FursuitStrings.changePhoto,
              variant: TailTagButtonVariant.secondaryText,
              onPressed: onPick,
            ),
          ),
        ],
        if (message != null)
          Semantics(
            liveRegion: true,
            child: Text(
              message,
              key: Key("$fieldKey-message"),
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.error,
              ),
            ),
          ),
      ],
    );
  }
}

class _AddPhotoBox extends StatelessWidget {
  const new({required this.boxKey, required this.onTap});

  final Key boxKey;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return FocusRing(
      placement: FocusRingPlacement.outside,
      child: Card(
        child: Semantics(
          button: true,
          child: InkWell(
            key: boxKey,
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: TokenSpacing.lg,
                vertical: TokenSpacing.xxxl,
              ),
              child: Column(
                spacing: TokenSpacing.sm,
                children: [
                  const RowIcon(Icons.photo_camera_outlined),
                  Text(
                    FursuitStrings.addPhoto,
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.labelLarge,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The name field of the add form and the edit form.
class SuitNameField extends StatelessWidget {
  /// Creates the field.
  const new({
    required this.fieldKey,
    required this.controller,
    required this.enabled,
    required this.errorText,
    required this.onDone,
    this.onChanged,
    super.key,
  });

  /// The key of the text field.
  final Key fieldKey;

  /// Holds the text.
  final TextEditingController controller;

  /// Whether the field takes text.
  final bool enabled;

  /// The server's message, or null.
  final String? errorText;

  /// Called for "Done" on the keyboard.
  final VoidCallback onDone;

  /// Called for each edit.
  final VoidCallback? onChanged;

  @override
  Widget build(BuildContext context) => TailTagTextField(
    key: fieldKey,
    label: FursuitStrings.nameLabel,
    controller: controller,
    enabled: enabled,
    maxLength: 50,
    textCapitalization: TextCapitalization.words,
    textInputAction: TextInputAction.done,
    errorText: errorText,
    onChanged: (_) => onChanged?.call(),
    onSubmitted: (_) => onDone(),
    onTapOutside: (_) => closeSuitKeyboard(),
  );
}

/// The bio field of the add form and the edit form. Its limit and its counter
/// use code points, as the server does (#574).
class SuitBioField extends StatelessWidget {
  /// Creates the field.
  const new({
    required this.fieldKey,
    required this.controller,
    required this.enabled,
    required this.errorText,
    this.helperText,
    this.onChanged,
    super.key,
  });

  /// The key of the text field.
  final Key fieldKey;

  /// Holds the text.
  final TextEditingController controller;

  /// Whether the field takes text.
  final bool enabled;

  /// The server's message, or null.
  final String? errorText;

  /// The hint below the field, or null.
  final String? helperText;

  /// Called for each edit.
  final VoidCallback? onChanged;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: controller,
    builder: (context, value, _) => TailTagTextField(
      key: fieldKey,
      label: FursuitStrings.bioLabel,
      controller: controller,
      enabled: enabled,
      inputFormatters: const [CodePointLimitFormatter(fursuitBioMaxLength)],
      buildCounter:
          (context, {required currentLength, required isFocused, maxLength}) =>
              Text(
                "${value.text.runes.length}/$fursuitBioMaxLength",
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
      minLines: 3,
      maxLines: 6,
      textCapitalization: TextCapitalization.sentences,
      helperText: helperText,
      errorText: errorText,
      onChanged: (_) => onChanged?.call(),
      onTapOutside: (_) => closeSuitKeyboard(),
    ),
  );
}
