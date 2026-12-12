import "dart:async";

import "package:flutter_riverpod/flutter_riverpod.dart";
import "package:material_ui/material_ui.dart";
import "package:tailtag_mobile/core/session/player_profile.dart";
import "package:tailtag_mobile/core/session/player_scope.dart";
import "package:tailtag_mobile/core/ui/tokens.dart";
import "package:tailtag_mobile/core/ui/widgets/tailtag_button.dart";
import "package:tailtag_mobile/features/avatar/avatar_controller.dart";
import "package:tailtag_mobile/features/avatar/avatar_strings.dart";
import "package:tailtag_mobile/features/avatar/avatar_widgets.dart";

/// The screen that changes or removes the player's avatar (#560 G4). The
/// account sheet opens it from the convention picker and the home.
class AvatarScreen extends ConsumerWidget {
  /// Creates the screen.
  const new({required this.profile, required this.onProfileUpdated, super.key});

  /// The last known profile of the stage below, or null.
  final PlayerProfile? profile;

  /// Reports the profile that a successful write returned.
  final void Function(PlayerScope scope, PlayerProfile profile)
  onProfileUpdated;

  Future<void> _confirmRemove(
    BuildContext context,
    WidgetRef ref,
    PlayerProfile current,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => const _RemoveDialog(),
    );
    if (confirmed == true && context.mounted) {
      await ref.read(avatarControllerProvider.notifier).remove(current);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(avatarControllerProvider);
    final controller = ref.read(avatarControllerProvider.notifier);
    ref.listen(avatarControllerProvider.select((state) => state.update), (
      previous,
      update,
    ) {
      if (update == null || identical(update, previous)) {
        return;
      }
      onProfileUpdated(update.scope, update.profile);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            update.action == AvatarAction.upload
                ? AvatarStrings.photoSaved
                : AvatarStrings.photoRemoved,
          ),
        ),
      );
    });
    final current = profile;
    final uploading = state.pending == AvatarAction.upload;
    return PopScope(
      // A write that ends after the screen leaves could not update the
      // account menu, so the screen stays while one runs.
      canPop: !state.busy,
      child: Scaffold(
        appBar: AppBar(title: const Text(AvatarStrings.profilePhoto)),
        body: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(TokenSpacing.xl),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: TokenSpacing.lg,
              children: [
                ?avatarBanner(state, controller.retry),
                Center(
                  child: AvatarPreview(
                    name: current?.displayName ?? current?.handle ?? "",
                    photo: uploading ? state.photo : null,
                    imageUrl: current?.avatarUrl?.toString(),
                    uploading: uploading,
                  ),
                ),
                AvatarPhotoMessage(message: state.photoError),
                TailTagButton(
                  key: const Key("avatar-choose"),
                  label: AvatarStrings.choosePhoto,
                  icon: Icons.photo_camera_outlined,
                  loading: uploading,
                  onPressed: state.busy
                      ? null
                      : () => unawaited(chooseAvatarPhoto(context, ref)),
                ),
                if (current != null && current.avatarUrl != null)
                  TailTagButton(
                    key: const Key("avatar-remove"),
                    label: AvatarStrings.removePhoto,
                    icon: Icons.delete_outline,
                    variant: TailTagButtonVariant.secondary,
                    loading: state.pending == AvatarAction.remove,
                    onPressed: state.busy
                        ? null
                        : () =>
                              unawaited(_confirmRemove(context, ref, current)),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _RemoveDialog extends StatelessWidget {
  const new();

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      scrollable: true,
      title: const Text(AvatarStrings.removeTitle),
      content: const Text(AvatarStrings.removeBody),
      actions: [
        TailTagButton(
          key: const Key("avatar-remove-cancel"),
          label: AvatarStrings.cancel,
          variant: TailTagButtonVariant.secondaryText,
          onPressed: () => Navigator.of(context).pop(false),
        ),
        TailTagButton(
          key: const Key("avatar-remove-confirm"),
          label: AvatarStrings.removeConfirm,
          variant: TailTagButtonVariant.destructive,
          onPressed: () => Navigator.of(context).pop(true),
        ),
      ],
    );
  }
}
