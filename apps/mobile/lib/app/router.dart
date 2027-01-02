import "dart:async";

import "package:flutter/foundation.dart";
import "package:flutter_riverpod/flutter_riverpod.dart";
import "package:go_router/go_router.dart";
import "package:material_ui/material_ui.dart";
import "package:tailtag_mobile/app/debug/auth_proof_screen.dart";
import "package:tailtag_mobile/app/entry/account_menu.dart";
import "package:tailtag_mobile/app/entry/entry_controller.dart";
import "package:tailtag_mobile/app/entry/entry_screens.dart";
import "package:tailtag_mobile/app/entry/entry_stage.dart";
import "package:tailtag_mobile/core/conventions/convention.dart";
import "package:tailtag_mobile/core/session/section_open_signal.dart";
import "package:tailtag_mobile/core/ui/widgets/focus_ring.dart";
import "package:tailtag_mobile/features/account_access/access_flow_controller.dart";
import "package:tailtag_mobile/features/account_access/account_access_screen.dart";
import "package:tailtag_mobile/features/account_access/code_entry_screen.dart";
import "package:tailtag_mobile/features/account_access/email_entry_screen.dart";
import "package:tailtag_mobile/features/account_deletion/account_deletion_screen.dart";
import "package:tailtag_mobile/features/avatar/avatar_control.dart";
import "package:tailtag_mobile/features/avatar/avatar_controller.dart";
import "package:tailtag_mobile/features/avatar/avatar_screen.dart";
import "package:tailtag_mobile/features/catches/catch_strings.dart";
import "package:tailtag_mobile/features/catches/catches_screen.dart";
import "package:tailtag_mobile/features/catches/requests_screen.dart";
import "package:tailtag_mobile/features/catches/scan_screen.dart";
import "package:tailtag_mobile/features/conventions/convention_home_screen.dart";
import "package:tailtag_mobile/features/conventions/convention_picker_screen.dart";
import "package:tailtag_mobile/features/conventions/no_convention_home_screen.dart";
import "package:tailtag_mobile/features/conventions/show_tag_sheet.dart";
import "package:tailtag_mobile/features/fursuits/suit_detail_screen.dart";
import "package:tailtag_mobile/features/fursuits/suit_edit_screen.dart";
import "package:tailtag_mobile/features/fursuits/suit_list_screen.dart";
import "package:tailtag_mobile/features/fursuits/suit_register_screen.dart";
import "package:tailtag_mobile/features/fursuits/suit_stats_controller.dart";
import "package:tailtag_mobile/features/fursuits/suits_controller.dart";
import "package:tailtag_mobile/features/fursuits/tag_screen.dart";
import "package:tailtag_mobile/features/onboarding/onboarding_screen.dart";
import "package:tailtag_mobile/features/passkeys/passkey_screen.dart";
import "package:tailtag_mobile/features/profile/edit_profile_screen.dart";
import "package:tailtag_mobile/features/reviews/pending_summary_controller.dart";
import "package:tailtag_mobile/features/reviews/review_entries.dart";
import "package:tailtag_mobile/features/reviews/review_screen.dart";
import "package:tailtag_mobile/features/sign_in_methods/sign_in_methods_screen.dart";
import "package:tailtag_mobile/features/terms/terms_acceptance_screen.dart";

/// The route paths of the entry stages and the account-access flow.
abstract final class AppPaths {
  /// The native SDK is loading the session.
  static const restoring = "/start";

  /// The native SDK failed.
  static const recovery = "/recovery";

  /// The signed-out account screen.
  static const access = "/access";

  /// Email entry, a child of [access].
  static const email = "/access/email";

  /// Code entry after an email or passkey attempt, a child of [email].
  static const code = "/access/email/code";

  /// Code entry after a provider attempt, such as Google, a child of
  /// [access].
  static const providerCode = "/access/code";

  /// Sign-out is running.
  static const signingOut = "/signing-out";

  /// Sign-out failed.
  static const signOutFailed = "/sign-out-failed";

  /// The identity read is running.
  static const identity = "/identity";

  /// The identity read failed. It is not a child of [identity], so Back
  /// cannot show the loading screen.
  static const identityFailed = "/identity-error";

  /// The sign-in methods screen (#571).
  static const signInMethods = "/sign-in-methods";

  /// The passkey screen.
  static const passkeys = "/passkeys";

  /// The account deletion screen (#555).
  static const accountDeletion = "/account/delete";

  /// The onboarding form.
  static const onboarding = "/onboarding";

  /// The disabled-profile screen.
  static const accountUnavailable = "/account-unavailable";

  /// The terms of use acceptance screen (#567).
  static const termsAcceptance = "/terms-acceptance";

  /// The convention picker.
  static const conventionPicker = "/conventions";

  /// The home, at the selected convention or with none.
  static const home = "/";

  /// The Edit profile screen, above the picker or the home (#570).
  static const editProfile = "/account/profile";

  /// The avatar screen, above the picker or the home (#560).
  static const profilePhoto = "/account/photo";

  /// The debug-only Clerk proof screen, above the picker or the home.
  static const authProof = "/debug/auth";

  /// The suit list, above the home.
  static const suits = "/fursuits";

  /// The add form, full screen above the bar (#640).
  static const registerSuit = "/fursuits/new";

  /// The suit screen of suit [id], above the suit list.
  static String suit(int id) => "/fursuits/$id";

  /// The edit form of suit [id], full screen above the bar (#640).
  static String editSuit(int id) => "/fursuits/$id/edit";

  /// The review screen of every suit, above the suit list (#512 AC1).
  static const review = "/fursuits/review";

  /// The review screen of suit [id] only.
  static String reviewSuit(int id) => "$review?fursuit=$id";

  /// The tag screen of suit [id], full screen above the bar.
  static String suitTag(int id) => "/fursuits/$id/tag";

  /// The scanner, full screen above the bar.
  static const scan = "/scan";

  /// The collection section.
  static const catches = "/catches";

  /// The request list section.
  static const requests = "/requests";

  /// The Requests section opened directly to Received.
  static const requestsReceived = "/requests?tab=received";

  /// The Requests section opened directly to Sent.
  static const requestsSent = "/requests?tab=sent";
}

/// The bar sections of the home stage, in bar order (#511 G2).
const List<String> _sectionPaths = [
  AppPaths.home,
  AppPaths.catches,
  AppPaths.requests,
  AppPaths.suits,
];

/// Whether [location] is a suit screen, a suit's edit form, or its tag
/// screen. A suit ID must fit in an `int`.
bool _isSuitPath(String location) {
  if (location == AppPaths.suits ||
      location == AppPaths.registerSuit ||
      location == AppPaths.review) {
    return true;
  }
  final match = RegExp(r"^/fursuits/([1-9][0-9]*)(/edit|/tag)?$")
      .firstMatch(location);
  return match != null && int.tryParse(match.group(1)!) != null;
}

/// The path of the screen that [stage] shows.
String pathForStage(EntryStage stage) => switch (stage) {
  EntryRestoring() => AppPaths.restoring,
  EntryAuthRecovery() => AppPaths.recovery,
  EntrySignedOut() => AppPaths.access,
  EntrySigningOut() => AppPaths.signingOut,
  EntrySignOutFailed() => AppPaths.signOutFailed,
  EntryIdentityLoading() => AppPaths.identity,
  EntryIdentityFailed() => AppPaths.identityFailed,
  EntrySignInMethods() => AppPaths.signInMethods,
  EntryPasskeys() => AppPaths.passkeys,
  EntryAccountDeletion() => AppPaths.accountDeletion,
  EntryOnboarding() => AppPaths.onboarding,
  EntryAccountUnavailable() => AppPaths.accountUnavailable,
  EntryTermsAcceptance() => AppPaths.termsAcceptance,
  EntryConventionPicker() => AppPaths.conventionPicker,
  EntryConventionHome() => AppPaths.home,
};

/// Where [location] must go for [stage], or null when it can stay.
///
/// Each stage allows only its own screens. Any other location, including a
/// deep link to protected content, goes to the stage's screen. Code entry
/// also needs a sent code, and each code screen needs a code from its own
/// screen: the email screen, or the account screen ([viaProvider]).
@visibleForTesting
String? redirectFor(
  EntryStage stage,
  String location, {
  required bool codeSent,
  bool viaProvider = false,
}) {
  final home = pathForStage(stage);
  final allowed = switch (stage) {
    EntrySignedOut() =>
      location == AppPaths.access ||
          location == AppPaths.email ||
          (location == AppPaths.code && codeSent && !viaProvider) ||
          (location == AppPaths.providerCode && codeSent && viaProvider),
    EntryConventionHome(:final enrollment) =>
      location == home ||
          _isSuitPath(location) ||
          // A scan needs a selected convention (#653).
          (location == AppPaths.scan && enrollment != null) ||
          location == AppPaths.catches ||
          location == AppPaths.requests ||
          location == AppPaths.editProfile ||
          location == AppPaths.profilePhoto ||
          (kDebugMode && location == AppPaths.authProof),
    EntryConventionPicker() =>
      location == home ||
          location == AppPaths.editProfile ||
          location == AppPaths.profilePhoto ||
          (kDebugMode && location == AppPaths.authProof),
    _ => location == home,
  };
  if (allowed) {
    return null;
  }
  if (stage is EntrySignedOut && location == AppPaths.code) {
    return AppPaths.email;
  }
  return home;
}

/// The application router.
///
/// The entry coordinator decides the stage, and `redirect` keeps the
/// location inside that stage's screens. A stage change replaces the whole
/// navigation stack, so Back cannot reopen an earlier stage.
final routerProvider = Provider<GoRouter>((ref) {
  final refresh = ValueNotifier<EntryStage>(ref.read(entryControllerProvider));
  ref
    ..listen(entryControllerProvider, (_, next) => refresh.value = next)
    ..onDispose(refresh.dispose);

  final rootKey = GlobalKey<NavigatorState>();
  final router = GoRouter(
    navigatorKey: rootKey,
    initialLocation: pathForStage(refresh.value),
    refreshListenable: refresh,
    redirect: (context, state) {
      final flow = ref.read(accessFlowProvider);
      return redirectFor(
        refresh.value,
        state.uri.path,
        codeSent: flow.codeSent,
        // The email screen runs the passkey attempt, so its code opens
        // above that screen.
        viaProvider: flow.codeProvider?.isProvider ?? false,
      );
    },
    routes: [
      GoRoute(
        path: AppPaths.restoring,
        builder: (context, state) =>
            const EntryLoadingScreen(label: EntryStrings.restoring),
      ),
      GoRoute(
        path: AppPaths.recovery,
        builder: (context, state) => const AuthRecoveryScreen(),
      ),
      GoRoute(
        path: AppPaths.access,
        builder: (context, state) => Consumer(
          builder: (context, ref, _) {
            final stage = ref.watch(entryControllerProvider);
            return AccountAccessScreen(
              onChoose: () => context.go(AppPaths.email),
              onProviderCode: () => context.go(AppPaths.providerCode),
              accountDeleted: stage is EntrySignedOut && stage.accountDeleted,
            );
          },
        ),
        routes: [
          GoRoute(
            path: "code",
            builder: (context, state) =>
                CodeEntryScreen(onLeave: () => context.go(AppPaths.access)),
          ),
          GoRoute(
            path: "email",
            builder: (context, state) =>
                EmailEntryScreen(onCodeSent: () => context.go(AppPaths.code)),
            routes: [
              GoRoute(
                path: "code",
                builder: (context, state) =>
                    CodeEntryScreen(onLeave: () => context.go(AppPaths.email)),
              ),
            ],
          ),
        ],
      ),
      GoRoute(
        path: AppPaths.signingOut,
        builder: (context, state) =>
            const EntryLoadingScreen(label: EntryStrings.signingOut),
      ),
      GoRoute(
        path: AppPaths.signOutFailed,
        builder: (context, state) => const SignOutFailedScreen(),
      ),
      GoRoute(
        path: AppPaths.identity,
        builder: (context, state) => EntryLoadingScreen(
          label: EntryStrings.loadingAccount,
          onSignOut: ref.read(entryControllerProvider.notifier).signOut,
        ),
      ),
      GoRoute(
        path: AppPaths.identityFailed,
        builder: (context, state) => const IdentityFailedScreen(),
      ),
      GoRoute(
        path: AppPaths.signInMethods,
        builder: (context, state) {
          final entry = ref.read(entryControllerProvider.notifier);
          return SignInMethodsScreen(
            onClose: entry.closeSignInMethods,
            onOpenPasskeys: entry.openPasskeys,
          );
        },
      ),
      GoRoute(
        path: AppPaths.passkeys,
        builder: (context, state) {
          final entry = ref.read(entryControllerProvider.notifier);
          return PasskeyScreen(
            onClose: entry.closePasskeys,
            onSignOut: entry.signOut,
          );
        },
      ),
      GoRoute(
        path: AppPaths.accountDeletion,
        builder: (context, state) {
          final entry = ref.read(entryControllerProvider.notifier);
          return AccountDeletionScreen(
            onClose: entry.closeAccountDeletion,
            onDeleted: entry.finishDeletedAccount,
          );
        },
      ),
      GoRoute(
        path: AppPaths.onboarding,
        builder: (context, state) => Consumer(
          builder: (context, ref, _) {
            final entry = ref.read(entryControllerProvider.notifier);
            return OnboardingScreen(
              onResolved: entry.acceptProfile,
              // The avatar feature owns the control. Continue waits for its
              // upload (#560 G3).
              avatarControlBuilder: ({required enabled}) =>
                  AvatarControl(enabled: enabled),
              avatarBusy: ref.watch(
                avatarControllerProvider.select((state) => state.busy),
              ),
              accountMenuBuilder: ({required canLeave}) => AccountMenuButton(
                onOpenSignInMethods: canLeave ? entry.openSignInMethods : null,
                onDeleteAccount: canLeave ? entry.openAccountDeletion : null,
                onSignOut: entry.signOut,
              ),
            );
          },
        ),
      ),
      GoRoute(
        path: AppPaths.accountUnavailable,
        builder: (context, state) => const AccountUnavailableScreen(),
      ),
      GoRoute(
        path: AppPaths.termsAcceptance,
        builder: (context, state) => Consumer(
          builder: (context, ref, _) {
            final entry = ref.read(entryControllerProvider.notifier);
            return TermsAcceptanceScreen(
              onResolved: entry.acceptProfile,
              accountMenuBuilder: ({required canLeave}) => AccountMenuButton(
                onOpenSignInMethods: canLeave ? entry.openSignInMethods : null,
                onDeleteAccount: canLeave ? entry.openAccountDeletion : null,
                onSignOut: entry.signOut,
              ),
              onSignOut: entry.signOut,
            );
          },
        ),
      ),
      GoRoute(
        path: AppPaths.conventionPicker,
        builder: (context, state) {
          final entry = ref.read(entryControllerProvider.notifier);
          final stage = ref.read(entryControllerProvider);
          final profile = stage is EntryConventionPicker ? stage.profile : null;
          return ConventionPickerScreen(
            onEntered: entry.acceptSelection,
            onIneligible: entry.acceptIneligibleProfile,
            onClose: entry.closeConventionPicker,
            accountMenuBuilder: ({required canLeave}) => AccountMenuButton(
              profile: profile,
              onOpenEditProfile: () => context.push(AppPaths.editProfile),
              onOpenProfilePhoto: () => context.push(AppPaths.profilePhoto),
              onOpenSignInMethods: canLeave ? entry.openSignInMethods : null,
              onDeleteAccount: canLeave ? entry.openAccountDeletion : null,
              onSignOut: entry.signOut,
              onOpenAuthProof: kDebugMode
                  ? () => context.push(AppPaths.authProof)
                  : null,
            ),
          );
        },
      ),
      // The home stage: four sections with a bottom navigation
      // bar. Each section keeps its own stack (#511 AC1, AC2).
      StatefulShellRoute.indexedStack(
        builder: (context, state, shell) => _HomeShell(shell: shell),
        branches: [
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppPaths.home,
                builder: (context, state) => _ConventionHomeRoute(
                  onOpenAuthProof: kDebugMode
                      ? () => context.push(AppPaths.authProof)
                      : null,
                ),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppPaths.catches,
                builder: (context, state) => _SuitsRoute(
                  builder: (convention) => CatchesScreen(
                    convention: convention,
                    onScan: () => context.push(AppPaths.scan),
                  ),
                ),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppPaths.requests,
                builder: (context, state) {
                  final requestedTab =
                      switch (state.uri.queryParameters["tab"]) {
                        "received" => RequestsTab.received,
                        "sent" => RequestsTab.sent,
                        _ => null,
                      };
                  return _SuitsRoute(
                    builder: (convention) => RequestsScreen(
                      convention: convention,
                      requestedTab: requestedTab,
                      onSelectTab: (tab) => context.go(
                        tab == RequestsTab.received
                            ? AppPaths.requestsReceived
                            : AppPaths.requestsSent,
                      ),
                      onScan: () => context.push(AppPaths.scan),
                      onReloadHome: ref
                          .read(entryControllerProvider.notifier)
                          .refreshHome,
                    ),
                  );
                },
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppPaths.suits,
                builder: (context, state) => _SuitsRoute(
                  builder: (convention) => SuitListScreen(
                    convention: convention,
                    onOpenSuit: (id) => context.push(AppPaths.suit(id)),
                    onOpenTag: (id) => context.push(AppPaths.suitTag(id)),
                    onRegister: () => context.push(AppPaths.registerSuit),
                  ),
                ),
                routes: [
                  // Before ":id", so "review" never reads as a suit ID.
                  GoRoute(
                    path: "review",
                    builder: (context, state) => _SuitsRoute(
                      builder: (convention) => ReviewScreen(
                        convention: convention,
                        fursuitId: int.tryParse(
                          state.uri.queryParameters["fursuit"] ?? "",
                        ),
                        onReloadHome: ref
                            .read(entryControllerProvider.notifier)
                            .refreshHome,
                      ),
                    ),
                  ),
                  // The add and edit forms cover the bar (#640 G7).
                  GoRoute(
                    path: "new",
                    parentNavigatorKey: rootKey,
                    builder: (context, state) => _SuitsRoute(
                      builder: (convention) => SuitRegisterScreen(
                        onCreated: (fursuit) {
                          ref
                              .read(
                                suitsControllerProvider(convention?.id)
                                    .notifier,
                              )
                              .created(fursuit);
                          context.pushReplacement(AppPaths.suit(fursuit.id));
                        },
                        onOutcomeUnknown: () => ref
                            .read(
                              suitsControllerProvider(convention?.id).notifier,
                            )
                            .createOutcomeUnknown(),
                      ),
                    ),
                  ),
                  GoRoute(
                    path: ":id",
                    builder: (context, state) {
                      final id = int.parse(state.pathParameters["id"]!);
                      return _SuitsRoute(
                        builder: (convention) => SuitDetailScreen(
                          convention: convention,
                          fursuitId: id,
                          onEdit: () => context.push(AppPaths.editSuit(id)),
                          onOpenTag: () => context.push(AppPaths.suitTag(id)),
                          onOpenReview: () =>
                              context.push(AppPaths.reviewSuit(id)),
                        ),
                      );
                    },
                    routes: [
                      GoRoute(
                        path: "edit",
                        parentNavigatorKey: rootKey,
                        builder: (context, state) {
                          final id = int.parse(state.pathParameters["id"]!);
                          return _SuitsRoute(
                            builder: (convention) => SuitEditScreen(
                              convention: convention,
                              fursuitId: id,
                              onSaved: () => context.pop(),
                            ),
                          );
                        },
                      ),
                      // The large QR code needs the whole screen (#511 G15).
                      GoRoute(
                        path: "tag",
                        parentNavigatorKey: rootKey,
                        builder: (context, state) {
                          final id = int.parse(state.pathParameters["id"]!);
                          return _SuitsRoute(
                            builder: (convention) => TagScreen(
                              convention: convention,
                              fursuitId: id,
                              onManageSuit: () => context.go(AppPaths.suit(id)),
                            ),
                          );
                        },
                      ),
                    ],
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
      // The scanner needs the whole screen (#511 G15).
      GoRoute(
        path: AppPaths.scan,
        builder: (context, state) => _ScanRoute(
          builder: (convention) => ScanScreen(
            convention: convention,
            onOpenRequests: () => context.go(AppPaths.requestsSent),
            onOpenCatches: () => context.go(AppPaths.catches),
            onReloadHome: ref
                .read(entryControllerProvider.notifier)
                .refreshHome,
            // This does not finish the push that opened the scanner, so it
            // tells the home itself.
            onClose: () {
              context.go(AppPaths.home);
              ref
                  .read(sectionOpenSignalProvider(OpenSection.home).notifier)
                  .fire();
            },
          ),
        ),
      ),
      // The Edit profile screen covers the bar of the home (#570 G5).
      GoRoute(
        path: AppPaths.editProfile,
        builder: (context, state) => Consumer(
          builder: (context, ref, _) {
            final stage = ref.watch(entryControllerProvider);
            return EditProfileScreen(
              onChangePhoto: () => context.push(AppPaths.profilePhoto),
              profile: switch (stage) {
                EntryConventionPicker(:final profile) => profile,
                EntryConventionHome(:final profile) => profile,
                _ => null,
              },
              onProfileUpdated: (scope, profile) {
                final entry = ref.read(entryControllerProvider.notifier);
                if (context.canPop()) {
                  context.pop();
                }
                entry.acceptProfileUpdate(scope, profile);
              },
            );
          },
        ),
      ),
      // The avatar screen covers the bar of the home (#560 G4).
      GoRoute(
        path: AppPaths.profilePhoto,
        builder: (context, state) => Consumer(
          builder: (context, ref, _) {
            final stage = ref.watch(entryControllerProvider);
            return AvatarScreen(
              profile: switch (stage) {
                EntryConventionPicker(:final profile) => profile,
                EntryConventionHome(:final profile) => profile,
                _ => null,
              },
              onProfileUpdated: ref
                  .read(entryControllerProvider.notifier)
                  .acceptProfileUpdate,
            );
          },
        ),
      ),
      if (kDebugMode)
        GoRoute(
          path: AppPaths.authProof,
          builder: (context, state) => const AuthProofScreen(),
        ),
    ],
  );
  ref.onDispose(router.dispose);
  return router;
});

/// The bar of the home stage and the shown section.
class _HomeShell extends ConsumerWidget {
  const new({required this.shell});

  final StatefulNavigationShell shell;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pendingState = ref.watch(pendingSummaryProvider);
    final pendingCount = pendingState.summary?.pendingCount ?? 0;
    final showBadge = pendingState.available && pendingCount > 0;
    return Scaffold(
      body: FocusTraversalGroup(child: shell),
      bottomNavigationBar: FocusTraversalGroup(
        child: NavigationBar(
          key: const Key("home-bar"),
          selectedIndex: shell.currentIndex,
          labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
          onDestinationSelected: (index) {
            final path = _sectionPaths[index];
            final opened = index != shell.currentIndex;
            shell.goBranch(
              index,
              // Requests keeps its tab itself. Without the tab of an old link
              // in the path, the same link can select its tab again.
              initialLocation: !opened || path == AppPaths.requests,
            );
            _readOnOpen(ref, path);
            if (opened && path == AppPaths.requests) {
              ref
                  .read(
                    sectionOpenSignalProvider(OpenSection.requestsReturned)
                        .notifier,
                  )
                  .fire();
            }
            if (path == AppPaths.home) {
              // The status of the convention can change too.
              unawaited(
                ref.read(entryControllerProvider.notifier).refreshHome(),
              );
            }
          },
          destinations: [
            const FocusRing(
              child: NavigationDestination(
                key: Key("nav-home"),
                icon: Icon(Icons.home_outlined),
                selectedIcon: Icon(Icons.home),
                label: CatchStrings.navHome,
              ),
            ),
            const FocusRing(
              child: NavigationDestination(
                key: Key("nav-catches"),
                icon: Icon(Icons.collections_bookmark_outlined),
                selectedIcon: Icon(Icons.collections_bookmark),
                label: CatchStrings.navCatches,
              ),
            ),
            FocusRing(
              child: NavigationDestination(
                key: const Key("nav-requests"),
                icon: _RequestsIcon(
                  badgeKey: const Key("nav-requests-badge"),
                  icon: Icons.inbox_outlined,
                  count: showBadge ? pendingCount : 0,
                ),
                selectedIcon: _RequestsIcon(
                  icon: Icons.inbox,
                  count: showBadge ? pendingCount : 0,
                ),
                label: CatchStrings.navRequests,
              ),
            ),
            const FocusRing(
              child: NavigationDestination(
                key: Key("nav-suits"),
                icon: Icon(Icons.pets_outlined),
                selectedIcon: Icon(Icons.pets),
                label: CatchStrings.navSuits,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The Requests icon with the count of requests that wait, or no badge at 0.
class _RequestsIcon extends StatelessWidget {
  const new({required this.icon, required this.count, this.badgeKey});

  final IconData icon;
  final int count;
  final Key? badgeKey;

  @override
  Widget build(BuildContext context) => MediaQuery.withClampedTextScaling(
    // A larger badge covers the icon, which does not grow (#637 G16). The
    // screen reader still reads the count.
    maxScaleFactor: 1,
    child: Badge.count(
      key: badgeKey,
      count: count,
      maxCount: 99,
      isLabelVisible: count > 0,
      child: Icon(icon),
    ),
  );
}

/// A section that stays alive in the bar reads again each time it opens
/// (#511 AC25, AC29; #572; #637 G9). A new section reads when its screen
/// starts.
void _readOnOpen(WidgetRef ref, String path) {
  if (ref.read(entryControllerProvider) is! EntryConventionHome) {
    return;
  }
  void fire(OpenSection section) =>
      ref.read(sectionOpenSignalProvider(section).notifier).fire();
  void readPendingSummary() {
    if (ref.read(pendingSummaryProvider.exists)) {
      unawaited(ref.read(pendingSummaryProvider.notifier).read());
    }
  }

  switch (path) {
    case AppPaths.home:
      fire(OpenSection.home);
    case AppPaths.suits:
      readPendingSummary();
      // An approval in another section can add a catch to a suit.
      if (ref.read(suitStatsProvider.exists)) {
        unawaited(ref.read(suitStatsProvider.notifier).read());
      }
    case AppPaths.catches:
      fire(OpenSection.catches);
    case AppPaths.requests:
      readPendingSummary();
      fire(OpenSection.requests);
  }
}

/// Gives a screen of the home stage the selected convention, or null when
/// none is selected (#653).
class _SuitsRoute extends ConsumerWidget {
  const new({required this.builder});

  final Widget Function(Convention? convention) builder;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final stage = ref.watch(entryControllerProvider);
    if (stage is! EntryConventionHome) {
      return const EntryLoadingScreen(label: EntryStrings.loadingAccount);
    }
    return builder(stage.enrollment?.convention);
  }
}

/// Gives the scanner the selected convention. A scan needs one, so the scanner
/// closes to the home when the selection goes away (#653).
class _ScanRoute extends ConsumerWidget {
  const new({required this.builder});

  final Widget Function(Convention convention) builder;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // The router redirects only the location below a pushed screen, so it
    // does not close an open scanner.
    ref.listen(entryControllerProvider, (_, next) {
      if (next is EntryConventionHome && next.enrollment == null) {
        context.go(AppPaths.home);
      }
    });
    return _SuitsRoute(
      builder: (convention) => convention == null
          ? const EntryLoadingScreen(label: EntryStrings.loadingAccount)
          : builder(convention),
    );
  }
}

/// Opens the bar section [path] from the home.
void _openSection(BuildContext context, WidgetRef ref, String path) {
  context.go(path);
  _readOnOpen(ref, path);
}

/// Gives the home screen the state of its stage.
class _ConventionHomeRoute extends ConsumerWidget {
  const new({required this.onOpenAuthProof});

  final VoidCallback? onOpenAuthProof;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final stage = ref.watch(entryControllerProvider);
    if (stage is! EntryConventionHome) {
      return const EntryLoadingScreen(label: EntryStrings.loadingAccount);
    }
    final entry = ref.read(entryControllerProvider.notifier);
    final accountMenu = AccountMenuButton(
      profile: stage.profile,
      onOpenEditProfile: () => context.push(AppPaths.editProfile),
      onOpenProfilePhoto: () => context.push(AppPaths.profilePhoto),
      onOpenSignInMethods: entry.openSignInMethods,
      onDeleteAccount: entry.openAccountDeletion,
      onSignOut: entry.signOut,
      onOpenAuthProof: onOpenAuthProof,
    );
    final enrollment = stage.enrollment;
    if (enrollment == null) {
      return NoConventionHomeScreen(
        refreshing: stage.refreshing,
        refreshFailure: stage.refreshFailure,
        apiAccess: stage.apiAccess,
        onChooseConvention: entry.openConventionPicker,
        onRefresh: entry.refreshHome,
        accountMenu: accountMenu,
      );
    }
    return ConventionHomeScreen(
      enrollment: enrollment,
      refreshing: stage.refreshing,
      refreshFailure: stage.refreshFailure,
      apiAccess: stage.apiAccess,
      onChangeConvention: entry.openConventionPicker,
      onRefresh: entry.refreshHome,
      // The scanner can add a catch, so the home reads again after it.
      onScan: () => unawaited(
        context.push<void>(AppPaths.scan).then((_) {
          if (context.mounted) {
            _readOnOpen(ref, AppPaths.home);
          }
        }),
      ),
      onSeeAllCatches: () => _openSection(context, ref, AppPaths.catches),
      onSeeAllSuits: () => _openSection(context, ref, AppPaths.suits),
      onOpenSuit: (id) => context.go(AppPaths.suit(id)),
      onAddSuit: () => context.push(AppPaths.registerSuit),
      onShowMyTag: () => unawaited(
        showMyTailTagSheet(
          context,
          convention: enrollment.convention,
          onOpenTag: (id) => context.push(AppPaths.suitTag(id)),
          onRegister: () => context.push(AppPaths.registerSuit),
        ),
      ),
      reviewEntry: ReviewEntry.home(
        onOpen: () {
          ref
              .read(
                sectionOpenSignalProvider(OpenSection.requestsReceived)
                    .notifier,
              )
              .fire();
          context.go(AppPaths.requestsReceived);
        },
        onIneligible: entry.refreshHome,
      ),
      accountMenu: accountMenu,
    );
  }
}
