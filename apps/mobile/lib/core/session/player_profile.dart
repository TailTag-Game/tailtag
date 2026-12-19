/// The signed-in player's TailTag profile, as the server reports it.
///
/// Every value comes from the server. The app derives no completion or
/// eligibility state of its own.
final class PlayerProfile {
  /// Creates a profile from server values.
  const new({
    required this.onboardingComplete,
    required this.isEnabled,
    this.termsAcceptanceRequired = false,
    this.handle,
    this.displayName,
    this.avatarUrl,
    this.handleChangeAvailableAt,
  });

  /// The unique handle, or null before onboarding.
  final String? handle;

  /// The display name, or null before onboarding.
  final String? displayName;

  /// The avatar address, or null when the player has no avatar.
  final Uri? avatarUrl;

  /// Whether the server reports that onboarding is complete.
  final bool onboardingComplete;

  /// Whether the server allows this player to take part.
  final bool isEnabled;

  /// When the handle can change next (UTC), or null when allowed now (#570).
  final DateTime? handleChangeAvailableAt;

  /// Whether the server reports that the player has not accepted the current
  /// terms of use (#567).
  final bool termsAcceptanceRequired;
}
