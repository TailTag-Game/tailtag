import "dart:async";

import "package:flutter_riverpod/flutter_riverpod.dart";
import "package:material_ui/material_ui.dart";
import "package:tailtag_mobile/core/config/app_config_provider.dart";
import "package:tailtag_mobile/core/privacy/privacy_policy.dart";
import "package:tailtag_mobile/core/ui/widgets/tailtag_button.dart";

/// The terms of use version that this build shows and accepts (#567).
///
/// It matches the server's current version. When the terms change, the
/// server version and this one rise together.
const termsOfUseVersion = 1;

/// The text of the terms of use links and agreement (#567).
abstract final class TermsOfUseStrings {
  /// The link label.
  static const termsOfUse = "Terms of use";

  /// The agreement checkbox label on the onboarding form.
  static const agree = "I agree to the Terms of use";

  /// The title of the dialog when the browser does not open.
  static const fallbackTitle = "Open the terms of use";
}

/// The terms of use page on the API host that [apiBaseUrl] names.
Uri termsOfUseUrlFor(Uri apiBaseUrl) => apiBaseUrl.resolve("/terms/");

/// The terms of use URL for this build.
final termsOfUseUrlProvider = Provider<Uri>(
  (ref) => termsOfUseUrlFor(ref.watch(appConfigProvider).apiBaseUrl),
);

/// Opens the terms of use in the browser.
Future<void> openTermsOfUse(BuildContext context, WidgetRef ref) =>
    openPolicyPage(
      context,
      ref,
      url: ref.read(termsOfUseUrlProvider),
      fallbackTitle: TermsOfUseStrings.fallbackTitle,
    );

/// A text button that opens the terms of use.
class TermsOfUseLink extends ConsumerWidget {
  /// Creates the link.
  const new({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => TailTagButton(
    label: TermsOfUseStrings.termsOfUse,
    variant: TailTagButtonVariant.secondaryText,
    onPressed: () => unawaited(openTermsOfUse(context, ref)),
  );
}
