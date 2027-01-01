import "dart:async";
import "dart:math" as math;

import "package:flutter/semantics.dart";
import "package:flutter/services.dart";
import "package:flutter_riverpod/flutter_riverpod.dart";
import "package:material_ui/material_ui.dart";
import "package:tailtag_mobile/core/catches/camera_permission.dart";
import "package:tailtag_mobile/core/catches/catch_providers.dart";
import "package:tailtag_mobile/core/catches/qr_scanner.dart";
import "package:tailtag_mobile/core/conventions/convention.dart";
import "package:tailtag_mobile/core/ui/delayed_visibility.dart";
import "package:tailtag_mobile/core/ui/tailtag_theme.dart";
import "package:tailtag_mobile/core/ui/tokens.dart";
import "package:tailtag_mobile/core/ui/ui_strings.dart";
import "package:tailtag_mobile/core/ui/widgets/status_banner.dart";
import "package:tailtag_mobile/core/ui/widgets/tailtag_button.dart";
import "package:tailtag_mobile/features/catches/catch_strings.dart";
import "package:tailtag_mobile/features/catches/catches_controller.dart";
import "package:tailtag_mobile/features/catches/requests_controller.dart";
import "package:tailtag_mobile/features/catches/scan_controller.dart";
import "package:tailtag_mobile/features/catches/scan_views.dart";

/// The full-screen scanner: camera, preview, confirm, and one outcome.
class ScanScreen extends ConsumerStatefulWidget {
  /// Creates the scanner for the selected [convention].
  const new({
    required this.convention,
    required this.onOpenRequests,
    required this.onOpenCatches,
    required this.onReloadHome,
    required this.onClose,
    super.key,
  });

  /// The selected convention of the home.
  final Convention convention;

  /// Closes the scanner and opens the request list.
  final VoidCallback onOpenRequests;

  /// Closes the scanner and opens the collection.
  final VoidCallback onOpenCatches;

  /// Reads the home state again.
  final VoidCallback onReloadHome;

  /// Closes the scanner and shows the home.
  final VoidCallback onClose;

  @override
  ConsumerState<ScanScreen> createState() => _ScanScreenState();
}

class _ScanScreenState extends ConsumerState<ScanScreen>
    with WidgetsBindingObserver {
  /// Null while the status read runs.
  CameraAccess? _access;
  QrScanner? _scanner;
  bool _scannerFailed = false;
  bool _torchOn = false;

  CameraPermission get _permission => ref.read(cameraPermissionProvider);

  /// The convention that the scanner opened for. A home reload after a
  /// convention change must not swap the scan, or the change message would
  /// vanish and a new scan could start at a closed convention (#511 AC13).
  late final Convention _convention = widget.convention;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_readAccess());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_scanner?.dispose());
    _scanner = null;
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final scanner = _scanner;
    switch (state) {
      case AppLifecycleState.resumed:
        if (_access == CameraAccess.granted) {
          // MobileScanner follows the lifecycle only for a controller that
          // it owns, so the screen starts the camera again (#511 AC9).
          if (scanner != null) {
            unawaited(_guard(scanner.start));
          }
        } else {
          // The player can change the permission in Settings and come back.
          unawaited(_readAccess());
        }
      case AppLifecycleState.inactive ||
          AppLifecycleState.hidden ||
          AppLifecycleState.paused:
        if (scanner != null) {
          unawaited(_guard(scanner.stop));
          // The camera stop turns the flashlight off.
          if (_torchOn) {
            setState(() => _torchOn = false);
          }
        }
      case AppLifecycleState.detached:
        return;
    }
  }

  /// Runs a camera call. A failure shows the scanner banner and is never
  /// logged, because a camera error can hold scanned text.
  Future<void> _guard(Future<void> Function() call) async {
    try {
      await call();
    } on Object {
      _onScannerError();
    }
  }

  Future<void> _readAccess() async {
    final access = await _permission.status();
    if (!mounted) {
      return;
    }
    // After a refusal Android can still report a permission that it would
    // ask for again. The screen keeps the Settings path then, and leaves it
    // only when the camera is allowed (#511 AC8).
    if (_access == CameraAccess.denied && access == CameraAccess.undecided) {
      return;
    }
    setState(() => _access = access);
  }

  Future<void> _turnOnCamera() async {
    final access = await _permission.request();
    if (mounted) {
      setState(() => _access = access);
    }
  }

  /// The camera session of the current scan. A new scan gets a new session,
  /// so the same tag can be read again.
  QrScanner _session() =>
      _scanner ??= ref.read(qrScannerFactoryProvider).call();

  void _endSession() {
    final scanner = _scanner;
    _scanner = null;
    _torchOn = false;
    if (scanner != null) {
      unawaited(scanner.dispose());
    }
  }

  void _restartScanner() {
    _endSession();
    setState(() => _scannerFailed = false);
  }

  void _onCode(String raw) {
    final controller = ref.read(
      scanControllerProvider(_convention.id).notifier,
    );
    if (controller.read(raw)) {
      unawaited(HapticFeedback.mediumImpact());
      unawaited(
        SemanticsService.sendAnnouncement(
          View.of(context),
          CatchStrings.tagFound,
          Directionality.of(context),
        ),
      );
    }
  }

  void _onScannerError() {
    if (mounted && !_scannerFailed) {
      _endSession();
      setState(() => _scannerFailed = true);
    }
  }

  Future<void> _toggleTorch() async {
    final scanner = _scanner;
    if (scanner == null) {
      return;
    }
    await scanner.toggleTorch();
    if (mounted) {
      setState(() => _torchOn = !_torchOn);
    }
  }

  @override
  Widget build(BuildContext context) {
    final provider = scanControllerProvider(_convention.id);
    ref.listen(provider, (previous, next) {
      if (next.phase != ScanPhase.scanning) {
        _endSession();
      }
      final result = next.result;
      if (result == previous?.result) {
        return;
      }
      // The haptic belongs to the answer, and it stays with reduced motion
      // (#577 AC20).
      if (result == ScanResult.pending || result == ScanResult.approved) {
        unawaited(HapticFeedback.successNotification());
      }
      if (reloadHomeResults.contains(result)) {
        widget.onReloadHome();
      }
      // A catch changes the collection, and a request changes the request
      // list, so a live section reads again (#511 AC25, AC29). A section
      // that is not alive reads when it opens.
      if (result == ScanResult.approved || result == ScanResult.alreadyCaught) {
        final catches = catchesControllerProvider(_convention.id);
        if (ref.read(catches.exists)) {
          unawaited(ref.read(catches.notifier).read());
        }
      }
      if (result == ScanResult.pending ||
          result == ScanResult.alreadyPending ||
          result == ScanResult.approved) {
        if (ref.read(requestsControllerProvider.exists)) {
          unawaited(ref.read(requestsControllerProvider.notifier).read());
        }
      }
    });
    final state = ref.watch(provider);
    final controller = ref.read(provider.notifier);
    return Scaffold(
      // Only the report sheet above this screen takes text, and it moves
      // above the keyboard itself.
      resizeToAvoidBottomInset: false,
      // After the scan, the title no longer says what the screen shows.
      appBar: AppBar(
        title: state.phase == ScanPhase.scanning
            ? const Text(CatchStrings.scanTag)
            : null,
      ),
      body: SafeArea(
        child: switch (state.phase) {
          ScanPhase.scanning => _camera(state),
          ScanPhase.previewing => const _Loading(),
          ScanPhase.preview || ScanPhase.submitting => switch (state.preview) {
            null => const _Loading(),
            final preview => ScanPreviewView(
              preview: preview,
              submitting: state.phase == ScanPhase.submitting,
              conventionName: _convention.name,
              reportSubject: controller.reportSubject,
              onConfirm: controller.confirm,
              onScanAnother: controller.scanAgain,
            ),
          },
          ScanPhase.result => ScanResultView(
            state: state,
            convention: _convention,
            onRetry: controller.retry,
            onScanAnother: controller.scanAgain,
            onOpenRequests: widget.onOpenRequests,
            onOpenCatches: _openCatches,
            onClose: widget.onClose,
          ),
        },
      ),
    );
  }

  /// Opens the collection with the filter on the convention of the scan, so
  /// the new catch shows (#638 G16). The collection belongs to the selected
  /// convention, which can change while the result shows.
  void _openCatches() {
    final catches = catchesControllerProvider(widget.convention.id);
    unawaited(ref.read(catches.notifier).select(_convention.id));
    widget.onOpenCatches();
  }

  Widget _camera(ScanState state) {
    return switch (_access) {
      null => const _Loading(),
      CameraAccess.undecided => _CameraMessage(
        key: const Key("scan-camera-intro"),
        message: CatchStrings.cameraIntro,
        action: TailTagButton(
          key: const Key("scan-turn-on-camera"),
          label: CatchStrings.turnOnCamera,
          onPressed: _turnOnCamera,
        ),
      ),
      CameraAccess.denied => _CameraMessage(
        key: const Key("scan-camera-denied"),
        message: CatchStrings.cameraDenied,
        action: TailTagButton(
          key: const Key("scan-open-settings"),
          label: CatchStrings.openSettings,
          onPressed: () => unawaited(_permission.openSettings()),
        ),
      ),
      CameraAccess.granted => _liveCamera(state),
    };
  }

  Widget _liveCamera(ScanState state) {
    if (_scannerFailed) {
      return Padding(
        padding: const EdgeInsets.all(TokenSpacing.xl),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: TokenSpacing.lg,
          children: [
            StatusBanner(
              key: const Key("scan-banner"),
              tone: StatusTone.warning,
              message: CatchStrings.scannerNotReady,
              actionLabel: UiStrings.tryAgain,
              onAction: _restartScanner,
            ),
          ],
        ),
      );
    }
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Stack(
      fit: StackFit.expand,
      children: [
        Positioned.fill(
          child: Semantics(
            key: const Key("scan-viewfinder"),
            label: CatchStrings.viewfinderLabel,
            image: true,
            child: ExcludeSemantics(
              child: _session().buildView(
                onCode: _onCode,
                onError: _onScannerError,
              ),
            ),
          ),
        ),
        Positioned.fill(
          child: IgnorePointer(
            child: ExcludeSemantics(
              child: CustomPaint(
                painter: _ReticlePainter(
                  scrimColor: scheme.scrim.withValues(alpha: 0.35),
                  // The camera picture has no theme, so the corners and the
                  // flashlight use colors that both themes share.
                  bracketColor: scheme.primaryFixed,
                ),
              ),
            ),
          ),
        ),
        Positioned(
          top: TokenSpacing.lg,
          left: TokenSpacing.lg,
          right: TokenSpacing.lg,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            spacing: TokenSpacing.sm,
            children: [
              DecoratedBox(
                decoration: BoxDecoration(
                  color: scheme.inverseSurface,
                  borderRadius: BorderRadius.circular(TokenRadius.large),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: TokenSpacing.lg,
                    vertical: TokenSpacing.sm,
                  ),
                  child: Text(
                    CatchStrings.pointCamera,
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: scheme.onInverseSurface,
                    ),
                  ),
                ),
              ),
              if (state.notATag)
                const StatusBanner(
                  key: Key("scan-banner"),
                  tone: StatusTone.warning,
                  message: CatchStrings.notATag,
                ),
            ],
          ),
        ),
        Positioned(
          left: 0,
          right: 0,
          bottom: TokenSpacing.xl,
          child: Center(
            child: Material(
              color: _torchOn ? scheme.primaryFixed : scheme.onPrimaryFixed,
              shape: const CircleBorder(),
              elevation: TokenElevation.level2,
              child: IconButton(
                key: const Key("scan-torch"),
                constraints: const BoxConstraints(
                  minWidth: TokenSize.minTarget,
                  minHeight: TokenSize.minTarget,
                ),
                tooltip: _torchOn
                    ? CatchStrings.torchOff
                    : CatchStrings.torchOn,
                color: _torchOn ? scheme.onPrimaryFixed : scheme.primaryFixed,
                icon: Icon(
                  _torchOn ? Icons.flashlight_off : Icons.flashlight_on,
                ),
                onPressed: _toggleTorch,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Paints a soft scrim around a centered square cutout with corner brackets.
class _ReticlePainter extends CustomPainter {
  const new({required this.scrimColor, required this.bracketColor});

  final Color scrimColor;
  final Color bracketColor;

  @override
  void paint(Canvas canvas, Size size) {
    final side = math.min(240, size.shortestSide * 0.65).toDouble();
    final rect = Rect.fromCenter(
      center: size.center(Offset.zero),
      width: side,
      height: side,
    );
    final cutout = RRect.fromRectAndRadius(
      rect,
      const Radius.circular(TokenRadius.large),
    );
    final scrimPath = Path()
      ..addRect(Offset.zero & size)
      ..addRRect(cutout)
      ..fillType = PathFillType.evenOdd;
    canvas.drawPath(scrimPath, Paint()..color = scrimColor);

    final bracket = Paint()
      ..color = bracketColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round;
    const arm = 24.0;
    const r = TokenRadius.large;
    final corners = [
      Path()
        ..moveTo(rect.left, rect.top + arm)
        ..lineTo(rect.left, rect.top + r)
        ..quadraticBezierTo(rect.left, rect.top, rect.left + r, rect.top)
        ..lineTo(rect.left + arm, rect.top),
      Path()
        ..moveTo(rect.right - arm, rect.top)
        ..lineTo(rect.right - r, rect.top)
        ..quadraticBezierTo(rect.right, rect.top, rect.right, rect.top + r)
        ..lineTo(rect.right, rect.top + arm),
      Path()
        ..moveTo(rect.left, rect.bottom - arm)
        ..lineTo(rect.left, rect.bottom - r)
        ..quadraticBezierTo(rect.left, rect.bottom, rect.left + r, rect.bottom)
        ..lineTo(rect.left + arm, rect.bottom),
      Path()
        ..moveTo(rect.right - arm, rect.bottom)
        ..lineTo(rect.right - r, rect.bottom)
        ..quadraticBezierTo(
          rect.right,
          rect.bottom,
          rect.right,
          rect.bottom - r,
        )
        ..lineTo(rect.right, rect.bottom - arm),
    ];
    for (final path in corners) {
      canvas.drawPath(path, bracket);
    }
  }

  @override
  bool shouldRepaint(_ReticlePainter oldDelegate) =>
      oldDelegate.scrimColor != scrimColor ||
      oldDelegate.bracketColor != bracketColor;
}

class _Loading extends StatelessWidget {
  const new();

  @override
  Widget build(BuildContext context) {
    return const DelayedVisibility(
      child: Center(
        child: CircularProgressIndicator(semanticsLabel: UiStrings.loading),
      ),
    );
  }
}

class _CameraMessage extends StatelessWidget {
  const new({required this.message, required this.action, super.key});

  final String message;
  final Widget action;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(TokenSpacing.xl),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: TokenSpacing.lg,
        children: [
          Text(message, style: Theme.of(context).textTheme.bodyLarge),
          action,
        ],
      ),
    );
  }
}
