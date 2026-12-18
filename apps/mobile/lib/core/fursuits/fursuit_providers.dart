import "package:flutter_riverpod/flutter_riverpod.dart";
import "package:tailtag_mobile/core/api/api_providers.dart";
import "package:tailtag_mobile/core/fursuits/fursuit_repository.dart";
import "package:tailtag_mobile/core/fursuits/photo_cropper.dart";
import "package:tailtag_mobile/core/fursuits/photo_source.dart";
import "package:tailtag_mobile/core/fursuits/tag_share.dart";

/// The repository for the player's suits.
final fursuitRepositoryProvider = Provider<FursuitRepository>(
  (ref) => FursuitRepository(ref.watch(apiTransportProvider)),
);

/// The device photo picker. Tests override it with a fake.
final photoSourceProvider = Provider<PhotoSource>(
  (ref) => const ImagePickerPhotoSource(),
);

/// The in-app photo cropper (#569). Flow tests override it with a fake.
final photoCropperProvider = Provider<PhotoCropper>(
  (ref) => const InAppPhotoCropper(),
);

/// The system share sheet for tag images. Tests override it with a fake.
final tagShareProvider = Provider<TagShare>((ref) => SharePlusTagShare());
