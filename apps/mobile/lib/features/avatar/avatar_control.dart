import "dart:async";

import "package:flutter_riverpod/flutter_riverpod.dart";
import "package:material_ui/material_ui.dart";
import "package:tailtag_mobile/core/ui/tokens.dart";
import "package:tailtag_mobile/core/ui/widgets/tailtag_button.dart";
import "package:tailtag_mobile/features/avatar/avatar_controller.dart";
import "package:tailtag_mobile/features/avatar/avatar_strings.dart";
import "package:tailtag_mobile/features/avatar/avatar_widgets.dart";

/// The optional avatar control at the top of the onboarding form (#560 G3).
///
/// The upload starts as soon as the player picks a photo. The app layer
/// places it in the form and keeps Continue disabled while it uploads.
class AvatarControl extends ConsumerWidget {
  /// Creates the control.
  const new({required this.enabled, super.key});

  /// Whether the player can pick a photo. The form turns it off while its
  /// own save runs.
  final bool enabled;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(avatarControllerProvider);
    final controller = ref.read(avatarControllerProvider.notifier);
    final uploading = state.pending == AvatarAction.upload;
    final textTheme = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: TokenSpacing.md,
      children: [
        // Try again is off while the form saves, like the photo button.
        ?avatarBanner(state, enabled ? controller.retry : null),
        Center(
          child: AvatarPreview(
            name: "",
            photo: uploading ? state.photo : state.saved,
            uploading: uploading,
          ),
        ),
        AvatarPhotoMessage(message: state.photoError),
        TailTagButton(
          key: const Key("avatar-choose"),
          label: state.saved == null
              ? AvatarStrings.addPhoto
              : AvatarStrings.changePhoto,
          icon: Icons.photo_camera_outlined,
          variant: TailTagButtonVariant.secondary,
          loading: uploading,
          onPressed: enabled && !state.busy
              ? () => unawaited(chooseAvatarPhoto(context, ref))
              : null,
        ),
        Text(
          AvatarStrings.onboardingHelper,
          textAlign: TextAlign.center,
          style: textTheme.bodySmall,
        ),
      ],
    );
  }
}
