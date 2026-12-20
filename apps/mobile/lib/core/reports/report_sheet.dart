import "dart:async";

import "package:flutter/services.dart";
import "package:flutter_riverpod/flutter_riverpod.dart";
import "package:material_ui/material_ui.dart";
import "package:tailtag_mobile/core/api/api_failure.dart";
import "package:tailtag_mobile/core/auth/auth_providers.dart";
import "package:tailtag_mobile/core/reports/report_models.dart";
import "package:tailtag_mobile/core/reports/report_providers.dart";
import "package:tailtag_mobile/core/reports/report_strings.dart";
import "package:tailtag_mobile/core/ui/generic_error.dart";
import "package:tailtag_mobile/core/ui/tailtag_theme.dart";
import "package:tailtag_mobile/core/ui/tokens.dart";
import "package:tailtag_mobile/core/ui/ui_strings.dart";
import "package:tailtag_mobile/core/ui/widgets/status_banner.dart";
import "package:tailtag_mobile/core/ui/widgets/tailtag_button.dart";

/// The longest note that the server takes.
const int reportNoteMaxLength = 500;

/// Opens the report sheet for [subject]. When the report arrives, the sheet
/// closes and a snackbar on the calling screen says so.
Future<void> showReportSheet(
  BuildContext context,
  ReportSubject subject,
) async {
  final messenger = ScaffoldMessenger.of(context);
  final sent = await showModalBottomSheet<bool>(
    context: context,
    showDragHandle: true,
    useSafeArea: true,
    isScrollControlled: true,
    builder: (context) => ReportSheet(subject: subject),
  );
  if (sent ?? false) {
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(content: Text(ReportStrings.thanks)));
  }
}

/// The reasons of one target, a note, and a send button. It pops true after
/// the server took the report, and stays open on any failure so the player
/// can send again.
class ReportSheet extends ConsumerStatefulWidget {
  /// Creates the sheet for [subject].
  const new({required this.subject, super.key});

  /// What the player reports.
  final ReportSubject subject;

  @override
  ConsumerState<ReportSheet> createState() => _ReportSheetState();
}

class _ReportSheetState extends ConsumerState<ReportSheet> {
  final _note = TextEditingController();
  ReportReason? _reason;
  bool _sending = false;
  StatusBanner? _banner;

  @override
  void initState() {
    super.initState();
    // The counter shows the code point count, so it updates on each edit.
    _note.addListener(_onNoteChanged);
  }

  @override
  void dispose() {
    _note
      ..removeListener(_onNoteChanged)
      ..dispose();
    super.dispose();
  }

  void _onNoteChanged() => setState(() {});

  Future<void> _send() async {
    final reason = _reason;
    if (reason == null || _sending) {
      return;
    }
    setState(() {
      _sending = true;
      _banner = null;
    });
    // Read the session now: the app can close this sheet before the
    // request returns, and a closed sheet cannot read providers.
    final session = ref.read(authSessionProvider);
    try {
      await ref
          .read(reportRepositoryProvider)
          .submit(widget.subject, reason, note: _note.text);
      if (mounted) {
        Navigator.of(context).pop(true);
      }
    } on ApiFailure catch (failure) {
      if (failure is ApiUnauthenticatedFailure) {
        // If the session ended, the entry stage moves and the app closes
        // this sheet.
        await session.recheckSession();
      }
      if (mounted) {
        setState(() {
          _sending = false;
          _banner = _bannerFor(failure);
        });
      }
    }
  }

  StatusBanner? _bannerFor(ApiFailure failure) {
    switch (failure) {
      case ApiCancelledFailure():
        return null;
      case ApiRateLimitedFailure():
        return const StatusBanner(
          key: Key("report-error"),
          tone: StatusTone.warning,
          message: ReportStrings.limited,
        );
      case ApiNotFoundFailure():
        return const StatusBanner(
          key: Key("report-error"),
          tone: StatusTone.warning,
          message: ReportStrings.gone,
        );
      case ApiConflictFailure(code: "self_report_not_allowed"):
        return const StatusBanner(
          key: Key("report-error"),
          tone: StatusTone.warning,
          message: ReportStrings.ownContent,
        );
      default:
        final generic = genericErrorFor(failure) ?? GenericError.unknown;
        return StatusBanner(
          key: const Key("report-error"),
          tone: StatusTone.error,
          message: generic.message,
          actionLabel: UiStrings.tryAgain,
          onAction: () => unawaited(_send()),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final target = widget.subject.target;
    return PopScope(
      canPop: !_sending,
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          TokenSpacing.xl,
          0,
          TokenSpacing.xl,
          TokenSpacing.lg + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: TokenSpacing.md,
          children: [
            Semantics(
              header: true,
              child: Text(
                ReportStrings.reportTarget(target),
                style: textTheme.titleLarge,
              ),
            ),
            Text(ReportStrings.prompt, style: textTheme.bodyMedium),
            IgnorePointer(
              ignoring: _sending,
              child: RadioGroup<ReportReason>(
                groupValue: _reason,
                onChanged: (value) => setState(() => _reason = value),
                child: Column(
                  children: [
                    for (final reason in ReportReason.forTarget(target))
                      RadioListTile<ReportReason>(
                        key: Key("report-reason-${reason.name}"),
                        value: reason,
                        title: Text(ReportStrings.reason(reason)),
                      ),
                  ],
                ),
              ),
            ),
            TextField(
              key: const Key("report-note"),
              controller: _note,
              enabled: !_sending,
              // The server counts Unicode code points, not the characters
              // that TextField.maxLength counts.
              inputFormatters: const [_CodePointLimit(reportNoteMaxLength)],
              buildCounter:
                  (
                    context, {
                    required currentLength,
                    required isFocused,
                    maxLength,
                  }) => Text(
                    "${_note.text.runes.length}/$reportNoteMaxLength",
                    style: textTheme.bodySmall,
                  ),
              maxLines: 3,
              minLines: 3,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                labelText: ReportStrings.noteLabel,
                alignLabelWithHint: true,
              ),
            ),
            ?_banner,
            TailTagButton(
              key: const Key("report-send"),
              label: ReportStrings.send,
              loading: _sending,
              onPressed: _reason == null || _sending
                  ? null
                  : () => unawaited(_send()),
            ),
          ],
        ),
      ),
    );
  }
}

/// Keeps the note within [limit] Unicode code points, the unit that the
/// server counts. A longer paste is cut at the limit.
final class _CodePointLimit extends TextInputFormatter {
  const new(this.limit);

  final int limit;

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final runes = newValue.text.runes;
    if (runes.length <= limit) {
      return newValue;
    }
    final text = String.fromCharCodes(runes.take(limit));
    return TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }
}
