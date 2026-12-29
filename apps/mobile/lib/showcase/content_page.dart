import "package:material_ui/material_ui.dart";
import "package:tailtag_mobile/core/ui/tailtag_theme.dart";
import "package:tailtag_mobile/core/ui/tokens.dart";
import "package:tailtag_mobile/core/ui/widgets/empty_state.dart";
import "package:tailtag_mobile/core/ui/widgets/focus_ring.dart";
import "package:tailtag_mobile/core/ui/widgets/grouped_list_card.dart";
import "package:tailtag_mobile/core/ui/widgets/photo_tile.dart";
import "package:tailtag_mobile/core/ui/widgets/row_icon.dart";
import "package:tailtag_mobile/core/ui/widgets/section_header.dart";
import "package:tailtag_mobile/core/ui/widgets/stat.dart";
import "package:tailtag_mobile/core/ui/widgets/status_badge.dart";
import "package:tailtag_mobile/core/ui/widgets/tailtag_avatar.dart";
import "package:tailtag_mobile/core/ui/widgets/tailtag_button.dart";
import "package:tailtag_mobile/showcase/showcase_images.dart";
import "package:tailtag_mobile/showcase/showcase_parts.dart";

/// Showcase tab for cards, list rows, stats, avatars, badges, and the empty
/// state.
class ContentPage extends StatelessWidget {
  /// Creates the tab.
  const new({super.key});

  @override
  Widget build(BuildContext context) {
    return const ShowcasePage(
      children: [
        _SectionHeaderSection(),
        _CardSection(),
        _ListRowSection(),
        _GroupedListCardSection(),
        _PhotoTileSection(),
        _StatSection(),
        _AvatarSection(),
        _BadgeSection(),
        _EmptyStateSection(),
      ],
    );
  }
}

/// A note for the parts whose pressed layer and focus ring show only during
/// a real press or focus.
const String _liveStatesNote =
    "Live: press and hold for the pressed layer. "
    "Use Tab on a keyboard for the focus ring.";

class _SectionHeaderSection extends StatelessWidget {
  const new();

  @override
  Widget build(BuildContext context) {
    return const ShowcaseSection(
      title: "Section header",
      children: [
        ShowcaseExample(
          label: "Title only",
          child: SectionHeader(title: "More conventions"),
        ),
        ShowcaseExample(
          label: "With a count",
          child: SectionHeader(title: "Waiting for you", count: 2),
        ),
        ShowcaseExample(
          label: "With a text action",
          child: SectionHeader(
            title: "Recent catches",
            actionLabel: "See all",
            actionSemanticsLabel: "See all catches",
            onAction: noop,
          ),
        ),
      ],
    );
  }
}

class _GroupedListCardSection extends StatefulWidget {
  const new();

  @override
  State<_GroupedListCardSection> createState() =>
      _GroupedListCardSectionState();
}

class _GroupedListCardSectionState extends State<_GroupedListCardSection> {
  bool _on = true;

  @override
  Widget build(BuildContext context) {
    const approved = StatusBadge(tone: StatusTone.success, label: "Approved");
    return ShowcaseSection(
      title: "Grouped list card",
      children: [
        ShowcaseExample(
          label: "Rows with round icons. $_liveStatesNote",
          child: GroupedListCard(
            children: [
              const FocusRing(
                child: ListTile(
                  leading: RowIcon(Icons.key_outlined),
                  title: Text("This phone"),
                  subtitle: Text("Added 12 March 2026"),
                  onTap: noop,
                ),
              ),
              ListTile(
                leading: const TailTagAvatar(
                  name: "Ember Sky",
                  kind: AvatarKind.player,
                ),
                title: const Text("Ember Sky"),
                subtitle: StatusBadge.rowSubtitle(
                  context,
                  approved,
                  subtitle: const Text("Caught Blaze"),
                ),
                trailing: StatusBadge.rowTrailing(context, approved),
              ),
            ],
          ),
        ),
        ShowcaseExample(
          label: "With a title and a switch row",
          child: GroupedListCard(
            title: "Catch approval",
            children: [
              FocusRing(
                child: SwitchListTile(
                  title: const Text("Approve catches automatically"),
                  subtitle: const Text("New catches count at once."),
                  value: _on,
                  onChanged: (next) => setState(() => _on = next),
                ),
              ),
              const FocusRing(
                child: ListTile(
                  title: Text("Catch requests"),
                  subtitle: Text("Nothing to review"),
                  trailing: Icon(Icons.chevron_right),
                  onTap: noop,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _PhotoTileSection extends StatelessWidget {
  const new();

  @override
  Widget build(BuildContext context) {
    final images = ShowcaseImages.of(context);
    const menu = IconButton(
      tooltip: "More actions for Blaze",
      icon: Icon(Icons.more_vert),
      onPressed: noop,
    );
    // One tile in each row at a large text scale, as in the catch list.
    final largeText =
        MediaQuery.textScalerOf(context).scale(1) >
        StatusBadge.maxBesideTitleTextScale;
    Widget pair(Widget first, Widget second) => largeText
        ? Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: TokenSpacing.md,
            children: [first, second],
          )
        : Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: TokenSpacing.md,
            children: [
              Expanded(child: first),
              Expanded(child: second),
            ],
          );
    return ShowcaseSection(
      title: "Photo tile",
      children: [
        ShowcaseExample(
          label: "With a photo and a menu, and with no photo. $_liveStatesNote",
          child: pair(
            PhotoTile(
              name: "Blaze",
              detail: "Sat, 9:07 AM",
              imageUrl: images.sample,
              menu: menu,
              onTap: noop,
            ),
            const PhotoTile(
              name: longFursuitName,
              detail: "Sat, 10:42 AM",
              onTap: noop,
            ),
          ),
        ),
        ShowcaseExample(
          label: "A photo that fails to load, and a suit that is not available",
          child: pair(
            PhotoTile(
              name: "Missing Image",
              detail: "Sun, 1:15 PM",
              imageUrl: images.missing,
              onTap: noop,
            ),
            const PhotoTile.unavailable(
              name: "Unavailable suit",
              detail: "Sun, 2:30 PM",
            ),
          ),
        ),
      ],
    );
  }
}

class _StatSection extends StatelessWidget {
  const new();

  @override
  Widget build(BuildContext context) {
    return const ShowcaseSection(
      title: "Stat",
      children: [
        ShowcaseExample(
          label: "Boxed and centered, on the screen surface",
          child: StatRow(
            children: [
              Stat(label: "Catches", value: "24"),
              Stat(label: "Sessions", value: "0"),
              Stat(label: "Last out", value: "Dec 5"),
            ],
          ),
        ),
        ShowcaseExample(
          label: "Boxed, with a missing value",
          child: StatRow(
            children: [
              Stat(label: "Catches", value: null, missingLabel: "Loading"),
              Stat(
                label: "Sessions",
                value: null,
                missingLabel: "Not available",
              ),
              Stat(label: "Last out", value: null, missingLabel: "Never"),
            ],
          ),
        ),
        ShowcaseExample(
          label: "Plain and at the start, inside a card",
          child: Card(
            child: Padding(
              padding: EdgeInsets.all(TokenSpacing.lg),
              child: StatRow(
                children: [
                  Stat(
                    label: "Catches",
                    value: "24",
                    variant: StatVariant.plain,
                  ),
                  Stat(
                    label: "Last session",
                    value: "Dec 5, 7:30 PM",
                    variant: StatVariant.plain,
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _CardSection extends StatelessWidget {
  const new();

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final supporting = textTheme.bodyMedium?.copyWith(
      color: scheme.onSurfaceVariant,
    );
    return ShowcaseSection(
      title: "Card",
      children: [
        ShowcaseExample(
          label: "With buttons: the catch preview (F8)",
          // A trading card: the photo sits spacing.sm from the card edge, and
          // the name and action sit below it.
          child: Card(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    TokenSpacing.sm,
                    TokenSpacing.sm,
                    TokenSpacing.sm,
                    0,
                  ),
                  child: TailTagAvatar(
                    name: "Blaze",
                    kind: AvatarKind.fursuit,
                    imageUrl: ShowcaseImages.of(context).sample,
                    size: AvatarSize.photo,
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.all(TokenSpacing.lg),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        "Blaze",
                        style: textTheme.titleLarge,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: TokenSpacing.xs),
                      Text(
                        "Red fox. Owned by @ember_sky.",
                        style: supporting,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: TokenSpacing.lg),
                      const TailTagButton(
                        label: "Confirm catch",
                        icon: Icons.check_circle_outlined,
                        onPressed: noop,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        ShowcaseExample(
          label: "Tappable: the active convention (F3). $_liveStatesNote",
          child: FocusRing(
            placement: FocusRingPlacement.outside,
            child: Card(
              child: InkWell(
                onTap: noop,
                child: Padding(
                  padding: const EdgeInsets.all(TokenSpacing.lg),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              "Northwind Fur Meet 2026",
                              style: textTheme.titleLarge,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          const SizedBox(width: TokenSpacing.sm),
                          const StatusBadge(
                            tone: StatusTone.success,
                            label: "Active",
                          ),
                        ],
                      ),
                      const SizedBox(height: TokenSpacing.xs),
                      Text(
                        "Your fursuits and catches count here.",
                        style: supporting,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
        ShowcaseExample(
          label: "Long text: a two-line title and three lines of text",
          child: Card(
            child: Padding(
              padding: const EdgeInsets.all(TokenSpacing.lg),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    longFursuitName,
                    style: textTheme.titleLarge,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: TokenSpacing.xs),
                  Text(
                    "A tall wolf with silver paws and a long blue scarf. "
                    "Look for the scarf near the main stage in the "
                    "afternoon. Ask before a hug, and mind the tail. "
                    "This text ends after three lines.",
                    style: supporting,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _ListRowSection extends StatefulWidget {
  const new();

  @override
  State<_ListRowSection> createState() => _ListRowSectionState();
}

class _ListRowSectionState extends State<_ListRowSection> {
  String _choice = "Northwind Fur Meet";

  @override
  Widget build(BuildContext context) {
    const outNow = StatusBadge(tone: StatusTone.success, label: "Out now");
    return ShowcaseSection(
      title: "List row",
      children: [
        ShowcaseExample(
          label:
              "Navigation rows: fursuits (F4) and catches (F9). "
              "$_liveStatesNote",
          bleed: true,
          child: Column(
            children: [
              FocusRing(
                child: ListTile(
                  leading: const TailTagAvatar(
                    name: "Blaze",
                    kind: AvatarKind.fursuit,
                  ),
                  title: const Text("Blaze"),
                  subtitle: StatusBadge.rowSubtitle(
                    context,
                    outNow,
                    subtitle: const Text("Red fox"),
                  ),
                  trailing: StatusBadge.rowTrailing(context, outNow),
                  onTap: noop,
                ),
              ),
              FocusRing(
                child: ListTile(
                  leading: TailTagAvatar(
                    name: longFursuitName,
                    kind: AvatarKind.fursuit,
                    imageUrl: ShowcaseImages.of(context).sample,
                  ),
                  title: const Text(
                    longFursuitName,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: const Text(
                    "Caught at Lakeside Pawcon on 12 March. "
                    "This subtitle wraps to two lines and then ends.",
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  onTap: noop,
                ),
              ),
              const ListTile(
                leading: TailTagAvatar(name: "", kind: AvatarKind.fursuit),
                title: Text("Unnamed fursuit"),
                subtitle: Text("Disabled row: activate it first"),
                enabled: false,
              ),
            ],
          ),
        ),
        const ShowcaseExample(
          label: "Info row: a value the player cannot change here (F2)",
          bleed: true,
          child: ListTile(
            leading: Icon(Icons.alternate_email_outlined),
            title: Text("Handle"),
            subtitle: Text("ember_sky"),
          ),
        ),
        const ShowcaseExample(
          label: "Round row icon, in place of an avatar",
          bleed: true,
          child: FocusRing(
            child: ListTile(
              leading: RowIcon(Icons.key_outlined),
              title: Text("This phone"),
              subtitle: Text("Added 12 March 2026"),
              onTap: noop,
            ),
          ),
        ),
        ShowcaseExample(
          label: "Live: choice rows, as in a bottom sheet (F3)",
          child: Column(
            children: [
              for (final name in const [
                "Northwind Fur Meet",
                "Lakeside Pawcon",
              ])
                FocusRing(
                  child: ListTile(
                    title: Text(name),
                    selected: _choice == name,
                    trailing: _choice == name ? const Icon(Icons.check) : null,
                    onTap: () => setState(() => _choice = name),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _AvatarSection extends StatelessWidget {
  const new();

  @override
  Widget build(BuildContext context) {
    final images = ShowcaseImages.of(context);
    return ShowcaseSection(
      title: "Avatar",
      children: [
        ShowcaseExample(
          label:
              "Small: image, initials, one word, empty player, empty fursuit",
          child: Wrap(
            spacing: TokenSpacing.md,
            runSpacing: TokenSpacing.md,
            children: [
              TailTagAvatar(
                name: "Blaze",
                kind: AvatarKind.fursuit,
                imageUrl: images.sample,
              ),
              const TailTagAvatar(name: "Ember Sky", kind: AvatarKind.player),
              const TailTagAvatar(name: "blaze", kind: AvatarKind.fursuit),
              const TailTagAvatar(name: "", kind: AvatarKind.player),
              const TailTagAvatar(name: "", kind: AvatarKind.fursuit),
            ],
          ),
        ),
        ShowcaseExample(
          label: "Large: image and placeholder",
          child: Wrap(
            spacing: TokenSpacing.md,
            children: [
              TailTagAvatar(
                name: "Blaze",
                kind: AvatarKind.fursuit,
                imageUrl: images.sample,
                size: AvatarSize.large,
              ),
              const TailTagAvatar(
                name: "Ember Sky",
                kind: AvatarKind.player,
                size: AvatarSize.large,
              ),
            ],
          ),
        ),
        const ShowcaseExample(
          label: "Photo: placeholder (the catch preview card shows an image)",
          child: SizedBox(
            width: 160,
            child: TailTagAvatar(
              name: "Midnight Velvet",
              kind: AvatarKind.fursuit,
              size: AvatarSize.photo,
            ),
          ),
        ),
        ShowcaseExample(
          label: "Error: a missing image keeps the placeholder",
          child: TailTagAvatar(
            name: "Missing Image",
            kind: AvatarKind.fursuit,
            imageUrl: images.missing,
          ),
        ),
      ],
    );
  }
}

class _BadgeSection extends StatelessWidget {
  const new();

  @override
  Widget build(BuildContext context) {
    return const ShowcaseSection(
      title: "Badge",
      children: [
        ShowcaseExample(
          label: "Neutral with an icon, neutral, success, warning, error",
          child: Wrap(
            spacing: TokenSpacing.sm,
            runSpacing: TokenSpacing.sm,
            children: [
              StatusBadge(
                tone: StatusTone.neutral,
                label: "Inactive",
                icon: Icons.schedule_outlined,
              ),
              StatusBadge(tone: StatusTone.neutral, label: "Caught"),
              StatusBadge(tone: StatusTone.success, label: "Out now"),
              StatusBadge(tone: StatusTone.warning, label: "Not live"),
              StatusBadge(tone: StatusTone.error, label: "Revoked"),
            ],
          ),
        ),
        ShowcaseExample(
          label: "With an icon that the feature chooses",
          child: Wrap(
            spacing: TokenSpacing.sm,
            runSpacing: TokenSpacing.sm,
            children: [
              StatusBadge(
                tone: StatusTone.warning,
                label: "Pending",
                icon: Icons.schedule_outlined,
              ),
              StatusBadge(
                tone: StatusTone.error,
                label: "Declined",
                icon: Icons.close_outlined,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _EmptyStateSection extends StatelessWidget {
  const new();

  @override
  Widget build(BuildContext context) {
    return const ShowcaseSection(
      title: "Empty state",
      children: [
        ShowcaseExample(
          label: "With an action (F4)",
          child: EmptyState(
            icon: Icons.pets_outlined,
            title: "No fursuits yet",
            body: "Add a fursuit to start playing.",
            action: TailTagButton(label: "Add fursuit", onPressed: noop),
          ),
        ),
        ShowcaseExample(
          label: "Without an action (F9)",
          child: EmptyState(
            icon: Icons.qr_code_scanner_outlined,
            title: "No catches yet",
            body: "Scan a fursuit QR code to make your first catch.",
          ),
        ),
      ],
    );
  }
}
