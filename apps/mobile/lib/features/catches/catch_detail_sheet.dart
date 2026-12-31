import "dart:async";

import "package:flutter_riverpod/flutter_riverpod.dart";
import "package:flutter_riverpod/misc.dart";
import "package:material_ui/material_ui.dart";
import "package:tailtag_mobile/core/catches/catch_models.dart";
import "package:tailtag_mobile/core/reports/report_models.dart";
import "package:tailtag_mobile/core/reports/report_sheet.dart";
import "package:tailtag_mobile/core/reports/report_strings.dart";
import "package:tailtag_mobile/core/ui/tokens.dart";
import "package:tailtag_mobile/core/ui/widgets/tailtag_avatar.dart";
import "package:tailtag_mobile/core/ui/widgets/tailtag_button.dart";
import "package:tailtag_mobile/features/catches/catch_strings.dart";

/// Shows the caught suit photo, full name, convention, caught time, optional
/// plain-text bio, and a Report suit action (#574 G2).
///
/// [catches] is the list that shows [caught]. The open sheet follows it, so it
/// closes when a new read says that the suit is not available (#574). With
/// [closeWhenMissing], it also closes when the list no longer has the catch.
Future<void> showCatchDetail(
  BuildContext parentContext, {
  required CaughtFursuit caught,
  required ProviderListenable<List<CaughtFursuit>?> catches,
  bool closeWhenMissing = true,
}) async {
  final suitName = caught.fursuit.name;
  if (!caught.fursuit.available || suitName == null) {
    return;
  }
  await showModalBottomSheet<void>(
    context: parentContext,
    showDragHandle: true,
    useSafeArea: true,
    isScrollControlled: true,
    builder: (sheetContext) => _CatchDetailSheet(
      catches: catches,
      closeWhenMissing: closeWhenMissing,
      initialCaught: caught,
      onReport: () {
        Navigator.of(sheetContext).pop();
        if (parentContext.mounted) {
          unawaited(
            showReportSheet(
              parentContext,
              ReportSubject.suitFromCatch(caught.id),
            ),
          );
        }
      },
    ),
  );
}

class _CatchDetailSheet extends ConsumerStatefulWidget {
  const new({
    required this.catches,
    required this.closeWhenMissing,
    required this.initialCaught,
    required this.onReport,
  });

  final ProviderListenable<List<CaughtFursuit>?> catches;
  final bool closeWhenMissing;
  final CaughtFursuit initialCaught;
  final VoidCallback onReport;

  @override
  ConsumerState<_CatchDetailSheet> createState() => _CatchDetailSheetState();
}

class _CatchDetailSheetState extends ConsumerState<_CatchDetailSheet> {
  bool _closing = false;

  /// The catch as the last list that had it shows it.
  late CaughtFursuit _latest = widget.initialCaught;

  void _closeSoon() {
    if (_closing) {
      return;
    }
    _closing = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        Navigator.of(context).pop();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final catches = ref.watch(widget.catches);
    CaughtFursuit? current = _latest;
    if (catches != null) {
      final listed = catches
          .where((item) => item.id == widget.initialCaught.id)
          .firstOrNull;
      _latest = listed ?? _latest;
      current = widget.closeWhenMissing ? listed : _latest;
    }
    final suitName = current != null && current.fursuit.available
        ? current.fursuit.name
        : null;
    if (current == null || suitName == null) {
      _closeSoon();
      return const SizedBox.shrink();
    }
    final theme = Theme.of(context);
    final bio = current.fursuit.bio ?? "";
    final time = CatchStrings.instant(context, current.caughtAt);
    return SafeArea(
      child: SingleChildScrollView(
        key: const Key("catch-detail-sheet"),
        padding: const EdgeInsets.fromLTRB(
          TokenSpacing.xl,
          0,
          TokenSpacing.xl,
          TokenSpacing.xl,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: TokenSpacing.md,
          children: [
            Center(
              child: TailTagAvatar(
                name: suitName,
                kind: AvatarKind.fursuit,
                imageUrl: current.fursuit.photoUrl?.toString(),
                size: AvatarSize.photo,
              ),
            ),
            Semantics(
              header: true,
              child: Text(
                suitName,
                key: const Key("catch-detail-name"),
                textAlign: TextAlign.center,
                style: theme.textTheme.titleLarge,
              ),
            ),
            Text(
              "${current.conventionName}\n$time",
              key: const Key("catch-detail-meta"),
              textAlign: TextAlign.center,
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
            const SizedBox(height: TokenSpacing.xs),
            Align(
              child: TailTagButton(
                key: const Key("catch-detail-report"),
                label: ReportStrings.reportSuit,
                icon: Icons.flag_outlined,
                variant: TailTagButtonVariant.secondaryText,
                onPressed: widget.onReport,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
