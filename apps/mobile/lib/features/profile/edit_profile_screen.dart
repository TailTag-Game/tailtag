import "dart:async";

import "package:flutter_riverpod/flutter_riverpod.dart";
import "package:material_ui/material_ui.dart";
import "package:tailtag_mobile/core/session/player_profile.dart";
import "package:tailtag_mobile/core/session/player_scope.dart";
import "package:tailtag_mobile/core/session/profile_field_strings.dart";
import "package:tailtag_mobile/core/ui/generic_error.dart";
import "package:tailtag_mobile/core/ui/tailtag_theme.dart";
import "package:tailtag_mobile/core/ui/tokens.dart";
import "package:tailtag_mobile/core/ui/ui_strings.dart";
import "package:tailtag_mobile/core/ui/widgets/status_banner.dart";
import "package:tailtag_mobile/core/ui/widgets/tailtag_avatar.dart";
import "package:tailtag_mobile/core/ui/widgets/tailtag_button.dart";
import "package:tailtag_mobile/core/ui/widgets/tailtag_text_field.dart";
import "package:tailtag_mobile/features/avatar/avatar_strings.dart";
import "package:tailtag_mobile/features/profile/edit_profile_controller.dart";
import "package:tailtag_mobile/features/profile/edit_profile_strings.dart";

/// The form that changes an onboarded player's display name and handle (#570).
/// "Change photo" leads to the profile photo screen, which saves at once.
/// The account sheet opens it from the convention picker and the home.
class EditProfileScreen extends ConsumerStatefulWidget {
  /// Creates the screen.
  const new({
    required this.profile,
    required this.onProfileUpdated,
    required this.onChangePhoto,
    super.key,
  });

  /// The last known profile of the stage below, or null.
  final PlayerProfile? profile;

  /// Reports the profile that a successful save returned.
  final void Function(PlayerScope scope, PlayerProfile profile)
  onProfileUpdated;

  /// Opens the profile photo screen above this one, which keeps the typed
  /// text.
  final VoidCallback onChangePhoto;

  @override
  ConsumerState<EditProfileScreen> createState() => _EditProfileScreenState();
}

class _EditProfileScreenState extends ConsumerState<EditProfileScreen> {
  final _formKey = GlobalKey<FormState>();
  late String _baselineHandle = widget.profile?.handle ?? "";
  late String _baselineDisplayName = widget.profile?.displayName ?? "";
  late final TextEditingController _handle = TextEditingController(
    text: _baselineHandle,
  );
  late final TextEditingController _displayName = TextEditingController(
    text: _baselineDisplayName,
  );
  Timer? _cooldownTimer;

  @override
  void initState() {
    super.initState();
    _handle.addListener(_onTextChanged);
    _displayName.addListener(_onTextChanged);
    _scheduleCooldownTimer();
  }

  @override
  void didUpdateWidget(EditProfileScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    final nextHandle = widget.profile?.handle ?? "";
    final nextDisplayName = widget.profile?.displayName ?? "";
    if (_handle.text == _baselineHandle && nextHandle != _baselineHandle) {
      _handle.text = nextHandle;
    }
    if (_displayName.text == _baselineDisplayName &&
        nextDisplayName != _baselineDisplayName) {
      _displayName.text = nextDisplayName;
    }
    _baselineHandle = nextHandle;
    _baselineDisplayName = nextDisplayName;
    if (widget.profile?.handleChangeAvailableAt !=
        oldWidget.profile?.handleChangeAvailableAt) {
      _scheduleCooldownTimer();
    }
  }

  @override
  void dispose() {
    _cooldownTimer?.cancel();
    _handle
      ..removeListener(_onTextChanged)
      ..dispose();
    _displayName
      ..removeListener(_onTextChanged)
      ..dispose();
    super.dispose();
  }

  void _scheduleCooldownTimer() {
    _cooldownTimer?.cancel();
    _cooldownTimer = null;
    final availableAt = widget.profile?.handleChangeAvailableAt;
    if (availableAt == null) {
      return;
    }
    final remaining = availableAt.difference(DateTime.now());
    if (remaining <= Duration.zero) {
      return;
    }
    _cooldownTimer = Timer(remaining + const Duration(milliseconds: 50), () {
      if (!mounted) {
        return;
      }
      if (_isHandleLocked) {
        _scheduleCooldownTimer();
      } else {
        setState(() {});
      }
    });
  }

  void _onTextChanged() => setState(() {});

  bool get _isHandleLocked {
    final availableAt = widget.profile?.handleChangeAvailableAt;
    return availableAt != null && availableAt.isAfter(DateTime.now());
  }

  bool get _handleChanged =>
      !_isHandleLocked && _handle.text != _baselineHandle;

  bool get _displayNameChanged => _displayName.text != _baselineDisplayName;

  bool _canSave(EditProfileState state) =>
      !state.saving &&
      widget.profile != null &&
      _handle.text.trim().isNotEmpty &&
      _displayName.text.trim().isNotEmpty &&
      (_handleChanged || _displayNameChanged);

  void _submit(EditProfileState state) {
    if (!_canSave(state)) {
      return;
    }
    if (!(_formKey.currentState?.validate() ?? false)) {
      return;
    }
    FocusManager.instance.primaryFocus?.unfocus();
    unawaited(
      ref
          .read(editProfileControllerProvider.notifier)
          .submit(
            handle: _handleChanged ? _handle.text : null,
            displayName: _displayNameChanged ? _displayName.text : null,
          ),
    );
  }

  static String? _required(String? value, String message) =>
      (value ?? "").trim().isEmpty ? message : null;

  Widget? _banner(EditProfileState state, EditProfileController controller) {
    final banner = state.banner;
    if (banner == null) {
      return null;
    }
    final message = switch (banner) {
      EditProfileBanner.retry =>
        (switch (state.failure) {
                  null => null,
                  final failure => genericErrorFor(failure),
                } ??
                GenericError.unknown)
            .message,
      EditProfileBanner.profileDisabled => EditProfileStrings.profileDisabled,
      EditProfileBanner.apiAccess => EditProfileStrings.apiAccess,
      EditProfileBanner.unknownError => GenericError.unknown.message,
    };
    final retry = banner == EditProfileBanner.retry;
    return StatusBanner(
      key: const Key("edit-profile-banner"),
      tone: StatusTone.error,
      message: message,
      actionLabel: retry ? UiStrings.tryAgain : null,
      onAction: retry ? controller.retry : null,
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(editProfileControllerProvider);
    final controller = ref.read(editProfileControllerProvider.notifier);
    ref.listen(editProfileControllerProvider.select((state) => state.update), (
      previous,
      update,
    ) {
      if (update == null || identical(update, previous)) {
        return;
      }
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(content: Text(EditProfileStrings.profileSaved)),
        );
      widget.onProfileUpdated(update.scope, update.profile);
    });
    final availableAt = widget.profile?.handleChangeAvailableAt;
    final handleLocked = _isHandleLocked;
    final handleHelper = handleLocked && availableAt != null
        ? EditProfileStrings.handleCooldownHelper(
            MaterialLocalizations.of(context)
                .formatMediumDate(availableAt.toLocal()),
          )
        : ProfileFieldStrings.handleHelper;
    final canSave = _canSave(state);
    return PopScope(
      // A write that ends after the screen leaves could not update the
      // account menu, so the screen stays while one runs.
      canPop: !state.saving,
      child: Scaffold(
        appBar: AppBar(title: const Text(EditProfileStrings.editProfile)),
        body: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(TokenSpacing.xl),
            child: Form(
              key: _formKey,
              autovalidateMode: AutovalidateMode.onUserInteraction,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: TokenSpacing.lg,
                children: [
                  ?_banner(state, controller),
                  Column(
                    children: [
                      TailTagAvatar(
                        key: const Key("edit-profile-photo"),
                        name:
                            widget.profile?.displayName ??
                            widget.profile?.handle ??
                            "",
                        kind: AvatarKind.player,
                        imageUrl: widget.profile?.avatarUrl?.toString(),
                        size: AvatarSize.large,
                      ),
                      TailTagButton(
                        key: const Key("edit-profile-change-photo"),
                        label: AvatarStrings.changePhoto,
                        variant: TailTagButtonVariant.secondaryText,
                        onPressed: state.saving ? null : widget.onChangePhoto,
                      ),
                    ],
                  ),
                  TailTagTextField(
                    key: const Key("edit-profile-display-name"),
                    label: ProfileFieldStrings.displayNameLabel,
                    controller: _displayName,
                    enabled: !state.saving,
                    maxLength: 50,
                    textCapitalization: TextCapitalization.words,
                    // No autofill, as for any name that TailTag shows.
                    autofillHints: null,
                    // A locked handle takes no focus, so this field is then the
                    // last one.
                    textInputAction: handleLocked
                        ? TextInputAction.done
                        : TextInputAction.next,
                    errorText: state.displayNameError,
                    validator: (value) =>
                        _required(value, ProfileFieldStrings.displayNameEmpty),
                    onChanged: (_) =>
                        controller.onFieldEdited(EditProfileField.displayName),
                    onSubmitted: handleLocked ? (_) => _submit(state) : null,
                  ),
                  TailTagTextField(
                    key: const Key("edit-profile-handle"),
                    label: ProfileFieldStrings.handleLabel,
                    controller: _handle,
                    enabled: !state.saving && !handleLocked,
                    maxLength: 32,
                    autocorrect: false,
                    enableSuggestions: false,
                    autofillHints: const [AutofillHints.username],
                    textInputAction: TextInputAction.done,
                    errorText: state.handleError,
                    helperText: handleHelper,
                    validator: (value) =>
                        _required(value, ProfileFieldStrings.handleEmpty),
                    onChanged: (_) =>
                        controller.onFieldEdited(EditProfileField.handle),
                    onSubmitted: (_) => _submit(state),
                  ),
                  TailTagButton(
                    key: const Key("edit-profile-save"),
                    label: EditProfileStrings.save,
                    loading: state.saving,
                    onPressed: canSave ? () => _submit(state) : null,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
