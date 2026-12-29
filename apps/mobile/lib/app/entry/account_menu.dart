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

  /// Opens the Edit profile screen, or null to hide the pencil (#570). Only the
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
      // The sheet takes the height of its items, so the last ones show without
      // a scroll on most phones.
      isScrollControlled: true,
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

/// The sheet that [AccountMenuButton] opens (#641).
///
/// The player comes first, and a press there opens Edit profile. Then come the
/// "Account" and "About" groups, and "Sign out" and "Delete account" last. An
/// item with no callback does not show, except the two that wait while the
/// screen below is busy.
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
    final reportCode = ReportCodeScope.maybeOf(context);
    final error = Theme.of(context).colorScheme.error;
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
            // A home or picker with no loaded profile still offers the edit.
            if (profile != null || onOpenEditProfile != null)
              _IdentityRow(profile: profile, onEdit: onOpenEditProfile),
            const _GroupLabel(EntryStrings.accountGroup),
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
            const _GroupLabel(EntryStrings.aboutGroup),
            FocusRing(
              child: ListTile(
                key: const Key("entry-privacy-policy"),
                leading: const Icon(Icons.privacy_tip_outlined),
                title: const Text(PrivacyPolicyStrings.privacyPolicy),
                onTap: () => unawaited(openPrivacyPolicy(context, ref)),
              ),
            ),
            if (reportCode != null)
              ListTile(
                key: const Key("entry-report-code"),
                leading: const Icon(Icons.support_outlined),
                title: SelectableText(ReportCodeStrings.line(reportCode)),
              ),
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
            if (onOpenAuthProof != null)
              FocusRing(
                child: ListTile(
                  key: const Key("entry-auth-proof"),
                  leading: const Icon(Icons.bug_report_outlined),
                  title: const Text(ConventionStrings.authProof),
                  onTap: onOpenAuthProof,
                ),
              ),
            const Divider(height: TokenSpacing.lg),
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
                leading: Icon(Icons.delete_forever_outlined, color: error),
                title: Text(
                  EntryStrings.deleteAccount,
                  style: TextStyle(color: error),
                ),
                enabled: onDeleteAccount != null,
                onTap: onDeleteAccount,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The player's photo, display name, and handle. A press opens Edit profile
/// when [onEdit] is not null, and a pencil then shows.
class _IdentityRow extends StatelessWidget {
  const new({required this.profile, required this.onEdit});

  final PlayerProfile? profile;
  final VoidCallback? onEdit;

  @override
  Widget build(BuildContext context) {
    final displayName = profile?.displayName?.trim() ?? "";
    final handle = profile?.handle?.trim() ?? "";
    final names = [
      if (displayName.isNotEmpty) displayName,
      if (handle.isNotEmpty) "@$handle",
    ];
    return FocusRing(
      child: ListTile(
        key: const Key("account-sheet-identity"),
        leading: TailTagAvatar(
          name: displayName.isNotEmpty ? displayName : handle,
          kind: AvatarKind.player,
          imageUrl: profile?.avatarUrl?.toString(),
        ),
        title: Text(
          names.firstOrNull ?? EditProfileStrings.editProfile,
          style: Theme.of(context).textTheme.titleMedium,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        subtitle: names.length > 1 ? Text(names.last) : null,
        trailing: onEdit == null
            ? null
            : Icon(
                Icons.edit_outlined,
                key: const Key("entry-edit-profile"),
                // The screen reader reads it after the names.
                semanticLabel: names.isEmpty
                    ? null
                    : EditProfileStrings.editProfile,
              ),
        onTap: onEdit,
      ),
    );
  }
}

/// The small gray label above a group of items.
class _GroupLabel extends StatelessWidget {
  const new(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      // The label lines up with the icons of the rows.
      padding: const EdgeInsets.fromLTRB(
        TokenSpacing.lg,
        TokenSpacing.md,
        TokenSpacing.lg,
        TokenSpacing.xs,
      ),
      child: Semantics(
        header: true,
        child: Text(
          text,
          style: theme.textTheme.labelMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}
