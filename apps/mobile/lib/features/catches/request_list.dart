import "package:flutter/semantics.dart";
import "package:material_ui/material_ui.dart";
import "package:tailtag_mobile/core/catches/catch_models.dart";
import "package:tailtag_mobile/core/conventions/convention.dart";
import "package:tailtag_mobile/core/ui/tailtag_theme.dart";
import "package:tailtag_mobile/core/ui/tokens.dart";
import "package:tailtag_mobile/core/ui/widgets/section_header.dart";
import "package:tailtag_mobile/core/ui/widgets/status_badge.dart";
import "package:tailtag_mobile/core/ui/widgets/tailtag_avatar.dart";
import "package:tailtag_mobile/features/catches/catch_strings.dart";

/// The texts and keys that differ between the received and the sent list.
typedef RequestListTexts = ({
  /// The start of each key, such as "review" for "review-waiting".
  String keyPrefix,

  /// The title of the group of pending requests.
  String waiting,

  /// The deadline line, from the last review day.
  String Function(String day) until,

  /// The deadline line, from the instant.
  String Function(String instant) untilInstant,
});

/// The list items of [requests]: the waiting group, then the reviewed group,
/// each with its count over every convention (#639).
///
/// With one convention, its name and deadline show one time, above the
/// groups. With several, each group repeats a header for each convention that
/// it holds: [selectedConventionId] first, if any, then the others by their
/// newest request. The server order is newest first, so a convention's first
/// appearance is its newest request.
List<Widget> requestGroups<T extends CatchRequestFacts>({
  required List<T> requests,
  required int? selectedConventionId,
  required Map<int, Convention> conventions,
  required RequestListTexts texts,
  required Widget Function(T request) card,
}) {
  final deadlines = <int, DateTime>{};
  for (final request in requests) {
    deadlines.putIfAbsent(request.conventionId, () => request.reviewDeadlineAt);
  }
  final order = [
    if (selectedConventionId != null &&
        deadlines.containsKey(selectedConventionId))
      selectedConventionId,
    for (final id in deadlines.keys)
      if (id != selectedConventionId) id,
  ];
  Widget conventionHeader(int id, String part) => _ConventionHeader(
    key: Key("${texts.keyPrefix}-$part-$id"),
    convention: conventions[id],
    deadlineAt: deadlines[id]!,
    texts: texts,
  );
  final several = order.length > 1;
  return [
    if (order.length == 1) conventionHeader(order.single, "convention"),
    for (final (part, title, rows) in [
      (
        "waiting",
        texts.waiting,
        [
          for (final request in requests)
            if (request.isPending) request,
        ],
      ),
      (
        "reviewed",
        CatchStrings.reviewedGroup,
        [
          for (final request in requests)
            if (!request.isPending) request,
        ],
      ),
    ])
      if (rows.isNotEmpty) ...[
        Padding(
          key: Key("${texts.keyPrefix}-$part"),
          padding: const EdgeInsets.fromLTRB(
            TokenSpacing.xl,
            TokenSpacing.lg,
            TokenSpacing.xl,
            TokenSpacing.sm,
          ),
          child: SectionHeader(title: title, count: rows.length),
        ),
        for (final id in order) ...[
          if (several && rows.any((request) => request.conventionId == id))
            conventionHeader(id, part),
          for (final request in rows)
            if (request.conventionId == id) card(request),
        ],
      ],
  ];
}

/// The name and the review deadline of one convention.
class _ConventionHeader extends StatelessWidget {
  const new({
    required this.convention,
    required this.deadlineAt,
    required this.texts,
    super.key,
  });

  final Convention? convention;
  final DateTime deadlineAt;
  final RequestListTexts texts;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final known = convention;
    final deadline = known?.reviewDeadlineLocalDate == null
        ? texts.untilInstant(CatchStrings.instant(context, deadlineAt))
        : texts.until(
            CatchStrings.reviewEnd(
              context,
              convention: known,
              deadlineAt: deadlineAt,
            ),
          );
    return MergeSemantics(
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: TokenSpacing.xl,
          vertical: TokenSpacing.sm,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: TokenSpacing.xs,
          children: [
            Semantics(
              header: true,
              child: Text(
                known?.name ?? CatchStrings.otherConvention,
                style: theme.textTheme.titleSmall,
              ),
            ),
            Text(
              deadline,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The badge of a request in [state], with the [label] of its list. The
/// owner and the catcher read different words, but one state has one tone and
/// one icon (#639 G7).
StatusBadge requestBadge(CatchRequestState state, String label) {
  final (tone, icon) = switch (state) {
    CatchRequestState.pending => (StatusTone.warning, Icons.schedule_outlined),
    CatchRequestState.approved => (
      StatusTone.success,
      Icons.check_circle_outlined,
    ),
    CatchRequestState.declined => (StatusTone.error, Icons.cancel_outlined),
    CatchRequestState.withdrawn => (StatusTone.neutral, Icons.undo_outlined),
    CatchRequestState.unavailable => (
      StatusTone.neutral,
      Icons.remove_circle_outline,
    ),
  };
  return StatusBadge(tone: tone, icon: icon, label: label);
}

/// One request, sent or received: the suit photo, the facts, the badges, an
/// optional menu, and the actions below them (#639).
class RequestCard extends StatelessWidget {
  /// Creates the card.
  const new({
    required this.suitName,
    required this.photoUrl,
    required this.title,
    required this.details,
    required this.badges,
    required this.semanticsLabel,
    this.note,
    this.menu,
    this.actions = const [],
    super.key,
  });

  /// The suit in the photo, or empty for the paw placeholder.
  final String suitName;

  /// The suit photo, or null.
  final String? photoUrl;

  /// Whom or what the request is about.
  final String title;

  /// The lines below the title.
  final List<String> details;

  /// The state, and the block of a blocked player.
  final List<StatusBadge> badges;

  /// Every fact on the card. The facts are one node for a screen reader.
  final String semanticsLabel;

  /// A sentence below the badges.
  final Widget? note;

  /// The three-dot menu, which keeps its own node.
  final Widget? menu;

  /// The rows of actions, from top to bottom.
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final menu = this.menu;
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: TokenSpacing.xl,
        vertical: TokenSpacing.sm,
      ),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(TokenSpacing.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: TokenSpacing.lg,
            children: [
              // The menu lies over the end of the first lines. The badges
              // below it have the full width, so the longest one fits on one
              // line of a small phone. The screen reader reads the card and
              // then the menu.
              Semantics(
                container: true,
                explicitChildNodes: true,
                child: Stack(
                  children: [
                    Semantics(
                      container: true,
                      sortKey: const OrdinalSortKey(0),
                      label: semanticsLabel,
                      excludeSemantics: true,
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: TokenSpacing.md,
                        children: [
                          TailTagAvatar(
                            name: suitName,
                            kind: AvatarKind.fursuit,
                            imageUrl: photoUrl,
                          ),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              spacing: TokenSpacing.xs,
                              children: [
                                for (final line in [
                                  Text(
                                    title,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: theme.textTheme.titleMedium,
                                  ),
                                  for (final detail in details)
                                    Text(
                                      detail,
                                      style: theme.textTheme.bodyMedium
                                          ?.copyWith(
                                            color: theme
                                                .colorScheme
                                                .onSurfaceVariant,
                                          ),
                                    ),
                                ])
                                  Padding(
                                    padding: EdgeInsetsDirectional.only(
                                      end: menu == null
                                          ? 0
                                          : TokenSize.minTarget +
                                                TokenSpacing.xs,
                                    ),
                                    child: line,
                                  ),
                                Wrap(
                                  spacing: TokenSpacing.sm,
                                  runSpacing: TokenSpacing.xs,
                                  children: badges,
                                ),
                                ?note,
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (menu != null)
                      PositionedDirectional(
                        top: 0,
                        end: 0,
                        child: Semantics(
                          sortKey: const OrdinalSortKey(1),
                          child: menu,
                        ),
                      ),
                  ],
                ),
              ),
              ...actions,
            ],
          ),
        ),
      ),
    );
  }
}

/// Two actions of equal width, [start] and then [end], far enough apart for a
/// fursuit paw. Above a text scale of 1.3 they stack in the same order (#639
/// G10).
class RequestActionPair extends StatelessWidget {
  /// Creates the pair.
  const new({required this.start, required this.end, super.key});

  /// The action at the start.
  final Widget start;

  /// The action at the end.
  final Widget end;

  @override
  Widget build(BuildContext context) {
    final largeText =
        MediaQuery.textScalerOf(context).scale(1) >
        StatusBadge.maxBesideTitleTextScale;
    if (largeText) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: TokenSpacing.lg,
        children: [start, end],
      );
    }
    return Row(
      spacing: TokenSpacing.lg,
      children: [
        Expanded(child: start),
        Expanded(child: end),
      ],
    );
  }
}
