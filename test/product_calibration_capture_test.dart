import 'package:flutter/services.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pour_metrics_mobile_app/core/utils/bottle_calibration.dart';
import 'package:pour_metrics_mobile_app/features/scales/lefu_scale_controller.dart';
import 'package:pour_metrics_mobile_app/features/scales/product_calibration_capture.dart';
import 'package:pour_metrics_mobile_app/features/scales/product_calibration_panel.dart';
import 'bluetooth_scale_test.dart' show TestScale;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'Each capture needs fresh zero, stable observations and a heavier full bottle',
    () {
      final scale = TestScale();
      var now = DateTime.now();
      final capture = ProductCalibrationCapture(scale, clock: () => now);
      void emit(double grams) {
        now = now.add(const Duration(milliseconds: 500));
        scale.emit(grams, now);
      }

      void stable(double grams) {
        for (var i = 0; i < 4; i++) {
          emit(grams);
        }
      }

      try {
        expect(capture.canBegin, false);
        expect(() => capture.begin(), throwsStateError);
        emit(0);
        capture.begin();
        stable(350);
        expect(capture.canAccept, true);
        capture.accept();
        expect(capture.emptyWeight, 350);
        expect(capture.canBegin, false);
        expect(() => capture.accept(), throwsStateError);
        emit(0);
        capture.begin();
        stable(350);
        expect(capture.canAccept, false);
        stable(1015);
        expect(capture.canAccept, true);
        now = now.add(const Duration(seconds: 3));
        expect(capture.canAccept, false);
        stable(1015);
        expect(capture.canAccept, true);
        capture.accept();
        expect(capture.complete, true);
        expect(
          bottleDensity(
            '',
            capture.emptyWeight.toString(),
            capture.fullWeight.toString(),
            '700',
          ),
          .95,
        );
        expect(capture.canBegin, false);
        scale.disconnect();
        expect(capture.emptyWeight, 350);
        expect(capture.fullWeight, 1015);
      } finally {
        capture.dispose();
        scale.dispose();
      }
    },
  );
  test(
    'Unstable, overloaded and backgrounded captures cannot complete calibration',
    () {
      final scale = TestScale();
      var now = DateTime.now();
      final capture = ProductCalibrationCapture(scale, clock: () => now);
      void emit(double grams, {bool overload = false}) {
        now = now.add(const Duration(milliseconds: 500));
        scale.emit(grams, now, overload: overload);
      }

      try {
        emit(0);
        capture.begin();
        for (final value in [350.0, 380.0, 350.0, 350.0]) {
          emit(value);
        }
        expect(capture.canAccept, false);
        emit(6000, overload: true);
        expect(capture.canAccept, false);
        for (var i = 0; i < 4; i++) {
          emit(350);
        }
        capture.accept();
        capture.didChangeAppLifecycleState(AppLifecycleState.paused);
        expect(capture.emptyWeight, isNull);
        expect(capture.complete, false);
      } finally {
        capture.dispose();
        scale.dispose();
      }
    },
  );
  testWidgets(
    'Bluetooth panel vibrates before each acceptance and requires removal between stages',
    (tester) async {
      final scale = TestScale();
      var now = DateTime.now();
      final capture = ProductCalibrationCapture(scale, clock: () => now);
      final vibrations = <String>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'HapticFeedback.vibrate') {
            expect(
              find.text(
                capture.measuringFull
                    ? 'Accept full weight'
                    : 'Accept empty weight',
              ),
              findsNothing,
            );
            vibrations.add(call.method);
          }
          return null;
        },
      );
      try {
        await tester.pumpWidget(
          ProviderScope(
            overrides: [lefuScaleProvider.overrideWith((_) => scale)],
            child: MaterialApp(
              home: Scaffold(
                body: SingleChildScrollView(
                  child: ProductCalibrationPanel(capture: capture),
                ),
              ),
            ),
          ),
        );
        Future<void> emit(double grams) async {
          now = now.add(const Duration(milliseconds: 500));
          scale.emit(grams, now);
          await tester.pump();
        }

        await emit(0);
        await tester.ensureVisible(find.text('Measure empty bottle'));
        await tester.tap(find.text('Measure empty bottle'));
        await tester.pump();
        for (var i = 0; i < 4; i++) {
          await emit(350);
        }
        await tester.pump();
        expect(vibrations.length, 1);
        await tester.ensureVisible(find.text('Bottle is empty and dry'));
        await tester.tap(find.text('Bottle is empty and dry'));
        await tester.pump();
        await tester.ensureVisible(find.text('Accept empty weight'));
        await tester.tap(find.text('Accept empty weight'));
        await tester.pump();
        expect(capture.emptyWeight, 350);
        expect(
          tester
              .widget<FilledButton>(
                find.widgetWithText(FilledButton, 'Measure full bottle'),
              )
              .onPressed,
          isNull,
        );
        await emit(0);
        await tester.ensureVisible(find.text('Measure full bottle'));
        await tester.tap(find.text('Measure full bottle'));
        await tester.pump();
        for (var i = 0; i < 4; i++) {
          await emit(1015);
        }
        await tester.pump();
        expect(vibrations.length, 2);
        await tester.ensureVisible(
          find.text('Bottle is full to the labelled volume'),
        );
        await tester.tap(find.text('Bottle is full to the labelled volume'));
        await tester.pump();
        await tester.ensureVisible(find.text('Accept full weight'));
        await tester.tap(find.text('Accept full weight'));
        await tester.pump();
        expect(capture.complete, true);
        await tester.pumpWidget(const SizedBox());
      } finally {
        capture.dispose();
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        );
      }
    },
  );

  test(
    'Full + pour-out mode derives exact density and empty bottle weight from a 50 ml pour',
    () {
      final scale = TestScale();
      var now = DateTime.utc(2026, 12, 4, 18, 0);
      final capture = ProductCalibrationCapture(
        scale,
        clock: () => now,
        initialMode: CalibrationMode.fullAndPourOut,
        bottleVolumeMl: 700,
        pourOutMl: 50,
      );
      void emit(double grams) {
        now = now.add(const Duration(milliseconds: 500));
        scale.emit(grams, now);
      }

      try {
        emit(0);
        capture.begin();
        for (var i = 0; i < 4; i++) {
          emit(1285);
        }
        expect(capture.canAccept, true);
        capture.accept();
        expect(capture.fullWeight, 1285);
        expect(capture.complete, false);

        emit(0);
        capture.begin();
        // Unrealistic drop (10 g for 50 ml -> 0.20 g/ml) is rejected
        for (var i = 0; i < 4; i++) {
          emit(1275);
        }
        expect(capture.canAccept, false);
        expect(capture.secondStepError, contains('0.20 g/ml'));

        // Realistic honey liqueur drop (52 g for 50 ml -> 1.04 g/ml)
        emit(0);
        capture.placement.reset();
        emit(0);
        capture.begin();
        for (var i = 0; i < 4; i++) {
          emit(1233);
        }
        expect(capture.secondStepError, isNull);
        expect(capture.canAccept, true);
        capture.accept();

        expect(capture.complete, true);
        expect(capture.calculatedDensity, closeTo(1.04, 0.001));
        expect(capture.emptyWeight, closeTo(557.0, 0.2));
      } finally {
        capture.dispose();
        scale.dispose();
      }
    },
  );
}
