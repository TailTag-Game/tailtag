import "dart:math" as math;

import "package:flutter_riverpod/flutter_riverpod.dart";
import "package:flutter_riverpod/misc.dart";
import "package:material_ui/material_ui.dart";
import "package:tailtag_mobile/core/catches/catch_models.dart";
import "package:tailtag_mobile/core/reports/report_menu_button.dart";
import "package:tailtag_mobile/core/reports/report_models.dart";
import "package:tailtag_mobile/core/ui/tokens.dart";
import "package:tailtag_mobile/core/ui/widgets/status_badge.dart";
import "package:tailtag_mobile/features/catches/catch_strings.dart";
import "package:tailtag_mobile/features/catches/suit_photo.dart";

/// Opens the full-screen detail of [caught], above the navigation bar
/// (#638 G1). A suit that is not available has no detail.
///
/// [catches] is the list that shows [caught]. The open screen follows it, so
/// it shows new text, and it hides a suit that is no longer available. A
/// reload can leave the catch out, because it reads only the first page. The
/// screen then keeps the last data (#638 G2).
Future<void> showCatchDetail(
  BuildContext context, {
  required CaughtFursuit caught,
  required ProviderListenable<List<CaughtFursuit>?> catches,
}) async {
  if (!caught.fursuit.available) {
    return;
  }
  await Navigator.of(context, rootNavigator: true).push<void>(
    MaterialPageRoute<void>(
      builder: (context) => CatchDetailScreen(caught: caught, catches: catches),
    ),
  );
}

/// One caught suit: its photo, name, convention, catch time, and plain-text
/// bio, with the report action in the top bar.
class CatchDetailScreen extends ConsumerStatefulWidget {
  /// Creates the screen. See [showCatchDetail].
  const new({required this.caught, required this.catches, super.key});

  /// The catch that the player opened.
  final CaughtFursuit caught;

  /// The list that has the catch.
  final ProviderListenable<List<CaughtFursuit>?> catches;

  @override
  ConsumerState<CatchDetailScreen> createState() => _CatchDetailScreenState();
}

class _CatchDetailScreenState extends ConsumerState<CatchDetailScreen> {
  /// The catch as the last list that had it shows it.
  late CaughtFursuit _latest = widget.caught;

  @override
  Widget build(BuildContext context) {
    _latest =
        ref
            .watch(widget.catches)
            ?.where((item) => item.id == widget.caught.id)
            .firstOrNull ??
        _latest;
    final caught = _latest;
    final suitName = caught.fursuit.available ? caught.fursuit.name : null;
    return Scaffold(
      key: const Key("catch-detail"),
      appBar: AppBar(
        actions: [
          if (suitName != null)
            ReportMenuButton(
              key: const Key("catch-detail-report"),
              subject: ReportSubject.suitFromCatch(caught.id),
              targetName: suitName,
            ),
        ],
      ),
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) => _content(
            context,
            caught,
            suitName,
            math.min(constraints.maxWidth, constraints.maxHeight) -
                TokenSpacing.lg * 2,
          ),
        ),
      ),
    );
  }

  /// The content with a photo of [side].
  Widget _content(
    BuildContext context,
    CaughtFursuit caught,
    String? suitName,
    double side,
  ) {
    final theme = Theme.of(context);
    final bio = suitName == null ? "" : caught.fursuit.bio ?? "";
    Text name({Color? color}) => Text(
      suitName ?? CatchStrings.unavailableSuit,
      key: const Key("catch-detail-name"),
      style: theme.textTheme.titleLarge?.copyWith(color: color),
    );
    Text date({required Color color}) => Text(
      CatchStrings.instant(context, caught.caughtAt),
      key: const Key("catch-detail-date"),
      style: theme.textTheme.bodyMedium?.copyWith(color: color),
    );
    final overPhoto = (
      name: name(color: PhotoCaption.textColor),
      date: date(color: PhotoCaption.textColor),
    );
    // A long name can cover the photo in large text, and on a small photo in
    // landscape, so it moves below the photo. The paw icon has no photo to put
    // text on.
    final captioned =
        suitName != null &&
        MediaQuery.textScalerOf(context).scale(1) <=
            StatusBadge.maxBesideTitleTextScale &&
        PhotoCaption.fits(
          context,
          side: side,
          texts: [overPhoto.name, overPhoto.date],
        );
    final heading = [
      Semantics(header: true, child: captioned ? overPhoto.name : name()),
      if (captioned)
        overPhoto.date
      else
        date(color: theme.colorScheme.onSurfaceVariant),
    ];
    return SingleChildScrollView(
      padding: const EdgeInsets.all(TokenSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: TokenSpacing.md,
        children: [
          SuitPhoto(
            name: suitName ?? "",
            imageUrl: suitName == null
                ? null
                : caught.fursuit.photoUrl?.toString(),
            maxHeight: side,
            caption: captioned ? PhotoCaption(children: heading) : null,
          ),
          if (!captioned) ...heading,
          Text(
            caught.conventionName,
            key: const Key("catch-detail-convention"),
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          if (bio.isNotEmpty)
            Text(
              bio,
              key: const Key("catch-detail-bio"),
              style: theme.textTheme.bodyLarge,
            ),
        ],
      ),
    );
  }
}
