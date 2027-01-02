import "dart:async";
import "dart:math" as math;

import "package:flutter_riverpod/flutter_riverpod.dart";
import "package:material_ui/material_ui.dart";
import "package:tailtag_mobile/core/conventions/convention.dart";
import "package:tailtag_mobile/core/fursuits/fursuit.dart";
import "package:tailtag_mobile/core/ui/generic_error.dart";
import "package:tailtag_mobile/core/ui/tailtag_theme.dart";
import "package:tailtag_mobile/core/ui/tokens.dart";
import "package:tailtag_mobile/core/ui/ui_strings.dart";
import "package:tailtag_mobile/core/ui/widgets/focus_ring.dart";
import "package:tailtag_mobile/core/ui/widgets/row_icon.dart";
import "package:tailtag_mobile/core/ui/widgets/status_badge.dart";
import "package:tailtag_mobile/core/ui/widgets/status_banner.dart";
import "package:tailtag_mobile/core/ui/widgets/tailtag_button.dart";
import "package:tailtag_mobile/features/fursuits/fursuit_strings.dart";
import "package:tailtag_mobile/features/fursuits/suit_status.dart";
import "package:tailtag_mobile/features/fursuits/suit_widgets.dart";
import "package:tailtag_mobile/features/fursuits/suits_controller.dart";
import "package:tailtag_mobile/features/fursuits/tag_badge.dart";
import "package:tailtag_mobile/features/fursuits/tag_controller.dart";

/// The tag of one suit: a large QR code to show a catcher, the tag image to
/// print, and replacement.
///
/// The tag read runs only here, because the first read creates the tag.
/// The suit name and the catch session state come from the suit list.
class TagScreen extends ConsumerStatefulWidget {
  /// Creates the screen for suit [fursuitId] at [convention].
  const new({
    required this.convention,
    required this.fursuitId,
    this.onManageSuit,
    super.key,
  });

  /// The selected convention, or null when none is selected.
  final Convention? convention;

  /// The suit's server ID.
  final int fursuitId;

  /// Opens the suit detail screen from the notice that the suit is not out
  /// for catching.
  final VoidCallback? onManageSuit;

  @override
  ConsumerState<TagScreen> createState() => _TagScreenState();
}

class _TagScreenState extends ConsumerState<TagScreen> {
  final GlobalKey _badgeKey = GlobalKey();
  final GlobalKey _shareKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    // A provider cannot change while a widget builds, so the read waits.
    scheduleMicrotask(() {
      if (mounted) {
        unawaited(_controller.read());
        if (ref.read(_suits).fursuits == null) {
          unawaited(ref.read(_suits.notifier).read());
        }
      }
    });
  }

  TagController get _controller =>
      ref.read(tagControllerProvider(widget.fursuitId).notifier);

  NotifierProvider<SuitsController, SuitsState> get _suits =>
      suitsControllerProvider(widget.convention?.id);

  /// Pull to refresh reads the tag, and the suit list too when it is
  /// missing.
  Future<void> _refresh() async {
    await Future.wait([
      _controller.read(),
      if (ref.read(_suits).fursuits == null) ref.read(_suits.notifier).read(),
    ]);
  }

  void _snack(String text) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _replace() async {
    final result = await showDialog<TagReplaceResult>(
      context: context,
      builder: (context) => _ReplaceDialog(onConfirm: _controller.replace),
    );
    if (result == TagReplaceResult.done && mounted) {
      _snack(FursuitStrings.tagReplaced);
    }
  }

  Future<void> _getNewTag() async {
    final result = await _controller.replace();
    if (result == TagReplaceResult.done && mounted) {
      _snack(FursuitStrings.newTagReady);
    }
  }

  Future<void> _share() async {
    final box = _shareKey.currentContext?.findRenderObject() as RenderBox?;
    final origin = box == null || !box.hasSize
        ? null
        : box.localToGlobal(Offset.zero) & box.size;
    await _controller.share(() => captureTagBadge(_badgeKey), origin: origin);
  }

  Future<void> _openMoreMenu() async {
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      builder: (sheetContext) => SafeArea(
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
                  key: const Key("tag-replace"),
                  leading: const Icon(Icons.refresh_outlined),
                  title: const Text(FursuitStrings.replaceTag),
                  subtitle: const Text(FursuitStrings.replaceTagWarning),
                  onTap: () {
                    Navigator.of(sheetContext).pop();
                    unawaited(_replace());
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(tagControllerProvider(widget.fursuitId));
    final suits = ref.watch(_suits);
    final fursuit = suits.fursuit(widget.fursuitId);
    final tag = state.tag;
    final payload = tag?.payload;
    final hasCurrentTag =
        fursuit != null && tag != null && tag.state == TagState.current;
    final busy = state.replacing || state.sharing;
    return Scaffold(
      appBar: AppBar(
        title: const Text(FursuitStrings.myTailTag),
        actions: [
          if (hasCurrentTag)
            IconButton(
              key: const Key("tag-more-menu"),
              icon: Icon(Icons.adaptive.more),
              tooltip: FursuitStrings.moreOptions,
              onPressed: busy ? null : () => unawaited(_openMoreMenu()),
            ),
        ],
      ),
      body: SafeArea(
        child: Stack(
          children: [
            Positioned.fill(
              child: RefreshIndicator(
                onRefresh: _refresh,
                child: ListView(
                  key: const Key("tag-screen"),
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.symmetric(
                    horizontal: TokenSpacing.xl,
                    vertical: TokenSpacing.lg,
                  ),
                  children: [
                    if (_banner(state) case final banner?) ...[
                      banner,
                      const SizedBox(height: TokenSpacing.lg),
                    ],
                    ..._content(context, state, suits, fursuit),
                  ],
                ),
              ),
            ),
            // The badge paints off screen, ready for the tag image. It is
            // outside the scrollable, which would not paint it.
            if (fursuit != null && tag != null && payload != null)
              TagBadgeCapture(
                boundaryKey: _badgeKey,
                badge: TagBadge(
                  payload: payload,
                  name: fursuit.name,
                  version: tag.version,
                ),
              ),
          ],
        ),
      ),
    );
  }

  List<Widget> _content(
    BuildContext context,
    TagScreenState state,
    SuitsState suits,
    Fursuit? fursuit,
  ) {
    final tag = state.tag;
    if (fursuit == null) {
      if (suits.reading) {
        return const [SuitsLoading()];
      }
      if (suits.fursuits == null) {
        // The suit list read failed, so its banner offers the retry.
        final banner = suitsBanner(suits, ref.read(_suits.notifier).read);
        return [if (banner != null) banner else const SuitsLoading()];
      }
      return [
        Text(
          FursuitStrings.suitMissing,
          key: const Key("tag-suit-missing"),
          style: Theme.of(context).textTheme.bodyLarge,
        ),
      ];
    }
    return switch (tag) {
      null when state.reading => const [SuitsLoading()],
      null => const [],
      FursuitTag(state: TagState.revoked) => _revoked(context, state, fursuit),
      FursuitTag() => _current(context, state, fursuit, tag),
    };
  }

  List<Widget> _current(
    BuildContext context,
    TagScreenState state,
    Fursuit fursuit,
    FursuitTag tag,
  ) {
    final textTheme = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final convention = widget.convention;
    final busy = state.replacing || state.sharing;
    return [
      // A code needs dark bars on a light ground to scan, so the card is pure
      // white in both themes. It holds only the code.
      Card(
        key: const Key("tag-qr-card"),
        color: Colors.white,
        child: Padding(
          padding: const EdgeInsets.all(TokenSpacing.sm),
          child: LayoutBuilder(
            builder: (context, box) => Semantics(
              key: const Key("tag-qr"),
              label: FursuitStrings.qrLabel(fursuit.name),
              image: true,
              child: Center(
                child: TagQr(
                  payload: tag.payload!,
                  // In landscape the whole code must still fit on screen.
                  size: math.min(
                    box.maxWidth,
                    MediaQuery.sizeOf(context).height * 0.5,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
      const SizedBox(height: TokenSpacing.lg),
      Text(
        fursuit.name,
        key: const Key("tag-name"),
        textAlign: TextAlign.center,
        style: textTheme.titleLarge,
      ),
      const SizedBox(height: TokenSpacing.xs),
      Text(
        FursuitStrings.tagVersion(tag.version),
        key: const Key("tag-version"),
        textAlign: TextAlign.center,
        style: textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
      ),
      const SizedBox(height: TokenSpacing.lg),
      if (convention == null)
        StatusBanner(
          key: const Key("tag-no-convention-banner"),
          tone: StatusTone.neutral,
          message: FursuitStrings.noConventionTag(fursuit.name),
        )
      else
        ..._catchStatus(context, fursuit, convention),
      const SizedBox(height: TokenSpacing.xl),
      TailTagButton(
        key: _shareKey,
        label: FursuitStrings.shareTagImage,
        icon: Icons.adaptive.share,
        variant: TailTagButtonVariant.secondary,
        loading: state.sharing,
        onPressed: busy ? null : () => unawaited(_share()),
      ),
      const SizedBox(height: TokenSpacing.sm),
      Text(
        FursuitStrings.printActualSize,
        key: const Key("tag-print-size"),
        textAlign: TextAlign.center,
        style: textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
      ),
    ];
  }

  /// Whether players can catch [fursuit] at [convention] now.
  List<Widget> _catchStatus(
    BuildContext context,
    Fursuit fursuit,
    Convention convention,
  ) {
    final activation = ref.watch(_suits).activations[fursuit.id];
    if (activation?.isCatchable ?? false) {
      return [
        const Align(
          child: StatusBadge(
            key: Key("tag-status"),
            tone: StatusTone.success,
            label: FursuitStrings.badgeCatchable,
          ),
        ),
        const SizedBox(height: TokenSpacing.xs),
        Text(
          FursuitStrings.outForCatchingAt(convention.name),
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodyMedium
              ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
        ),
      ];
    }
    final blocked = sessionBlock(fursuit, convention, activation);
    return [
      StatusBanner(
        key: const Key("tag-not-catchable-banner"),
        tone: StatusTone.neutral,
        message: FursuitStrings.outForCatchingOff(
          fursuit.name,
          reason: blocked == null ? null : disabledReasonText(blocked),
        ),
        actionLabel: widget.onManageSuit == null
            ? null
            : FursuitStrings.manageSuit,
        onAction: widget.onManageSuit,
      ),
    ];
  }

  List<Widget> _revoked(
    BuildContext context,
    TagScreenState state,
    Fursuit fursuit,
  ) {
    final textTheme = Theme.of(context).textTheme;
    return [
      Card(
        child: Padding(
          padding: const EdgeInsets.all(TokenSpacing.xl),
          child: Column(
            spacing: TokenSpacing.md,
            children: [
              const RowIcon(Icons.qr_code_2),
              Text(
                fursuit.name,
                key: const Key("tag-name"),
                textAlign: TextAlign.center,
                style: textTheme.titleLarge,
              ),
              Text(
                FursuitStrings.tagRevoked(fursuit.name),
                key: const Key("tag-revoked"),
                textAlign: TextAlign.center,
                style: textTheme.bodyMedium,
              ),
            ],
          ),
        ),
      ),
      const SizedBox(height: TokenSpacing.xl),
      TailTagButton(
        key: const Key("tag-get-new"),
        label: FursuitStrings.getNewTag,
        loading: state.replacing,
        onPressed: state.replacing ? null : () => unawaited(_getNewTag()),
      ),
    ];
  }

  Widget? _banner(TagScreenState state) {
    final banner = state.banner;
    if (banner == null) {
      return null;
    }
    String generic() =>
        (switch (state.failure) {
                  null => null,
                  final failure => genericErrorFor(failure),
                } ??
                GenericError.unknown)
            .message;
    final (tone, message, retry) = switch (banner) {
      TagBanner.unavailable => (
        StatusTone.warning,
        FursuitStrings.tagsUnavailable,
        true,
      ),
      TagBanner.suitDisabled => (
        StatusTone.error,
        FursuitStrings.suitDisabled,
        false,
      ),
      TagBanner.apiAccess => (StatusTone.error, FursuitStrings.apiAccess, true),
      TagBanner.readFailed => (StatusTone.error, generic(), true),
      TagBanner.changed => (
        StatusTone.warning,
        FursuitStrings.tagChanged,
        false,
      ),
      TagBanner.notReplaced => (
        StatusTone.warning,
        FursuitStrings.tagNotReplaced,
        false,
      ),
      TagBanner.conflict => (
        StatusTone.warning,
        FursuitStrings.tagConflict,
        false,
      ),
      TagBanner.checkFailed => (
        StatusTone.error,
        FursuitStrings.tagCheckFailed,
        true,
      ),
      TagBanner.replaceFailed => (StatusTone.error, generic(), false),
      TagBanner.shareFailed => (
        StatusTone.error,
        FursuitStrings.shareFailed,
        false,
      ),
    };
    return StatusBanner(
      key: const Key("tag-banner"),
      tone: tone,
      message: message,
      actionLabel: retry ? UiStrings.tryAgain : null,
      actionLoading: state.reading,
      onAction: retry ? () => unawaited(_controller.read()) : null,
    );
  }
}

/// The confirmation before a replacement. It stays open with a loading
/// confirm button until the server answers, then closes with the result.
class _ReplaceDialog extends StatefulWidget {
  const new({required this.onConfirm});

  final Future<TagReplaceResult> Function() onConfirm;

  @override
  State<_ReplaceDialog> createState() => _ReplaceDialogState();
}

class _ReplaceDialogState extends State<_ReplaceDialog> {
  bool _sending = false;

  Future<void> _confirm() async {
    setState(() => _sending = true);
    final result = await widget.onConfirm();
    if (mounted) {
      Navigator.of(context).pop(result);
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_sending,
      child: AlertDialog(
        // At 200% text in landscape the warning must still scroll.
        scrollable: true,
        title: const Text(FursuitStrings.replaceTitle),
        content: const Text(FursuitStrings.replaceBody),
        actions: [
          TailTagButton(
            key: const Key("replace-cancel"),
            label: FursuitStrings.cancel,
            variant: TailTagButtonVariant.secondaryText,
            onPressed: _sending ? null : () => Navigator.of(context).pop(),
          ),
          TailTagButton(
            key: const Key("replace-confirm"),
            label: FursuitStrings.replaceTag,
            variant: TailTagButtonVariant.destructive,
            loading: _sending,
            onPressed: _sending ? null : () => unawaited(_confirm()),
          ),
        ],
      ),
    );
  }
}
