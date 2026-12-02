import 'package:flutter_test/flutter_test.dart';
import 'package:pour_metrics_mobile_app/features/scales/tare_scale_capture.dart';
import 'bluetooth_scale_test.dart' show TestScale;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('tare accepts four real LeFu observations 2.6 seconds apart', () {
    final scale = TestScale();
    var now = DateTime.now().toUtc();
    final capture = TareScaleCapture(scale, clock: () => now);
    scale.emit(0, now);
    capture.begin('PM-TARE');
    for (var i = 0; i < 4; i++) {
      now = now.add(const Duration(milliseconds: 2600));
      scale.emit(420, now);
    }
    expect(capture.canAccept, true);
    expect(capture.samples, hasLength(4));
    capture.dispose();
    scale.dispose();
  });
  test(
      'tare requires empty platform and four genuine stable observations; stale and overload cannot accept',
      () {
    final scale = TestScale();
    var now = DateTime.utc(2026, 11, 30, 12);
    final capture = TareScaleCapture(scale, clock: () => now);
    expect(() => capture.begin('PM-1'), throwsStateError);
    scale.emit(400, now);
    expect(() => capture.begin('PM-1'), throwsStateError);
    scale.emit(0, now);
    capture.begin('PM-1');
    for (final grams in [420.0, 420.2, 419.9]) {
      now = now.add(const Duration(milliseconds: 500));
      scale.emit(grams, now);
      expect(capture.canAccept, false);
    }
    now = now.add(const Duration(milliseconds: 500));
    scale.emit(420, now);
    expect(capture.canAccept, true);
    final payload = capture.payload(
        method: 'QrScan', accessories: 'Pourer fitted', expectedTare: 400);
    expect(payload['source'], 'Bluetooth');
    expect((payload['samples'] as List).length, 4);
    expect(payload['expectedTareWeightG'], 400);
    expect((payload['emptyBefore'] as Map)['weightG'], 0);
    expect(capture.grams, closeTo(420.025, .001));
    now = now.add(const Duration(seconds: 3));
    expect(capture.canAccept, false);
    scale.emit(6000, now, overload: true);
    expect(capture.canAccept, false);
    capture.dispose();
    scale.dispose();
  });
  test(
      'cached readings, rapid repeated callbacks and wrong connections cannot produce a tare',
      () {
    final scale = TestScale();
    var now = DateTime.utc(2026, 11, 30, 12);
    final capture = TareScaleCapture(scale, clock: () => now);
    scale.emit(0, now);
    capture.begin('PM-2');
    for (var n = 0; n < 10; n++) {
      scale.emit(420, now);
    }
    expect(capture.canAccept, false);
    expect(capture.samples.length, 1);
    for (var n = 0; n < 4; n++) {
      now = now.add(const Duration(milliseconds: 500));
      scale.emit(n == 2 ? 450 : 420, now);
    }
    expect(capture.canAccept, false);
    scale.disconnect();
    expect(capture.armed, false);
    capture.dispose();
    scale.dispose();
  });
  test('a rapid unstable observation invalidates an otherwise stable window',
      () {
    final scale = TestScale();
    var now = DateTime.utc(2026, 11, 30, 12);
    final capture = TareScaleCapture(scale, clock: () => now);
    scale.emit(0, now);
    capture.begin('PM-3');
    for (var n = 0; n < 4; n++) {
      now = now.add(const Duration(milliseconds: 500));
      scale.emit(420, now);
    }
    expect(capture.canAccept, true);
    now = now.add(const Duration(milliseconds: 50));
    scale.emit(450, now);
    expect(capture.canAccept, false);
    capture.dispose();
    scale.dispose();
  });
}
