import "dart:typed_data";

import "package:flutter_riverpod/flutter_riverpod.dart";
import "package:material_ui/material_ui.dart";
import "package:tailtag_mobile/core/fursuits/fursuit.dart";
import "package:tailtag_mobile/core/fursuits/fursuit_providers.dart";
import "package:tailtag_mobile/core/fursuits/photo_crop_math.dart";
import "package:tailtag_mobile/core/fursuits/photo_picker.dart";
import "package:tailtag_mobile/core/ui/delayed_visibility.dart";
import "package:tailtag_mobile/core/ui/generic_error.dart";
import "package:tailtag_mobile/core/ui/tailtag_theme.dart";
import "package:tailtag_mobile/core/ui/tokens.dart";
import "package:tailtag_mobile/core/ui/ui_strings.dart";
import "package:tailtag_mobile/core/ui/widgets/status_banner.dart";
import "package:tailtag_mobile/core/ui/widgets/tailtag_avatar.dart";
import "package:tailtag_mobile/features/avatar/avatar_controller.dart";
import "package:tailtag_mobile/features/avatar/avatar_strings.dart";

/// Opens the shared photo sheet, crops the photo inside a 1:1 circular mask
/// (#569), and uploads the cropped photo (#560 G3, G9).
Future<void> chooseAvatarPhoto(BuildContext context, WidgetRef ref) async {
  final outcome = await pickPhoto(
    context,
    ref.read(photoSourceProvider),
    cropper: ref.read(photoCropperProvider),
    shape: PhotoCropShape.circle,
  );
  if (!context.mounted) {
    return;
  }
  final controller = ref.read(avatarControllerProvider.notifier);
  switch (outcome) {
    case PhotoPickCancelled():
      return;
    case PhotoPickProblem(:final message):
      controller.showPickProblem(message);
    case PhotoPicked(:final photo):
      await controller.upload(photo);
  }
}

/// The large avatar. A [photo] shows from memory, as in suit registration,
/// with a spinner while [uploading]. Without a photo it shows the image at
/// [imageUrl] or the placeholder.
class AvatarPreview extends StatelessWidget {
  /// Creates the preview.
  const new({
    required this.name,
    this.photo,
    this.imageUrl,
    this.uploading = false,
    super.key,
  });

  /// The player's name for the placeholder initials, or empty.
  final String name;

  /// The picked photo to show, or null.
  final PickedPhoto? photo;

  /// The saved avatar address, or null.
  final String? imageUrl;

  /// Whether [photo] is uploading.
  final bool uploading;

  @override
  Widget build(BuildContext context) {
    final placeholder = TailTagAvatar(
      key: const Key("avatar-current"),
      name: name,
      kind: AvatarKind.player,
      imageUrl: photo == null ? imageUrl : null,
      size: AvatarSize.large,
    );
    final picked = photo;
    if (picked == null) {
      return placeholder;
    }
    return SizedBox.square(
      dimension: TokenSize.avatarLarge,
      child: Stack(
        alignment: Alignment.center,
        children: [
          ClipOval(
            child: Image.memory(
              // The picker returns a Uint8List. Reusing it keeps the decoded
              // image when the form rebuilds, so the preview does not blink.
              switch (picked.bytes) {
                final Uint8List bytes => bytes,
                final bytes => Uint8List.fromList(bytes),
              },
              key: const Key("avatar-preview"),
              width: TokenSize.avatarLarge,
              height: TokenSize.avatarLarge,
              fit: BoxFit.cover,
              excludeFromSemantics: true,
              errorBuilder: (context, error, stackTrace) => placeholder,
            ),
          ),
          if (uploading)
            const DelayedVisibility(
              child: CircularProgressIndicator(
                key: Key("avatar-uploading"),
                semanticsLabel: AvatarStrings.uploading,
              ),
            ),
        ],
      ),
    );
  }
}

/// The message under the photo button, or nothing.
class AvatarPhotoMessage extends StatelessWidget {
  /// Creates the message.
  const new({required this.message, super.key});

  /// The text, or null.
  final String? message;

  @override
  Widget build(BuildContext context) {
    final text = message;
    if (text == null) {
      return const SizedBox.shrink();
    }
    final theme = Theme.of(context);
    return Text(
      text,
      key: const Key("avatar-photo-message"),
      textAlign: TextAlign.center,
      style: theme.textTheme.bodySmall?.copyWith(
        color: theme.colorScheme.error,
      ),
    );
  }
}

/// The banner of [state], or null. The retry banner offers Try again, which
/// is off while [onRetry] is null.
Widget? avatarBanner(AvatarState state, VoidCallback? onRetry) {
  final banner = state.banner;
  if (banner == null) {
    return null;
  }
  final message = switch (banner) {
    AvatarBanner.retry =>
      (switch (state.failure) {
                null => null,
                final failure => genericErrorFor(failure),
              } ??
              GenericError.unknown)
          .message,
    AvatarBanner.profileDisabled => AvatarStrings.profileDisabled,
    AvatarBanner.apiAccess => AvatarStrings.apiAccess,
  };
  final retry = banner == AvatarBanner.retry;
  return StatusBanner(
    key: const Key("avatar-banner"),
    tone: StatusTone.error,
    message: message,
    actionLabel: retry ? UiStrings.tryAgain : null,
    onAction: retry ? onRetry : null,
  );
}
