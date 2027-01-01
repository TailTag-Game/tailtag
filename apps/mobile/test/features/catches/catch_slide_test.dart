import "package:flutter/services.dart";
import "package:flutter_test/flutter_test.dart";
import "package:material_ui/material_ui.dart";
import "package:tailtag_mobile/core/ui/ui_strings.dart";
import "package:tailtag_mobile/core/ui/widgets/tailtag_avatar.dart";
import "package:tailtag_mobile/core/ui/widgets/tailtag_button.dart";

import "../../support/app_test_support.dart";
import "support/catch_screens.dart";

const _name = "Midnight Velvet";
const _phone = Size(360, 800);
const _landscape = Size(800, 360);

/// The haptics of the app, as the platform gets them.
const _tick = "HapticFeedbackType.selectionClick";
const _success = "HapticFeedbackType.successNotification";

Finder _key(String key) => find.byKey(Key(key));

int _sent(AppHarness app) => app.network.catchCount(submitRequest);

double _buttonTop(WidgetTester tester) =>
    tester.getTopLeft(_key("scan-confirm")).dy;

bool _spins(WidgetTester tester) => find
    .descendant(
      of: _key("scan-confirm"),
      matching: find.byType(CircularProgressIndicator),
    )
    .evaluate()
    .isNotEmpty;

/// The photo of the suit on the result.
Finder get _photo => find.descendant(
  of: _key("scan-result"),
  matching: find.byType(TailTagAvatar),
);

/// The app on the scan preview, with the haptics that it gives.
Future<(AppHarness, List<String>)> _preview(
  WidgetTester tester, {
  ScanAnswer? answer = ScanAnswer.sent,
  Size size = _phone,
  double textScale = 1,
}) async {
  final (app, scanners) = await openCatchesOnPhone(
    tester,
    size: size,
    textScale: textScale,
    answer: answer,
  );
  await openPreview(app, scanners);
  final haptics = <String>[];
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
    SystemChannels.platform,
    (call) async {
      if (call.method == "HapticFeedback.vibrate") {
        haptics.add(call.arguments as String);
      }
      return null;
    },
  );
  addTearDown(
    () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      null,
    ),
  );
  return (app, haptics);
}

/// Puts a finger on the button and moves it by each of [moves].
Future<TestGesture> _slide(WidgetTester tester, List<double> moves) async {
  final finger = await tester.startGesture(
    tester.getCenter(_key("scan-confirm")),
  );
  for (final move in moves) {
    await finger.moveBy(Offset(0, move));
    await tester.pump();
  }
  return finger;
}

/// Pumps short frames until the result shows, so its animation is at its
/// start.
Future<void> _untilResult(WidgetTester tester) async {
  for (var i = 0; i < 20 && _key("scan-result").evaluate().isEmpty; i++) {
    await tester.pump(const Duration(milliseconds: 1));
  }
  expect(_key("scan-result"), findsOneWidget);
}

/// Whether the photo of the result moves in the next 100 ms.
Future<bool> _photoMoves(WidgetTester tester) async {
  final before = tester.getCenter(_photo).dy;
  await tester.pump(const Duration(milliseconds: 100));
  return tester.getCenter(_photo).dy != before;
}

void _useMotion(WidgetTester tester, FakeAccessibilityFeatures features) {
  tester.platformDispatcher.accessibilityFeaturesTestValue = features;
  addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
}

/// The reduced motion setting of each system.
const _reducedMotion = <String, FakeAccessibilityFeatures>{
  "Remove animations on Android": FakeAccessibilityFeatures(
    disableAnimations: true,
  ),
  "Reduce Motion on the iPhone": FakeAccessibilityFeatures(reduceMotion: true),
};

void main() {
  group("the slide", () {
    testWidgets("at rest shows the label, an arrow, and the hint, and does not "
        "move (AC1)", (tester) async {
      await _preview(tester);

      expect(find.text("Catch $_name"), findsOneWidget);
      expect(find.text("Slide up"), findsOneWidget);
      expect(
        find.descendant(
          of: _key("scan-confirm"),
          matching: find.byIcon(Icons.arrow_upward),
        ),
        findsOneWidget,
      );
      expect(tester.hasRunningAnimations, isFalse);
    });

    for (final (label, size) in [
      ("portrait", _phone),
      ("landscape", _landscape),
    ]) {
      testWidgets("in $label follows the finger to 96 px and no further, and a "
          "full slide sends one catch (AC2, AC3)", (tester) async {
        final (app, haptics) = await _preview(tester, size: size);
        final rest = _buttonTop(tester);
        final content = tester.getTopLeft(_key("scan-preview")).dy;

        final finger = await _slide(tester, [-30, -20]);
        expect(_buttonTop(tester), rest - 50);
        await finger.moveBy(const Offset(0, -150));
        await tester.pump();
        expect(_buttonTop(tester), rest - 96);
        expect(tester.getTopLeft(_key("scan-preview")).dy, content);
        expect(_sent(app), 0, reason: "the finger is still down");

        await finger.up();
        await app.settle();
        expect(_sent(app), 1);
        expect(find.text("Catch sent"), findsOneWidget);
        expect(haptics, [_tick, _success]);
      });
    }

    for (final (label, moves, sends) in [
      ("just below the release point", [-40.0, -36.0], false),
      ("at the release point", [-40.0, -37.0], true),
      ("back down after the release point", [-40.0, -56.0, 60.0], false),
      ("a little down from far above the top", [-100.0, -50.0, 25.0], true),
      ("below its start after a slide down and up", [60.0, 40.0, -80.0], false),
    ]) {
      testWidgets(
        "that ends $label ${sends ? "sends" : "returns and sends "
                  "nothing"} (AC3, AC4)",
        (tester) async {
          final (app, _) = await _preview(tester);
          final rest = _buttonTop(tester);

          final finger = await _slide(tester, moves);
          await finger.up();
          await tester.pump();
          if (!sends) {
            final released = _buttonTop(tester);
            await tester.pump(const Duration(milliseconds: 100));
            expect(
              _buttonTop(tester),
              released < rest ? inExclusiveRange(released, rest) : rest,
            );
            await tester.pump(const Duration(milliseconds: 100));
            expect(_buttonTop(tester), rest);
          }
          await app.settle();

          expect(_sent(app), sends ? 1 : 0);
          expect(_key("scan-preview"), sends ? findsNothing : findsOneWidget);
          expect(_key("scan-slide"), sends ? findsNothing : findsOneWidget);
        },
      );
    }

    for (final MapEntry(key: label, value: interrupt)
        in <String, Future<void> Function(WidgetTester, TestGesture)>{
          "the system takes the touch": (tester, finger) => finger.cancel(),
          "the app loses the focus": (tester, finger) async {
            tester.binding.handleAppLifecycleStateChanged(
              AppLifecycleState.inactive,
            );
            await tester.pump();
            await finger.up();
            tester.binding.handleAppLifecycleStateChanged(
              AppLifecycleState.resumed,
            );
          },
          "the phone turns": (tester, finger) async {
            tester.view.physicalSize = _landscape;
            await tester.pump();
            await finger.up();
          },
        }.entries) {
      testWidgets("sends nothing when $label after the release point (AC5)", (
        tester,
      ) async {
        final (app, _) = await _preview(tester);

        final finger = await _slide(tester, [-40, -56]);
        await interrupt(tester, finger);
        await app.settle();

        expect(_sent(app), 0);
        final rest = _buttonTop(tester);
        await tester.pump(const Duration(seconds: 1));
        expect(_buttonTop(tester), rest);

        // The next slide works.
        await app.sendCatch();
        expect(_sent(app), 1);
      });
    }

    testWidgets("keeps the button at the top with a spinner after 500 ms, and "
        "takes no input, until the server answers (AC6, AC11)", (tester) async {
      final semantics = tester.ensureSemantics();
      final (app, haptics) = await _preview(tester, answer: null);
      final rest = _buttonTop(tester);

      final finger = await _slide(tester, [-40, -56]);
      await finger.up();
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 499));
      expect(_spins(tester), isFalse);
      await tester.pump(const Duration(milliseconds: 1));
      expect(_spins(tester), isTrue);
      expect(_buttonTop(tester), rest - 96);
      expect(
        tester.getSemantics(_key("scan-confirm")),
        isSemantics(label: "Catch $_name", value: UiStrings.loading),
      );
      expect(
        tester.widget<TailTagButton>(_key("scan-again")).onPressed,
        isNull,
      );

      await tester.dragFrom(
        tester.getCenter(_key("scan-confirm")) + const Offset(0, 96),
        const Offset(0, -96),
      );
      await app.settle();
      expect(_buttonTop(tester), rest - 96);
      expect(_sent(app), 1);
      expect(haptics, [_tick], reason: "the server did not answer");

      // The turn of the phone builds the button again.
      tester.view.physicalSize = _landscape;
      await app.settle();
      expect(_buttonTop(tester), tester.getTopLeft(_key("scan-again")).dy - 96);

      app.network.releaseCatch(0, ScanAnswer.sent.reply);
      await app.settle();
      expect(find.text("Catch sent"), findsOneWidget);
      expect(haptics, [_tick, _success]);
      semantics.dispose();
    });

    testWidgets("gives a tick each time it passes the release point on the way "
        "up (AC19)", (tester) async {
      final (_, haptics) = await _preview(tester);

      final finger = await _slide(tester, [-40, -36]);
      expect(haptics, isEmpty);
      await finger.moveBy(const Offset(0, -1));
      await finger.moveBy(const Offset(0, -10));
      expect(haptics, [_tick]);
      await finger.moveBy(const Offset(0, 30));
      expect(haptics, [_tick]);
      await finger.moveBy(const Offset(0, -30));
      expect(haptics, [_tick, _tick]);
      await finger.cancel();
      await tester.pumpAndSettle();
    });
  });

  group("no slide", () {
    testWidgets("a tap sends nothing and shows the plain button, which "
        "ignores 500 ms and then sends (AC7, AC8)", (tester) async {
      final (app, haptics) = await _preview(tester);
      final rest = _buttonTop(tester);

      await tester.tap(_key("scan-slide"));
      await tester.pump(const Duration(milliseconds: 100));
      expect(_key("scan-slide"), findsNothing);
      expect(find.text("Slide up"), findsNothing);
      expect(find.text("Catch $_name"), findsOneWidget);
      expect(_buttonTop(tester), rest);

      await tester.tap(_key("scan-confirm"));
      await tester.pump(const Duration(milliseconds: 399));
      await tester.tap(_key("scan-confirm"));
      await tester.pump();
      expect(_sent(app), 0);

      await tester.pump(const Duration(milliseconds: 1));
      await app.tap("scan-confirm");
      expect(_sent(app), 1);
      expect(haptics, [_success]);
      expect(_key("catch-ring"), findsOneWidget);
    });

    testWidgets("the plain button stays when the phone turns (AC9)", (
      tester,
    ) async {
      final (app, _) = await _preview(tester);
      await app.tap("scan-slide");

      tester.view.physicalSize = _landscape;
      await app.settle();
      expect(_key("scan-slide"), findsNothing);
      expect(_key("scan-confirm"), findsOneWidget);
    });

    testWidgets("a screen reader and a switch see one button, and one "
        "activation sends (AC10)", (tester) async {
      final semantics = tester.ensureSemantics();
      final (app, _) = await _preview(tester);

      expect(find.semantics.byLabel("Slide up"), findsNothing);
      expect(find.semantics.byLabel("Catch $_name"), findsOne);
      expect(
        tester.getSemantics(_key("scan-confirm")),
        isSemantics(
          label: "Catch $_name",
          isButton: true,
          isEnabled: true,
          hasTapAction: true,
        ),
      );
      tester.semantics.tap(find.semantics.byLabel("Catch $_name"));
      await app.settle();

      expect(_sent(app), 1);
      semantics.dispose();
    });

    for (final key in [LogicalKeyboardKey.enter, LogicalKeyboardKey.space]) {
      testWidgets("${key.debugName} sends the catch, and the button shows the "
          "focus ring (AC10, AC11)", (tester) async {
        final (app, _) = await _preview(tester);
        final button = find.descendant(
          of: _key("scan-confirm"),
          matching: find.byType(FilledButton),
        );
        bool focused() => Focus.of(
          tester.element(
            find.descendant(of: button, matching: find.byType(Text)),
          ),
        ).hasPrimaryFocus;
        for (var i = 0; i < 10 && !focused(); i++) {
          await tester.sendKeyEvent(LogicalKeyboardKey.tab);
          await tester.pump();
        }
        expect(focused(), isTrue);
        await tester.pumpAndSettle();
        final shape = tester
            .widget<Material>(
              find.descendant(of: button, matching: find.byType(Material)),
            )
            .shape;
        expect((shape! as OutlinedBorder).side.width, greaterThan(0));

        await tester.sendKeyEvent(key);
        await app.settle();
        expect(_sent(app), 1);
      });
    }

    testWidgets("above a text scale of 1.3, the plain button sends with one "
        "tap, and a drag on it scrolls (AC12)", (tester) async {
      for (final (scale, slides) in [(1.3, true), (1.4, false)]) {
        final (app, _) = await _preview(
          tester,
          size: const Size(360, 640),
          textScale: scale,
        );
        expect(
          _key("scan-slide"),
          slides ? findsOneWidget : findsNothing,
          reason: "at $scale",
        );
        if (!slides) {
          expect(find.text("Slide up"), findsNothing);
          await tester.ensureVisible(_key("scan-confirm"));
          await tester.pump();
          final before = _buttonTop(tester);
          await tester.drag(_key("scan-confirm"), const Offset(0, 96));
          await app.settle();
          expect(_buttonTop(tester), greaterThan(before));
          expect(_sent(app), 0);
          await app.tap("scan-confirm");
          expect(_sent(app), 1);
        }
        await tester.pumpWidget(const SizedBox());
      }
    });
  });

  group("the result", () {
    for (final (answer, paws) in [
      (ScanAnswer.sent, false),
      (ScanAnswer.caught, true),
    ]) {
      testWidgets("${answer.name} raises the photo and draws the ring, with "
          "${paws ? "paw prints" : "no paw prints"}, and its button works at "
          "once (AC13 to AC15, AC20)", (tester) async {
        final semantics = tester.ensureSemantics();
        final (app, haptics) = await _preview(tester, answer: answer);
        await tester.drag(_key("scan-slide"), const Offset(0, -96));
        await _untilResult(tester);

        // The screen reader gets the whole message in the first frame.
        final message = paws
            ? "Caught\nYou caught $_name!\nIt's in your collection."
            : "Pending\nCatch sent\n$_name's owner must approve it by the end "
                  "of Thu, Nov 12.";
        expect(
          tester.getSemantics(_key("scan-result")),
          isSemantics(label: message, isLiveRegion: true),
        );
        final start = tester.getCenter(_photo).dy;
        await tester.pump(const Duration(milliseconds: 300));
        expect(_key("catch-ring"), findsOneWidget);
        expect(_key("catch-paws"), paws ? findsOneWidget : findsNothing);
        await tester.pump(const Duration(milliseconds: 300));
        final end = tester.getCenter(_photo).dy;
        expect(end, lessThan(start));
        expect(haptics, [_tick, _success]);

        await tester.pump(const Duration(milliseconds: 400));
        expect(tester.hasRunningAnimations, isFalse);
        expect(tester.getCenter(_photo).dy, end);
        expect(_key("catch-paws"), findsNothing);
        expect(
          tester.getSemantics(_key("scan-result")),
          isSemantics(label: message, isLiveRegion: true),
        );
        semantics.dispose();
      });
    }

    testWidgets("a press on a button during the animation works (AC15)", (
      tester,
    ) async {
      final (app, _) = await _preview(tester);
      await tester.drag(_key("scan-slide"), const Offset(0, -96));
      await _untilResult(tester);
      expect(await _photoMoves(tester), isTrue);

      await tester.tap(_key("scan-again"));
      await app.settle();

      expect(_key("scan-viewfinder"), findsOneWidget);
    });

    for (final answer in [
      ScanAnswer.alreadySent,
      ScanAnswer.alreadyCaught,
      ScanAnswer.refused,
      ScanAnswer.unknown,
      ScanAnswer.failed,
    ]) {
      testWidgets("${answer.name} has no animation and no haptic (AC17)", (
        tester,
      ) async {
        final (_, haptics) = await _preview(tester, answer: answer);
        await tester.drag(_key("scan-slide"), const Offset(0, -96));
        await _untilResult(tester);

        if (_photo.evaluate().isNotEmpty) {
          expect(await _photoMoves(tester), isFalse);
        }
        expect(_key("catch-ring"), findsNothing);
        expect(_key("catch-paws"), findsNothing);
        expect(haptics, [_tick]);
      });
    }

    testWidgets("a change to large text and back does not play the animation "
        "again", (tester) async {
      final (app, haptics) = await _preview(tester, answer: ScanAnswer.caught);
      await app.sendCatch();
      expect(_key("catch-ring"), findsOneWidget);

      for (final scale in [1.4, 1.0]) {
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        await tester.pump();
        expect(_key("catch-paws"), findsNothing, reason: "at $scale");
        expect(await _photoMoves(tester), isFalse, reason: "at $scale");
        expect(_key("catch-ring"), findsOneWidget);
      }
      expect(haptics, [_tick, _success]);
    });

    testWidgets("Check again shows progress and no slide, and a new catch gets "
        "the animation (AC16)", (tester) async {
      final (app, haptics) = await _preview(tester, answer: ScanAnswer.unknown);
      await app.sendCatch();
      app.network.enqueueCatch(submitRequest, ConventionReply.stalled);
      await tester.tap(_key("scan-retry"));
      await tester.pump();
      await tester.pump();
      expect(_key("scan-slide"), findsNothing);
      expect(
        tester.widget<TailTagButton>(_key("scan-confirm")).loading,
        isTrue,
      );

      app.network.releaseCatch(0, ScanAnswer.caught.reply);
      await _untilResult(tester);
      expect(await _photoMoves(tester), isTrue);
      await app.settle();
      expect(_key("catch-ring"), findsOneWidget);
      expect(haptics, [_tick, _success]);
    });
  });

  for (final MapEntry(key: setting, value: features)
      in _reducedMotion.entries) {
    testWidgets("with $setting, the button follows the finger, and the return "
        "and the result jump to their end (AC21, AC22)", (tester) async {
      _useMotion(tester, features);
      final (app, haptics) = await _preview(tester, answer: ScanAnswer.caught);
      final rest = _buttonTop(tester);

      final finger = await _slide(tester, [-40]);
      expect(_buttonTop(tester), rest - 40);
      await finger.up();
      await tester.pump();
      expect(_buttonTop(tester), rest);

      await tester.drag(_key("scan-slide"), const Offset(0, -96));
      await _untilResult(tester);
      expect(await _photoMoves(tester), isFalse);
      expect(_key("catch-ring"), findsOneWidget);
      expect(_key("catch-paws"), findsNothing);
      expect(haptics, [_tick, _success]);
    });
  }
}
