import "dart:async";

import "package:flutter_riverpod/flutter_riverpod.dart";
import "package:material_ui/material_ui.dart";
import "package:tailtag_mobile/core/conventions/convention.dart";
import "package:tailtag_mobile/core/fursuits/fursuit.dart";
import "package:tailtag_mobile/core/ui/tokens.dart";
import "package:tailtag_mobile/core/ui/widgets/empty_state.dart";
import "package:tailtag_mobile/core/ui/widgets/focus_ring.dart";
import "package:tailtag_mobile/core/ui/widgets/row_icon.dart";
import "package:tailtag_mobile/core/ui/widgets/status_badge.dart";
import "package:tailtag_mobile/core/ui/widgets/tailtag_avatar.dart";
import "package:tailtag_mobile/core/ui/widgets/tailtag_button.dart";
import "package:tailtag_mobile/features/fursuits/fursuit_strings.dart";
import "package:tailtag_mobile/features/fursuits/suit_stats_controller.dart";
import "package:tailtag_mobile/features/fursuits/suit_status.dart";
import "package:tailtag_mobile/features/fursuits/suit_widgets.dart";
import "package:tailtag_mobile/features/fursuits/suits_controller.dart";

/// The player's suits, each with its badge and direct TailTag shortcut at the
/// selected convention.
class SuitListScreen extends ConsumerStatefulWidget {
  /// Creates the screen for [convention].
  const new({
    required this.convention,
    required this.onOpenSuit,
    required this.onOpenTag,
    required this.onRegister,
    super.key,
  });

  /// The selected convention.
  final Convention convention;

  /// Opens the suit screen of a suit.
  final ValueChanged<int> onOpenSuit;

  /// Opens the TailTag screen of a suit directly.
  final ValueChanged<int> onOpenTag;

  /// Opens the add form.
  final VoidCallback onRegister;

  @override
  ConsumerState<SuitListScreen> createState() => _SuitListScreenState();
}

class _SuitListScreenState extends ConsumerState<SuitListScreen> {
  @override
  void initState() {
    super.initState();
    _readSoon();
  }

  @override
  void didUpdateWidget(SuitListScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.convention.id != widget.convention.id) {
      _readSoon();
    }
  }

  /// A provider cannot change while a widget builds, so the read waits.
  void _readSoon() {
    scheduleMicrotask(() {
      if (mounted) {
        unawaited(_read());
      }
    });
  }

  Future<void> _read() => Future.wait([
    ref.read(suitsControllerProvider(widget.convention.id).notifier).read(),
    ref.read(suitStatsProvider.notifier).read(),
  ]);

  @override
  Widget build(BuildContext context) {
    final provider = suitsControllerProvider(widget.convention.id);
    final state = ref.watch(provider);
    final stats = ref.watch(suitStatsProvider);
    final controller = ref.read(provider.notifier);
    final fursuits = state.fursuits;
    final hasSuits = fursuits != null && fursuits.isNotEmpty;
    return Scaffold(
      appBar: AppBar(
        title: const Text(FursuitStrings.mySuits),
        actions: [
          if (hasSuits)
            IconButton(
              key: const Key("suits-register"),
              icon: const Icon(Icons.add),
              tooltip: FursuitStrings.registerSuit,
              onPressed: widget.onRegister,
            ),
        ],
      ),
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: _read,
          child: ListView(
            key: const Key("suit-list"),
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.symmetric(vertical: TokenSpacing.lg),
            children: [
              if (suitsBanner(state, controller.read) case final banner?)
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    TokenSpacing.xl,
                    0,
                    TokenSpacing.xl,
                    TokenSpacing.lg,
                  ),
                  child: banner,
                ),
              if (fursuits == null && state.reading)
                const SuitsLoading()
              else if (fursuits != null && fursuits.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(TokenSpacing.xl),
                  child: EmptyState(
                    key: const Key("suits-empty"),
                    icon: Icons.pets_outlined,
                    title: FursuitStrings.emptyTitle,
                    body: FursuitStrings.emptyBody,
                    action: TailTagButton(
                      key: const Key("suits-register"),
                      label: FursuitStrings.registerSuit,
                      onPressed: widget.onRegister,
                    ),
                  ),
                )
              else if (fursuits != null) ...[
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    TokenSpacing.xl,
                    0,
                    TokenSpacing.xl,
                    TokenSpacing.sm,
                  ),
                  child: Text(
                    FursuitStrings.summary(
                      fursuits.length,
                      fursuits
                          .where(
                            (suit) =>
                                state.activations[suit.id]?.isParticipating ??
                                false,
                          )
                          .length,
                      widget.convention.name,
                    ),
                    key: const Key("suits-summary"),
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
                for (final fursuit in fursuits)
                  _SuitCard(
                    fursuit: fursuit,
                    stats: stats,
                    badge: badgeFor(state.activations[fursuit.id]),
                    onTap: () => widget.onOpenSuit(fursuit.id),
                    onOpenTag: fursuit.isEnabled
                        ? () => widget.onOpenTag(fursuit.id)
                        : null,
                  ),
                _AddCard(onTap: widget.onRegister),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// The space around a card of the list.
const EdgeInsets _cardInset = EdgeInsets.symmetric(
  horizontal: TokenSpacing.xl,
  vertical: TokenSpacing.sm,
);

class _SuitCard extends StatelessWidget {
  const new({
    required this.fursuit,
    required this.stats,
    required this.badge,
    required this.onTap,
    required this.onOpenTag,
  });

  final Fursuit fursuit;
  final SuitStatsState stats;
  final SuitBadge badge;
  final VoidCallback onTap;
  final VoidCallback? onOpenTag;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final largeText =
        MediaQuery.textScalerOf(context).scale(1) >
        StatusBadge.maxBesideTitleTextScale;
    final qrButton = onOpenTag == null
        ? null
        : IconButton(
            key: Key("suit-qr-${fursuit.id}"),
            icon: const Icon(Icons.qr_code_2),
            tooltip: FursuitStrings.showTagOf(fursuit.name),
            style: IconButton.styleFrom(
              backgroundColor: theme.colorScheme.primaryContainer,
              // The visible circle fills the touch target.
              minimumSize: const Size.square(TokenSize.minTarget),
            ),
            onPressed: onOpenTag,
          );
    return Padding(
      padding: _cardInset,
      child: FocusRing(
        placement: FocusRingPlacement.outside,
        child: Card(
          // One semantics node joins the name, the badge, the counts, and the
          // press. The
          // QR button keeps its own node.
          child: Semantics(
            container: true,
            button: true,
            child: InkWell(
              key: Key("suit-row-${fursuit.id}"),
              onTap: onTap,
              child: Padding(
                padding: const EdgeInsets.all(TokenSpacing.lg),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: TokenSpacing.md,
                  children: [
                    Row(
                      children: [
                        TailTagAvatar(
                          name: fursuit.name,
                          kind: AvatarKind.fursuit,
                          imageUrl: fursuit.photoUrl.toString(),
                        ),
                        const SizedBox(width: TokenSpacing.md),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            spacing: TokenSpacing.xs,
                            children: [
                              Text(
                                fursuit.name,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.titleMedium,
                              ),
                              suitBadge(badge),
                            ],
                          ),
                        ),
                        if (!largeText && qrButton != null) ...[
                          const SizedBox(width: TokenSpacing.sm),
                          qrButton,
                        ],
                      ],
                    ),
                    if (largeText && qrButton != null)
                      Align(
                        alignment: AlignmentDirectional.centerEnd,
                        child: qrButton,
                      ),
                    Divider(height: 1, color: theme.colorScheme.outlineVariant),
                    SuitStats(
                      state: stats,
                      fursuitId: fursuit.id,
                      onCard: true,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The card after the last suit that opens the add form.
class _AddCard extends StatelessWidget {
  const new({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: _cardInset,
      child: FocusRing(
        placement: FocusRingPlacement.outside,
        child: Card(
          child: Semantics(
            container: true,
            button: true,
            child: InkWell(
              key: const Key("suits-add-card"),
              onTap: onTap,
              child: Padding(
                padding: const EdgeInsets.all(TokenSpacing.lg),
                child: Row(
                  spacing: TokenSpacing.md,
                  children: [
                    const RowIcon(Icons.add),
                    Expanded(
                      child: Text(
                        FursuitStrings.registerSuit,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
