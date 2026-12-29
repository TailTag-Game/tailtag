import "dart:async";

import "package:flutter_riverpod/flutter_riverpod.dart";
import "package:material_ui/material_ui.dart";
import "package:tailtag_mobile/core/fursuits/fursuit.dart";
import "package:tailtag_mobile/core/fursuits/fursuit_providers.dart";
import "package:tailtag_mobile/core/fursuits/photo_crop_math.dart";
import "package:tailtag_mobile/core/fursuits/photo_picker.dart";
import "package:tailtag_mobile/core/ui/generic_error.dart";
import "package:tailtag_mobile/core/ui/tailtag_theme.dart";
import "package:tailtag_mobile/core/ui/tokens.dart";
import "package:tailtag_mobile/core/ui/widgets/banner_scroll_top.dart";
import "package:tailtag_mobile/core/ui/widgets/status_banner.dart";
import "package:tailtag_mobile/core/ui/widgets/tailtag_button.dart";
import "package:tailtag_mobile/features/fursuits/fursuit_strings.dart";
import "package:tailtag_mobile/features/fursuits/register_controller.dart";
import "package:tailtag_mobile/features/fursuits/suit_form.dart";

/// The form that adds a suit with a required photo, a name, and an optional
/// bio.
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
  final GlobalKey _photoPart = GlobalKey();
  final GlobalKey _namePart = GlobalKey();
  final GlobalKey _bioPart = GlobalKey();

  /// The picker message, such as a refused camera, or null.
  String? _pickMessage;

  /// Whether the photo choices, the picker, or the crop screen is open. The
  /// form can show while the picker still loads the photo.
  bool _picking = false;

  @override
  void dispose() {
    _name.dispose();
    _bio.dispose();
    super.dispose();
  }

  bool _canSave(RegisterState state) =>
      _name.text.trim().isNotEmpty &&
      state.photo != null &&
      !state.saving &&
      !_picking &&
      state.created == null;

  void _save() {
    closeSuitKeyboard();
    unawaited(
      ref
          .read(registerControllerProvider.notifier)
          .save(_name.text, bio: _bio.text),
    );
  }

  Future<void> _pickPhoto() async {
    if (_picking) {
      return;
    }
    closeSuitKeyboard();
    setState(() => _picking = true);
    final PhotoPickOutcome outcome;
    try {
      outcome = await pickPhoto(
        context,
        ref.read(photoSourceProvider),
        cropper: ref.read(photoCropperProvider),
        shape: PhotoCropShape.roundedSquare,
      );
    } finally {
      if (mounted) {
        setState(() => _picking = false);
      }
    }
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
      // The first refused part, from top to bottom.
      final refused = switch (next) {
        RegisterState(photoError: _?) => _photoPart,
        RegisterState(nameError: _?) => _namePart,
        RegisterState(bioError: _?) => _bioPart,
        _ => null,
      };
      if (refused != null && previous != null && previous.saving) {
        showSuitFormPart(refused);
      }
    });
    final banner = _banner(state);
    return PopScope(
      // Back does nothing while a save runs. The suit can exist afterward,
      // so the form stays to show the result.
      canPop: !state.saving,
      child: Scaffold(
        appBar: AppBar(
          leading: const CloseButton(),
          title: const Text(FursuitStrings.registerSuit),
        ),
        body: SafeArea(
          child: BannerScrollTop(
            banner: banner,
            child: SingleChildScrollView(
              primary: true,
              padding: const EdgeInsets.all(TokenSpacing.xl),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: TokenSpacing.lg,
                children: [
                  ?banner,
                  ValueListenableBuilder(
                    key: _photoPart,
                    valueListenable: _name,
                    builder: (context, value, _) => SuitPhotoField(
                      fieldKey: "register-photo",
                      picked: state.photo,
                      name: value.text,
                      message: state.photoError ?? _pickMessage,
                      onPick: state.saving
                          ? null
                          : () => unawaited(_pickPhoto()),
                    ),
                  ),
                  SuitNameField(
                    key: _namePart,
                    fieldKey: const Key("register-name"),
                    controller: _name,
                    enabled: !state.saving,
                    errorText: state.nameError,
                    // "Done" saves when the form is complete. Otherwise it
                    // only closes the keyboard.
                    onDone: () {
                      if (_canSave(ref.read(registerControllerProvider))) {
                        _save();
                      }
                    },
                  ),
                  SuitBioField(
                    key: _bioPart,
                    fieldKey: const Key("register-bio"),
                    controller: _bio,
                    enabled: !state.saving,
                    errorText: state.bioError,
                  ),
                  ValueListenableBuilder(
                    valueListenable: _name,
                    builder: (context, value, _) => TailTagButton(
                      key: const Key("register-save"),
                      label: FursuitStrings.addSuit,
                      loading: state.saving,
                      onPressed: _canSave(state) ? _save : null,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  static StatusBanner? _banner(RegisterState state) {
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
