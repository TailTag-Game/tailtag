import "package:material_ui/material_ui.dart";
import "package:tailtag_mobile/core/api/api_failure.dart";
import "package:tailtag_mobile/core/ui/generic_error.dart";
import "package:tailtag_mobile/core/ui/tailtag_theme.dart";
import "package:tailtag_mobile/core/ui/ui_strings.dart";
import "package:tailtag_mobile/core/ui/widgets/status_banner.dart";
import "package:tailtag_mobile/features/conventions/convention_strings.dart";

/// The banner of a home whose last silent reload failed, or null when it did
/// not. With [apiAccess] true, the API refused the token of an active session.
StatusBanner? homeFailureBanner({
  required ApiFailure? failure,
  required bool apiAccess,
  required bool refreshing,
  required VoidCallback onTryAgain,
}) {
  if (failure == null && !apiAccess) {
    return null;
  }
  return StatusBanner(
    key: const Key("convention-home-banner"),
    tone: StatusTone.error,
    message: failure == null
        ? ConventionStrings.apiAccess
        : (genericErrorFor(failure) ?? GenericError.unknown).message,
    actionLabel: UiStrings.tryAgain,
    actionLoading: refreshing,
    onAction: onTryAgain,
  );
}
