import "dart:async";
import "dart:typed_data";

import "package:flutter_riverpod/flutter_riverpod.dart";
import "package:material_ui/material_ui.dart";
import "package:tailtag_mobile/core/fursuits/fursuit.dart";
import "package:tailtag_mobile/core/fursuits/fursuit_providers.dart";
import "package:tailtag_mobile/core/fursuits/photo_crop_math.dart";
import "package:tailtag_mobile/core/fursuits/photo_picker.dart";
import "package:tailtag_mobile/core/ui/code_point_limit.dart";
import "package:tailtag_mobile/core/ui/generic_error.dart";
import "package:tailtag_mobile/core/ui/tailtag_theme.dart";
import "package:tailtag_mobile/core/ui/tokens.dart";
import "package:tailtag_mobile/core/ui/widgets/status_banner.dart";
import "package:tailtag_mobile/core/ui/widgets/tailtag_avatar.dart";
import "package:tailtag_mobile/core/ui/widgets/tailtag_button.dart";
import "package:tailtag_mobile/features/fursuits/fursuit_strings.dart";
import "package:tailtag_mobile/features/fursuits/register_controller.dart";

/// The form that registers a suit with a name and a required photo.
class SuitRegisterScreen extends ConsumerStatefulWidget {
  /// Creates the form.
  const new({
    required this.onCreated,
    required this.onOutcomeUnknown,
    super.key,
  });

  /// Called once with the saved suit.
  final ValueChanged<Fursuit> onCreated;

  /// Called when the app does not know whether the suit was saved, so the
  /// list reads again.
  final VoidCallback onOutcomeUnknown;

  @override
  ConsumerState<SuitRegisterScreen> createState() => _SuitRegisterScreenState();
}

class _SuitRegisterScreenState extends ConsumerState<SuitRegisterScreen> {
  final TextEditingController _name = TextEditingController();
  final TextEditingController _bio = TextEditingController();

  /// The picker message, such as a refused camera, or null.
  String? _pickMessage;

  @override
  void dispose() {
    _name.dispose();
    _bio.dispose();
    super.dispose();
  }

  /// Closes the keyboard. A sheet, the picker, and the next screen must not
  /// open over it.
  ///
  /// It unfocuses the focused field itself. Unfocusing the screen's scope
  /// would keep the field in the scope's focus history, so the field would
  /// take focus back, and the keyboard would open again, when the sheet
  /// closes or the screen changes.
  void _closeKeyboard() => FocusManager.instance.primaryFocus?.unfocus();

  bool _canSave(RegisterState state) =>
      _name.text.trim().isNotEmpty &&
      state.photo != null &&
      !state.saving &&
      state.created == null;

  void _save() {
    _closeKeyboard();
    unawaited(
      ref
          .read(registerControllerProvider.notifier)
          .save(_name.text, bio: _bio.text),
    );
  }

  Future<void> _pickPhoto() async {
    _closeKeyboard();
    final outcome = await pickPhoto(
      context,
      ref.read(photoSourceProvider),
      cropper: ref.read(photoCropperProvider),
      shape: PhotoCropShape.roundedSquare,
    );
    if (!mounted) {
      return;
    }
    switch (outcome) {
      case PhotoPickCancelled():
        return;
      case PhotoPickProblem(:final message):
        setState(() => _pickMessage = message);
      case PhotoPicked(:final photo):
        setState(() => _pickMessage = null);
        ref.read(registerControllerProvider.notifier).setPhoto(photo);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(registerControllerProvider);
    ref.listen(registerControllerProvider, (previous, next) {
      final created = next.created;
      if (created != null && previous?.created == null) {
        widget.onCreated(created);
      }
      if (next.banner == RegisterBanner.unknownOutcome &&
          previous?.banner != RegisterBanner.unknownOutcome) {
        widget.onOutcomeUnknown();
      }
    });
    final photo = state.photo;
    final photoMessage = state.photoError ?? _pickMessage;
    final textTheme = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text(FursuitStrings.registerSuit)),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(TokenSpacing.xl),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: TokenSpacing.lg,
            children: [
              ?_banner(state),
              Center(
                child: photo != null
                    ? ClipOval(
                        child: Image.memory(
                          Uint8List.fromList(photo.bytes),
                          key: const Key("register-photo-preview"),
                          width: TokenSize.avatarLarge,
                          height: TokenSize.avatarLarge,
                          fit: BoxFit.cover,
                          excludeFromSemantics: true,
                          errorBuilder: (context, error, stackTrace) =>
                              TailTagAvatar(
                                name: _name.text,
                                kind: AvatarKind.fursuit,
                                size: AvatarSize.large,
                              ),
                        ),
                      )
                    : ValueListenableBuilder(
                        valueListenable: _name,
                        builder: (context, value, _) => TailTagAvatar(
                          name: value.text,
                          kind: AvatarKind.fursuit,
                          size: AvatarSize.large,
                        ),
                      ),
              ),
              TailTagButton(
                key: const Key("register-photo"),
                label: photo == null
                    ? FursuitStrings.addPhoto
                    : FursuitStrings.changePhoto,
                icon: Icons.photo_camera_outlined,
                variant: TailTagButtonVariant.secondary,
                onPressed: state.saving ? null : () => unawaited(_pickPhoto()),
              ),
              if (photoMessage != null)
                Text(
                  photoMessage,
                  key: const Key("register-photo-message"),
                  textAlign: TextAlign.center,
                  style: textTheme.bodySmall?.copyWith(color: scheme.error),
                ),
              TextField(
                key: const Key("register-name"),
                controller: _name,
                enabled: !state.saving,
                maxLength: 50,
                textCapitalization: TextCapitalization.words,
                textInputAction: TextInputAction.done,
                decoration: InputDecoration(
                  labelText: FursuitStrings.nameLabel,
                  errorText: state.nameError,
                ),
                // "Done" saves when the form is complete. Otherwise it only
                // closes the keyboard.
                onSubmitted: (_) {
                  if (_canSave(ref.read(registerControllerProvider))) {
                    _save();
                  }
                },
                onTapOutside: (_) => _closeKeyboard(),
              ),
              ValueListenableBuilder(
                valueListenable: _bio,
                builder: (context, value, _) => TextField(
                  key: const Key("register-bio"),
                  controller: _bio,
                  enabled: !state.saving,
                  inputFormatters: const [
                    CodePointLimitFormatter(fursuitBioMaxLength),
                  ],
                  buildCounter:
                      (
                        context, {
                        required currentLength,
                        required isFocused,
                        maxLength,
                      }) => Text(
                        "${value.text.runes.length}/$fursuitBioMaxLength",
                        style: textTheme.bodySmall,
                      ),
                  minLines: 3,
                  maxLines: 5,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: InputDecoration(
                    labelText: FursuitStrings.bioLabel,
                    alignLabelWithHint: true,
                    errorText: state.bioError,
                  ),
                  onTapOutside: (_) => _closeKeyboard(),
                ),
              ),
              ValueListenableBuilder(
                valueListenable: _name,
                builder: (context, value, _) => TailTagButton(
                  key: const Key("register-save"),
                  label: FursuitStrings.save,
                  loading: state.saving,
                  onPressed: _canSave(state) ? _save : null,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  static Widget? _banner(RegisterState state) {
    final banner = state.banner;
    if (banner == null) {
      return null;
    }
    final (tone, message) = switch (banner) {
      RegisterBanner.unknownOutcome => (
        StatusTone.warning,
        FursuitStrings.createUnknownOutcome,
      ),
      RegisterBanner.apiAccess => (StatusTone.error, FursuitStrings.apiAccess),
      RegisterBanner.notEligible => (
        StatusTone.error,
        FursuitStrings.notEligible,
      ),
      RegisterBanner.failed => (
        StatusTone.error,
        (switch (state.failure) {
                  null => null,
                  final failure => genericErrorFor(failure),
                } ??
                GenericError.unknown)
            .message,
      ),
    };
    return StatusBanner(
      key: const Key("register-banner"),
      tone: tone,
      message: message,
    );
  }
}
