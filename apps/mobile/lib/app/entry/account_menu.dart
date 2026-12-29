import "dart:async";

import "package:flutter_riverpod/flutter_riverpod.dart";
import "package:material_ui/material_ui.dart";
import "package:tailtag_mobile/app/entry/entry_screens.dart";
import "package:tailtag_mobile/core/diagnostics/diagnostics_setup.dart";
import "package:tailtag_mobile/core/diagnostics/report_code.dart";
import "package:tailtag_mobile/core/privacy/privacy_policy.dart";
import "package:tailtag_mobile/core/session/player_profile.dart";
import "package:tailtag_mobile/core/ui/tokens.dart";
import "package:tailtag_mobile/core/ui/widgets/focus_ring.dart";
import "package:tailtag_mobile/core/ui/widgets/tailtag_avatar.dart";
import "package:tailtag_mobile/features/avatar/avatar_strings.dart";
import "package:tailtag_mobile/features/conventions/convention_strings.dart";
import "package:tailtag_mobile/features/profile/edit_profile_strings.dart";

/// The top app bar trigger that opens the account actions sheet.
///
/// Shows the player's avatar when [profile] carries identity details, or a
/// neutral account icon before onboarding or during recovery.
class AccountMenuButton extends StatelessWidget {
  /// Creates the button.
  const new({
    required this.onOpenSignInMethods,
    required this.onSignOut,
    this.onDeleteAccount,
    this.onOpenEditProfile,
    this.onOpenProfilePhoto,
    this.profile,
    this.onOpenAuthProof,
    super.key,
  });

  /// The player's loaded profile, or null when unavailable.
  final PlayerProfile? profile;

  /// Opens the sign-in methods screen, or null when leaving the screen is
  /// disabled (#571).
  final VoidCallback? onOpenSignInMethods;

  /// Signs out.
  final VoidCallback onSignOut;

  /// Opens the account deletion screen, or null when leaving the screen is
  /// disabled (#555).
  final VoidCallback? onDeleteAccount;

  /// Opens the Edit profile screen, or null to hide the item (#570). Only the
  /// convention picker and the home pass it.
  final VoidCallback? onOpenEditProfile;

  /// Opens the avatar screen, or null to hide the item (#560). Only the
  /// convention picker and the home pass it.
  final VoidCallback? onOpenProfilePhoto;

  /// Opens the debug proof screen in debug builds, or null.
  final VoidCallback? onOpenAuthProof;

  bool get _hasIdentity {
    final current = profile;
    if (current == null) {
      return false;
    }
    return (current.displayName?.trim().isNotEmpty ?? false) ||
        (current.handle?.trim().isNotEmpty ?? false) ||
        current.avatarUrl != null;
  }

  Future<void> _openSheet(BuildContext context) async {
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      builder: (sheetContext) => _AccountSheet(
        profile: _hasIdentity ? profile : null,
        onOpenEditProfile: onOpenEditProfile == null
            ? null
            : () {
                Navigator.of(sheetContext).pop();
                onOpenEditProfile!();
              },
        onOpenProfilePhoto: onOpenProfilePhoto == null
            ? null
            : () {
                Navigator.of(sheetContext).pop();
                onOpenProfilePhoto!();
              },
        onOpenSignInMethods: onOpenSignInMethods == null
            ? null
            : () {
                Navigator.of(sheetContext).pop();
                onOpenSignInMethods!();
              },
        onSignOut: () {
          Navigator.of(sheetContext).pop();
          onSignOut();
        },
        onDeleteAccount: onDeleteAccount == null
            ? null
            : () {
                Navigator.of(sheetContext).pop();
                onDeleteAccount!();
              },
        onOpenAuthProof: onOpenAuthProof == null
            ? null
            : () {
                Navigator.of(sheetContext).pop();
                onOpenAuthProof!();
              },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final current = profile;
    if (_hasIdentity && current != null) {
      return IconButton(
        key: const Key("account-menu"),
        tooltip: EntryStrings.account,
        padding: const EdgeInsets.all(TokenSpacing.xs),
        constraints: const BoxConstraints.tightFor(
          width: TokenSize.minTarget,
          height: TokenSize.minTarget,
        ),
        onPressed: () => unawaited(_openSheet(context)),
        icon: TailTagAvatar(
          name: current.displayName ?? current.handle ?? "",
          kind: AvatarKind.player,
          imageUrl: current.avatarUrl?.toString(),
        ),
      );
    }
    return IconButton(
      key: const Key("account-menu"),
      tooltip: EntryStrings.account,
      icon: const Icon(Icons.account_circle_outlined),
      onPressed: () => unawaited(_openSheet(context)),
    );
  }
}

class _AccountSheet extends ConsumerWidget {
  const new({
    required this.profile,
    required this.onOpenEditProfile,
    required this.onOpenProfilePhoto,
    required this.onOpenSignInMethods,
    required this.onSignOut,
    required this.onDeleteAccount,
    required this.onOpenAuthProof,
  });

  final PlayerProfile? profile;
  final VoidCallback? onOpenEditProfile;
  final VoidCallback? onOpenProfilePhoto;
  final VoidCallback? onOpenSignInMethods;
  final VoidCallback onSignOut;
  final VoidCallback? onDeleteAccount;
  final VoidCallback? onOpenAuthProof;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final current = profile;
    final displayName = current?.displayName?.trim();
    final handle = current?.handle?.trim();
    final reportCode = ReportCodeScope.maybeOf(context);
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(
          TokenSpacing.sm,
          0,
          TokenSpacing.sm,
          TokenSpacing.lg,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (current != null) ...[
              ListTile(
                key: const Key("account-sheet-identity"),
                leading: TailTagAvatar(
                  name: displayName ?? handle ?? "",
                  kind: AvatarKind.player,
                  imageUrl: current.avatarUrl?.toString(),
                ),
                title: Text(
                  displayName != null && displayName.isNotEmpty
                      ? displayName
                      : "@${handle ?? ""}",
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle:
                    displayName != null &&
                        displayName.isNotEmpty &&
                        handle != null &&
                        handle.isNotEmpty
                    ? Text("@$handle")
                    : null,
              ),
              const Divider(height: TokenSpacing.md),
            ],
            if (onOpenEditProfile != null)
              FocusRing(
                child: ListTile(
                  key: const Key("entry-edit-profile"),
                  leading: const Icon(Icons.edit_outlined),
                  title: const Text(EditProfileStrings.editProfile),
                  onTap: onOpenEditProfile,
                ),
              ),
            if (onOpenProfilePhoto != null)
              FocusRing(
                child: ListTile(
                  key: const Key("entry-profile-photo"),
                  leading: const Icon(Icons.add_a_photo_outlined),
                  title: const Text(AvatarStrings.profilePhoto),
                  onTap: onOpenProfilePhoto,
                ),
              ),
            FocusRing(
              child: ListTile(
                key: const Key("entry-sign-in-methods"),
                leading: const Icon(Icons.key_outlined),
                title: const Text(EntryStrings.signInMethods),
                enabled: onOpenSignInMethods != null,
                onTap: onOpenSignInMethods,
              ),
            ),
            FocusRing(
              child: ListTile(
                key: const Key("entry-privacy-policy"),
                leading: const Icon(Icons.privacy_tip_outlined),
                title: const Text(PrivacyPolicyStrings.privacyPolicy),
                onTap: () => unawaited(openPrivacyPolicy(context, ref)),
              ),
            ),
            FocusRing(
              child: ListTile(
                key: const Key("entry-sign-out"),
                leading: const Icon(Icons.logout_outlined),
                title: const Text(EntryStrings.signOut),
                onTap: onSignOut,
              ),
            ),
            FocusRing(
              child: ListTile(
                key: const Key("entry-delete-account"),
                leading: Icon(
                  Icons.delete_forever_outlined,
                  color: Theme.of(context).colorScheme.error,
                ),
                title: Text(
                  EntryStrings.deleteAccount,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
                enabled: onDeleteAccount != null,
                onTap: onDeleteAccount,
              ),
            ),
            if (reportCode != null) ...[
              const Divider(height: TokenSpacing.md),
              ListTile(
                key: const Key("entry-report-code"),
                leading: const Icon(Icons.support_outlined),
                title: SelectableText(ReportCodeStrings.line(reportCode)),
              ),
            ],
            if (diagnosticsTestErrorEnabled)
              FocusRing(
                child: ListTile(
                  key: const Key("entry-send-test-error"),
                  leading: const Icon(Icons.error_outline),
                  title: const Text(ReportCodeStrings.sendTestError),
                  // An unhandled error, so that diagnostics report it as a
                  // crash. Only local release builds with the test define
                  // show this item (#581).
                  onTap: () =>
                      throw StateError("TailTag diagnostics test error"),
                ),
              ),
            if (onOpenAuthProof != null) ...[
              const Divider(height: TokenSpacing.md),
              FocusRing(
                child: ListTile(
                  key: const Key("entry-auth-proof"),
                  leading: const Icon(Icons.bug_report_outlined),
                  title: const Text(ConventionStrings.authProof),
                  onTap: onOpenAuthProof,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
