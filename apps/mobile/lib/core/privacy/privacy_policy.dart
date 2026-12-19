import "dart:async";

import "package:flutter_riverpod/flutter_riverpod.dart";
import "package:material_ui/material_ui.dart";
import "package:tailtag_mobile/core/config/app_config_provider.dart";
import "package:tailtag_mobile/core/ui/tokens.dart";
import "package:tailtag_mobile/core/ui/widgets/tailtag_button.dart";
import "package:url_launcher/url_launcher.dart";

/// The text of the privacy policy links (#562).
abstract final class PrivacyPolicyStrings {
  /// The link label.
  static const privacyPolicy = "Privacy policy";

  /// The title of the dialog when the browser does not open.
  static const fallbackTitle = "Open the privacy policy";

  /// The body of the dialog when the browser does not open.
  static const fallbackBody =
      "TailTag could not open your browser. Copy this address into a browser:";

  /// Closes the dialog.
  static const close = "Close";
}

/// The privacy policy page on the API host that [apiBaseUrl] names.
///
/// Each build opens the page on its own API host, so a Development build
/// opens the Development page.
Uri privacyPolicyUrlFor(Uri apiBaseUrl) => apiBaseUrl.resolve("/privacy/");

/// The privacy policy URL for this build.
final privacyPolicyUrlProvider = Provider<Uri>(
  (ref) => privacyPolicyUrlFor(ref.watch(appConfigProvider).apiBaseUrl),
);

/// Opens a web page outside the app.
abstract interface class LinkOpener {
  /// Opens [url] in the system browser. Returns false when it cannot.
  Future<bool> open(Uri url);
}

/// Opens links with `url_launcher` in the system browser.
final class UrlLauncherLinkOpener implements LinkOpener {
  @override
  Future<bool> open(Uri url) async {
    try {
      return await launchUrl(url, mode: LaunchMode.externalApplication);
    } on Exception {
      return false;
    }
  }
}

/// The link opener. Tests replace the system browser with a fake.
final linkOpenerProvider = Provider<LinkOpener>(
  (ref) => UrlLauncherLinkOpener(),
);

/// Opens the privacy policy in the browser.
///
/// When the browser does not open, a dialog shows the address as selectable
/// text.
Future<void> openPrivacyPolicy(BuildContext context, WidgetRef ref) =>
    openPolicyPage(
      context,
      ref,
      url: ref.read(privacyPolicyUrlProvider),
      fallbackTitle: PrivacyPolicyStrings.fallbackTitle,
    );

/// Opens a policy page at [url] in the browser.
///
/// When the browser does not open, a dialog titled [fallbackTitle] shows the
/// address as selectable text.
Future<void> openPolicyPage(
  BuildContext context,
  WidgetRef ref, {
  required Uri url,
  required String fallbackTitle,
}) async {
  final opened = await ref.read(linkOpenerProvider).open(url);
  if (opened || !context.mounted) {
    return;
  }
  await showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(fallbackTitle),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(PrivacyPolicyStrings.fallbackBody),
          const SizedBox(height: TokenSpacing.sm),
          SelectableText(
            url.toString(),
            key: const Key("privacy-policy-fallback-url"),
          ),
        ],
      ),
      actions: [
        TailTagButton(
          key: const Key("privacy-policy-fallback-close"),
          label: PrivacyPolicyStrings.close,
          variant: TailTagButtonVariant.secondaryText,
          onPressed: () => Navigator.of(context).pop(),
        ),
      ],
    ),
  );
}

/// A text button that opens the privacy policy.
class PrivacyPolicyLink extends ConsumerWidget {
  /// Creates the link.
  const new({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => TailTagButton(
    label: PrivacyPolicyStrings.privacyPolicy,
    variant: TailTagButtonVariant.secondaryText,
    onPressed: () => unawaited(openPrivacyPolicy(context, ref)),
  );
}
