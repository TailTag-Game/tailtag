import "dart:async";

import "package:material_ui/material_ui.dart";
import "package:tailtag_mobile/core/reports/report_models.dart";
import "package:tailtag_mobile/core/reports/report_sheet.dart";
import "package:tailtag_mobile/core/reports/report_strings.dart";

/// The overflow menu of a suit or a player, with one item that opens the
/// report sheet for [subject].
///
/// The item reads "Report suit" or "Report player". A screen reader says
/// "Report" and [targetName], so a list of rows stays distinct.
class ReportMenuButton extends StatelessWidget {
  /// Creates the menu for [subject]. [targetName] is the suit name or the
  /// player handle, as the row shows it.
  const new({required this.subject, required this.targetName, super.key});

  /// What the menu reports.
  final ReportSubject subject;

  /// The suit name or the player handle, for screen readers.
  final String targetName;

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<ReportTarget>(
      icon: Icon(Icons.adaptive.more),
      tooltip: ReportStrings.moreFor(targetName),
      onSelected: (_) => unawaited(showReportSheet(context, subject)),
      itemBuilder: (context) => [
        PopupMenuItem<ReportTarget>(
          value: subject.target,
          child: Semantics(
            label: ReportStrings.reportNamed(targetName),
            excludeSemantics: true,
            child: Text(ReportStrings.reportTarget(subject.target)),
          ),
        ),
      ],
    );
  }
}
