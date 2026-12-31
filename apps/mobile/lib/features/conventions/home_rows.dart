import "package:material_ui/material_ui.dart";
import "package:tailtag_mobile/core/ui/delayed_visibility.dart";
import "package:tailtag_mobile/core/ui/tokens.dart";
import "package:tailtag_mobile/core/ui/ui_strings.dart";
import "package:tailtag_mobile/core/ui/widgets/section_header.dart";
import "package:tailtag_mobile/core/ui/widgets/status_badge.dart";
import "package:tailtag_mobile/core/ui/widgets/tailtag_button.dart";
import "package:tailtag_mobile/features/conventions/convention_strings.dart";

/// The space at the sides of the home.
const EdgeInsets homeInset = EdgeInsets.symmetric(horizontal: TokenSpacing.xl);

/// One section of the home: a title with "See all", and below it the tiles,
/// an empty state, a loading indicator, or the message of a failed read.
class HomeSection extends StatelessWidget {
  /// Creates the section [name], which starts the keys of its parts.
  const new({
    required this.name,
    required this.title,
    required this.seeAllLabel,
    required this.onSeeAll,
    required this.tiles,
    required this.empty,
    required this.reading,
    required this.failed,
    required this.failedText,
    required this.onTryAgain,
    super.key,
  });

  /// The name in the keys, for example "catches".
  final String name;

  /// The title.
  final String title;

  /// What the screen reader reads for "See all".
  final String seeAllLabel;

  /// Opens the section of the app that has every item.
  final VoidCallback onSeeAll;

  /// The tiles, or null before a good read.
  final List<Widget>? tiles;

  /// What shows when a good read has no items.
  final Widget empty;

  /// Whether a read runs.
  final bool reading;

  /// Whether the last finished read failed.
  final bool failed;

  /// What a failed read with no earlier data says.
  final String failedText;

  /// Reads this section again.
  final VoidCallback onTryAgain;

  @override
  Widget build(BuildContext context) {
    final tiles = this.tiles;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: TokenSpacing.sm,
      children: [
        Padding(
          padding: homeInset,
          child: SectionHeader(
            key: Key("home-$name-header"),
            title: title,
            actionLabel: ConventionStrings.seeAll,
            actionSemanticsLabel: seeAllLabel,
            onAction: onSeeAll,
          ),
        ),
        if (tiles != null && tiles.isNotEmpty)
          _TileRow(key: Key("home-$name-row"), tiles: tiles)
        else
          Padding(
            padding: homeInset,
            child: tiles != null
                ? empty
                : failed
                ? _failure(context)
                : const _Loading(),
          ),
      ],
    );
  }

  Widget _failure(BuildContext context) => Card(
    key: Key("home-$name-failed"),
    child: Padding(
      padding: const EdgeInsets.all(TokenSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: TokenSpacing.md,
        children: [
          Semantics(
            liveRegion: true,
            child: Text(
              failedText,
              style: Theme.of(context).textTheme.bodyMedium,
            ),
          ),
          TailTagButton(
            key: Key("home-$name-try-again"),
            label: UiStrings.tryAgain,
            semanticsLabel: "${UiStrings.tryAgain}, $title",
            variant: TailTagButtonVariant.secondary,
            loading: reading,
            onPressed: onTryAgain,
          ),
        ],
      ),
    ),
  );
}

class _Loading extends StatelessWidget {
  const new();

  @override
  Widget build(BuildContext context) => const DelayedVisibility(
    child: Padding(
      padding: EdgeInsets.all(TokenSpacing.xl),
      child: Center(
        child: CircularProgressIndicator(semanticsLabel: UiStrings.loading),
      ),
    ),
  );
}

/// Tiles of equal width in a row that scrolls sideways. A part of the next
/// tile shows, so the player sees that there are more (#637 G13).
class _TileRow extends StatelessWidget {
  const new({required this.tiles, super.key});

  final List<Widget> tiles;

  /// How much of the next tile shows.
  static const double _nextTilePart = 0.35;

  @override
  Widget build(BuildContext context) {
    final largeText =
        MediaQuery.textScalerOf(context).scale(1) >
        StatusBadge.maxBesideTitleTextScale;
    final fullTiles = largeText ? 1 : 2;
    return LayoutBuilder(
      builder: (context, constraints) {
        final width =
            (constraints.maxWidth -
                TokenSpacing.xl -
                fullTiles * TokenSpacing.md) /
            (fullTiles + _nextTilePart);
        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          // The focus ring and the shadow of a tile sit outside its edge.
          clipBehavior: Clip.none,
          padding: homeInset,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: TokenSpacing.md,
            children: [
              for (final tile in tiles) SizedBox(width: width, child: tile),
            ],
          ),
        );
      },
    );
  }
}
