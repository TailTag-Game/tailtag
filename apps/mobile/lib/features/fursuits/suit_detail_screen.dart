import "dart:async";

import "package:flutter_riverpod/flutter_riverpod.dart";
import "package:material_ui/material_ui.dart";
import "package:tailtag_mobile/core/conventions/convention.dart";
import "package:tailtag_mobile/core/fursuits/fursuit.dart";
import "package:tailtag_mobile/core/fursuits/fursuit_providers.dart";
import "package:tailtag_mobile/core/fursuits/photo_crop_math.dart";
import "package:tailtag_mobile/core/fursuits/photo_picker.dart";
import "package:tailtag_mobile/core/ui/code_point_limit.dart";
import "package:tailtag_mobile/core/ui/tokens.dart";
import "package:tailtag_mobile/core/ui/widgets/banner_scroll_top.dart";
import "package:tailtag_mobile/core/ui/widgets/focus_ring.dart";
import "package:tailtag_mobile/core/ui/widgets/tailtag_avatar.dart";
import "package:tailtag_mobile/core/ui/widgets/tailtag_button.dart";
import "package:tailtag_mobile/core/ui/widgets/tailtag_text_field.dart";
import "package:tailtag_mobile/features/fursuits/fursuit_strings.dart";
import "package:tailtag_mobile/features/fursuits/suit_status.dart";
import "package:tailtag_mobile/features/fursuits/suit_widgets.dart";
import "package:tailtag_mobile/features/fursuits/suits_controller.dart";
import "package:tailtag_mobile/features/reviews/pending_summary_controller.dart";
import "package:tailtag_mobile/features/reviews/review_entries.dart";
import "package:tailtag_mobile/features/reviews/review_strings.dart";

/// One suit: its photo and name, then its participation and catch session
/// at the selected convention, then its catch approval parts (#512), then
/// the row that opens its tag.
class SuitDetailScreen extends ConsumerStatefulWidget {
  /// Creates the screen for suit [fursuitId] at [convention].
  const new({
    required this.convention,
    required this.fursuitId,
    required this.onOpenTag,
    required this.onOpenReview,
    super.key,
  });

  /// The selected convention.
  final Convention convention;

  /// The suit's server ID.
  final int fursuitId;

  /// Opens the tag screen of the suit.
  final VoidCallback onOpenTag;

  /// Opens the review screen of the suit (#512 AC5).
  final VoidCallback onOpenReview;

  @override
  ConsumerState<SuitDetailScreen> createState() => _SuitDetailScreenState();
}

class _SuitDetailScreenState extends ConsumerState<SuitDetailScreen> {
  @override
  void initState() {
    super.initState();
    _readSoon();
  }

  @override
  void didUpdateWidget(SuitDetailScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.convention.id != widget.convention.id) {
      _readSoon();
    }
  }

  /// A provider cannot change while a widget builds, so the read waits.
  void _readSoon() {
    scheduleMicrotask(() {
      if (mounted) {
        unawaited(_controller.read());
        // The counts decide whether the approval parts show, so this screen
        // reads them even while they are hidden (#512 AC30).
        unawaited(ref.read(pendingSummaryProvider.notifier).read());
      }
    });
  }

  SuitsController get _controller =>
      ref.read(suitsControllerProvider(widget.convention.id).notifier);

  void _snack(String text) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _toggleParticipation(bool next) async {
    if (!next) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => const _DeactivateDialog(),
      );
      if (confirmed != true || !mounted) {
        return;
      }
    }
    await _controller.setParticipation(widget.fursuitId, active: next);
  }

  Future<void> _toggleSession(bool next) async {
    final done = await _controller.setCatchSession(
      widget.fursuitId,
      active: next,
    );
    if (done && !next && mounted) {
      _snack(FursuitStrings.sessionStopped);
    }
  }

  Future<void> _setApproval(bool automatic) async {
    await _controller.setApprovalMode(
      widget.fursuitId,
      automatic ? CatchApprovalMode.automatic : CatchApprovalMode.manual,
    );
  }

  Future<void> _changePhoto() async {
    final outcome = await pickPhoto(
      context,
      ref.read(photoSourceProvider),
      cropper: ref.read(photoCropperProvider),
      shape: PhotoCropShape.roundedSquare,
    );
    if (!mounted) {
      return;
    }
    switch (outcome) {
      case PhotoPickCancelled():
        return;
      case PhotoPickProblem(:final message):
        _snack(message);
      case PhotoPicked(:final photo):
        final result = await _controller.replacePhoto(widget.fursuitId, photo);
        if (!mounted) {
          return;
        }
        switch (result) {
          case SuitWriteDone():
            _snack(FursuitStrings.photoSaved);
          case SuitWriteFieldError(:final message):
            _snack(message);
          case SuitWriteFailed() || SuitWriteUnknown():
            break;
        }
    }
  }

  Future<void> _changeName(Fursuit fursuit) async {
    final saved = await showModalBottomSheet<bool>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (context) => _RenameSheet(
        initialName: fursuit.name,
        onSave: (name) => _controller.rename(widget.fursuitId, name),
      ),
    );
    if (saved == true && mounted) {
      _snack(FursuitStrings.nameSaved);
    }
  }

  Future<void> _editBio(Fursuit fursuit) async {
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    final hadBio = fursuit.bio.isNotEmpty;
    final saved = await showModalBottomSheet<bool>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (context) => _BioSheet(
        initialBio: fursuit.bio,
        onSave: (bio) => _controller.updateBio(widget.fursuitId, bio),
      ),
    );
    if (saved == true && mounted) {
      final updated = ref
          .read(suitsControllerProvider(widget.convention.id))
          .fursuit(widget.fursuitId);
      final cleared = hadBio && (updated?.bio.isEmpty ?? false);
      _snack(cleared ? FursuitStrings.bioRemoved : FursuitStrings.bioSaved);
    }
  }

  Future<void> _openEditMenu(Fursuit fursuit) async {
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      builder: (sheetContext) => _SuitEditSheet(
        conventionId: widget.convention.id,
        fursuitId: fursuit.id,
        hasBio: fursuit.bio.isNotEmpty,
        onChangeName: () {
          Navigator.of(sheetContext).pop();
          unawaited(_changeName(fursuit));
        },
        onEditBio: () {
          Navigator.of(sheetContext).pop();
          unawaited(_editBio(fursuit));
        },
        onChangePhoto: () {
          Navigator.of(sheetContext).pop();
          unawaited(_changePhoto());
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(suitsControllerProvider(widget.convention.id));
    final fursuit = state.fursuit(widget.fursuitId);
    final banner = suitsBanner(state, _controller.read);
    return Scaffold(
      appBar: AppBar(
        title: Text(
          fursuit?.name ?? FursuitStrings.mySuits,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        actions: [
          if (fursuit != null)
            IconButton(
              key: const Key("suit-edit-menu"),
              icon: Icon(Icons.adaptive.more),
              tooltip: FursuitStrings.editSuit,
              onPressed: () => unawaited(_openEditMenu(fursuit)),
            ),
        ],
      ),
      body: SafeArea(
        // A write fails lower on the screen, so the banner scrolls into view
        // (#542).
        child: BannerScrollTop(
          banner: banner,
          child: RefreshIndicator(
            // The counts decide whether the approval parts show, so a pull
            // to refresh reads them too (#512 AC30).
            onRefresh: () => Future.wait([
              _controller.read(),
              ref.read(pendingSummaryProvider.notifier).read(),
            ]),
            child: ListView(
              key: const Key("suit-detail"),
              primary: true,
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.symmetric(vertical: TokenSpacing.lg),
              children: [
                if (banner != null) _inset(banner),
                // A suit that is not in the list yet can arrive with the read
                // that runs. The screen says "not found" only after the read.
                if (fursuit == null && state.reading)
                  const SuitsLoading()
                else if (fursuit == null && state.fursuits != null)
                  _inset(
                    Text(
                      FursuitStrings.suitMissing,
                      key: const Key("suit-missing"),
                      style: Theme.of(context).textTheme.bodyLarge,
                    ),
                  )
                else if (fursuit != null)
                  ..._content(context, state, fursuit),
              ],
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _content(
    BuildContext context,
    SuitsState state,
    Fursuit fursuit,
  ) {
    final textTheme = Theme.of(context).textTheme;
    final convention = widget.convention;
    final activation = state.activations[fursuit.id];
    final write = state.writes[fursuit.id];
    final busy = write != null;
    final now = DateTime.now();
    final participationReason = participationBlock(
      fursuit,
      convention,
      activation,
    );
    final sessionReason = sessionBlock(fursuit, convention, activation);
    final participating = activation?.isActive ?? false;
    final catchable = activation?.isCatchable ?? false;
    final session = activation?.session;
    final note = sessionNoteFor(activation);
    return [
      _inset(
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: TokenSpacing.md,
          children: [
            Center(
              child: TailTagAvatar(
                name: fursuit.name,
                kind: AvatarKind.fursuit,
                imageUrl: fursuit.photoUrl.toString(),
                size: AvatarSize.large,
              ),
            ),
            Text(
              fursuit.name,
              key: const Key("suit-name"),
              textAlign: TextAlign.center,
              style: textTheme.titleLarge,
            ),
            if (fursuit.bio.isNotEmpty)
              Text(
                fursuit.bio,
                key: const Key("suit-bio"),
                textAlign: TextAlign.center,
                style: textTheme.bodyMedium,
              )
            else
              Align(
                child: TailTagButton(
                  key: const Key("suit-add-bio"),
                  label: FursuitStrings.addBio,
                  variant: TailTagButtonVariant.secondaryText,
                  onPressed: busy ? null : () => unawaited(_editBio(fursuit)),
                ),
              ),
            Align(child: suitBadge(badgeFor(activation))),
            const SizedBox(height: TokenSpacing.xs),
            // The tag read creates the first tag, so this screen never reads
            // it.
            TailTagButton(
              key: const Key("suit-show-tag"),
              label: FursuitStrings.showTailTag,
              icon: Icons.qr_code_2,
              onPressed: fursuit.isEnabled ? widget.onOpenTag : null,
            ),
            if (!fursuit.isEnabled)
              Text(
                FursuitStrings.suitDisabled,
                key: const Key("suit-show-tag-disabled"),
                textAlign: TextAlign.center,
                style: textTheme.bodyMedium,
              ),
          ],
        ),
      ),
      _inset(
        Card(
          margin: EdgeInsets.zero,
          semanticContainer: false,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: TokenSpacing.sm),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    TokenSpacing.lg,
                    TokenSpacing.sm,
                    TokenSpacing.lg,
                    TokenSpacing.xs,
                  ),
                  child: Semantics(
                    header: true,
                    child: Text(
                      FursuitStrings.atConvention(convention.name),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: textTheme.titleMedium,
                    ),
                  ),
                ),
                FocusRing(
                  child: SwitchListTile(
                    key: const Key("suit-participation"),
                    value: participating,
                    onChanged: busy || participationReason != null
                        ? null
                        : (next) => unawaited(_toggleParticipation(next)),
                    title: Text(
                      FursuitStrings.participatingAt(convention.name),
                    ),
                    subtitle: switchSubtitle(
                      pending: write == SuitWrite.participation,
                      text: participationReason == null
                          ? FursuitStrings.participationHelp
                          : disabledReasonText(participationReason),
                    ),
                  ),
                ),
                const Divider(height: 1),
                FocusRing(
                  child: SwitchListTile(
                    key: const Key("suit-session"),
                    value: catchable,
                    onChanged: busy || sessionReason != null
                        ? null
                        : (next) => unawaited(_toggleSession(next)),
                    title: const Text(FursuitStrings.outForCatching),
                    subtitle: switchSubtitle(
                      pending: write == SuitWrite.session,
                      text: switch ((sessionReason, catchable, session)) {
                        (final DisabledReason reason, _, _) =>
                          disabledReasonText(reason),
                        (null, true, final CatchSession live) =>
                          FursuitStrings.outUntil(
                            FursuitStrings.time(context, live.expiresAt, now),
                          ),
                        _ => FursuitStrings.sessionHelp,
                      },
                    ),
                  ),
                ),
                if (note != null)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                      TokenSpacing.lg,
                      TokenSpacing.xs,
                      TokenSpacing.lg,
                      TokenSpacing.sm,
                    ),
                    child: Text(
                      switch (note.kind) {
                        SessionNoteKind.timedOut =>
                          FursuitStrings.sessionTimedOut(
                            FursuitStrings.time(context, note.at, now),
                          ),
                        SessionNoteKind.staffEnded =>
                          FursuitStrings.sessionStaffEnded(
                            FursuitStrings.time(context, note.at, now),
                          ),
                      },
                      key: const Key("suit-session-note"),
                      style: textTheme.bodyMedium,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
      // The approval parts hide while the server has no catch review
      // (#512 AC27).
      if (reviewAvailable(ref))
        _inset(
          Card(
            margin: EdgeInsets.zero,
            semanticContainer: false,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: TokenSpacing.sm),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                      TokenSpacing.lg,
                      TokenSpacing.sm,
                      TokenSpacing.lg,
                      TokenSpacing.xs,
                    ),
                    child: Semantics(
                      header: true,
                      child: Text(
                        ReviewStrings.approvalSection,
                        style: textTheme.titleMedium,
                      ),
                    ),
                  ),
                  // The server accepts a mode change for a disabled suit too,
                  // so the switch stays enabled (#512 AC7).
                  FocusRing(
                    child: SwitchListTile(
                      key: const Key("suit-approval"),
                      value:
                          fursuit.approvalMode == CatchApprovalMode.automatic,
                      onChanged: busy
                          ? null
                          : (next) => unawaited(_setApproval(next)),
                      title: const Text(ReviewStrings.automatic),
                      subtitle: switchSubtitle(
                        pending: write == SuitWrite.approval,
                        text:
                            fursuit.approvalMode == CatchApprovalMode.automatic
                            ? ReviewStrings.automaticHelp
                            : ReviewStrings.manualHelp,
                      ),
                    ),
                  ),
                  const Divider(height: 1),
                  ReviewEntry.suit(
                    fursuitId: fursuit.id,
                    onOpen: widget.onOpenReview,
                  ),
                ],
              ),
            ),
          ),
        ),
    ];
  }

  static Widget _inset(Widget child) => Padding(
    padding: const EdgeInsets.fromLTRB(
      TokenSpacing.xl,
      0,
      TokenSpacing.xl,
      TokenSpacing.lg,
    ),
    child: child,
  );
}

class _SuitEditSheet extends ConsumerWidget {
  const new({
    required this.conventionId,
    required this.fursuitId,
    required this.hasBio,
    required this.onChangeName,
    required this.onEditBio,
    required this.onChangePhoto,
  });

  final int conventionId;
  final int fursuitId;
  final bool hasBio;
  final VoidCallback onChangeName;
  final VoidCallback onEditBio;
  final VoidCallback onChangePhoto;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final write = ref
        .watch(suitsControllerProvider(conventionId))
        .writes[fursuitId];
    final busy = write != null;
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
            FocusRing(
              child: ListTile(
                key: const Key("suit-change-name"),
                leading: const Icon(Icons.edit_outlined),
                title: const Text(FursuitStrings.changeName),
                enabled: !busy,
                onTap: busy ? null : onChangeName,
              ),
            ),
            FocusRing(
              child: ListTile(
                key: const Key("suit-edit-bio"),
                leading: const Icon(Icons.notes_outlined),
                title: Text(
                  hasBio ? FursuitStrings.editBio : FursuitStrings.addBio,
                ),
                enabled: !busy,
                onTap: busy ? null : onEditBio,
              ),
            ),
            FocusRing(
              child: ListTile(
                key: const Key("suit-change-photo"),
                leading: const Icon(Icons.photo_camera_outlined),
                title: const Text(FursuitStrings.changePhoto),
                enabled: !busy,
                onTap: busy ? null : onChangePhoto,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DeactivateDialog extends StatelessWidget {
  const new();

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text(FursuitStrings.deactivateTitle),
      content: const Text(FursuitStrings.deactivateBody),
      actions: [
        TailTagButton(
          key: const Key("deactivate-cancel"),
          label: FursuitStrings.cancel,
          variant: TailTagButtonVariant.secondaryText,
          onPressed: () => Navigator.of(context).pop(false),
        ),
        TailTagButton(
          key: const Key("deactivate-confirm"),
          label: FursuitStrings.deactivateConfirm,
          variant: TailTagButtonVariant.destructive,
          onPressed: () => Navigator.of(context).pop(true),
        ),
      ],
    );
  }
}

class _RenameSheet extends StatefulWidget {
  const new({required this.initialName, required this.onSave});

  final String initialName;
  final Future<SuitWriteResult> Function(String name) onSave;

  @override
  State<_RenameSheet> createState() => _RenameSheetState();
}

class _RenameSheetState extends State<_RenameSheet> {
  late final TextEditingController _name = TextEditingController(
    text: widget.initialName,
  );
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    final result = await widget.onSave(_name.text);
    if (!mounted) {
      return;
    }
    switch (result) {
      case SuitWriteDone():
        Navigator.of(context).pop(true);
      case SuitWriteFieldError(:final message):
        setState(() {
          _saving = false;
          _error = message;
        });
      case SuitWriteUnknown():
        // The name was not sent again. The sheet keeps it for a new try
        // after the owner checks the current state.
        setState(() {
          _saving = false;
          _error = FursuitStrings.writeUnknownOutcome;
        });
      case SuitWriteFailed():
        // The screen banner says why.
        Navigator.of(context).pop(false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_saving,
      // The sheet scrolls, so the field and the button stay reachable at a
      // large text scale with the keyboard open.
      child: SingleChildScrollView(
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            TokenSpacing.xl,
            0,
            TokenSpacing.xl,
            TokenSpacing.xl + MediaQuery.viewInsetsOf(context).bottom,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: TokenSpacing.lg,
            children: [
              ValueListenableBuilder(
                valueListenable: _name,
                builder: (context, value, _) => TailTagTextField(
                  key: const Key("rename-field"),
                  label: FursuitStrings.nameLabel,
                  controller: _name,
                  enabled: !_saving,
                  autofocus: true,
                  maxLength: 50,
                  textCapitalization: TextCapitalization.words,
                  textInputAction: TextInputAction.done,
                  errorText: _error,
                  onSubmitted: value.text.trim().isEmpty || _saving
                      ? null
                      : (_) => unawaited(_save()),
                ),
              ),
              ValueListenableBuilder(
                valueListenable: _name,
                builder: (context, value, _) => TailTagButton(
                  key: const Key("rename-save"),
                  label: FursuitStrings.save,
                  loading: _saving,
                  onPressed: value.text.trim().isEmpty || _saving
                      ? null
                      : () => unawaited(_save()),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BioSheet extends StatefulWidget {
  const new({required this.initialBio, required this.onSave});

  final String initialBio;
  final Future<SuitWriteResult> Function(String bio) onSave;

  @override
  State<_BioSheet> createState() => _BioSheetState();
}

class _BioSheetState extends State<_BioSheet> {
  late final TextEditingController _bio = TextEditingController(
    text: widget.initialBio,
  );
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _bio.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    final result = await widget.onSave(_bio.text);
    if (!mounted) {
      return;
    }
    switch (result) {
      case SuitWriteDone():
        Navigator.of(context).pop(true);
      case SuitWriteFieldError(:final message):
        setState(() {
          _saving = false;
          _error = message;
        });
      case SuitWriteUnknown():
        setState(() {
          _saving = false;
          _error = FursuitStrings.writeUnknownOutcome;
        });
      case SuitWriteFailed():
        Navigator.of(context).pop(false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return PopScope(
      canPop: !_saving,
      child: SingleChildScrollView(
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            TokenSpacing.xl,
            0,
            TokenSpacing.xl,
            TokenSpacing.xl + MediaQuery.viewInsetsOf(context).bottom,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: TokenSpacing.lg,
            children: [
              ValueListenableBuilder(
                valueListenable: _bio,
                builder: (context, value, _) => TailTagTextField(
                  key: const Key("bio-field"),
                  label: FursuitStrings.bioLabel,
                  controller: _bio,
                  enabled: !_saving,
                  autofocus: true,
                  inputFormatters: const [
                    CodePointLimitFormatter(fursuitBioMaxLength),
                  ],
                  buildCounter:
                      (
                        context, {
                        required currentLength,
                        required isFocused,
                        maxLength,
                      }) => Text(
                        "${value.text.runes.length}/$fursuitBioMaxLength",
                        style: textTheme.bodySmall,
                      ),
                  minLines: 3,
                  maxLines: 6,
                  textCapitalization: TextCapitalization.sentences,
                  helperText: widget.initialBio.isNotEmpty
                      ? FursuitStrings.bioClearHint
                      : null,
                  errorText: _error,
                ),
              ),
              TailTagButton(
                key: const Key("bio-save"),
                label: FursuitStrings.save,
                loading: _saving,
                onPressed: _saving ? null : () => unawaited(_save()),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
