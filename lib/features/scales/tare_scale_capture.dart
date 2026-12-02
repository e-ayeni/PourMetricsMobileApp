import 'scale_observation_rules.dart';
import 'dart:async';
import 'package:flutter/foundation.dart';
import '../stocktaking/data/stocktake_repository.dart';
import 'lefu_scale_controller.dart';

/// Stable empty-bottle capture. Only actual BLE observations enter the window.
class TareScaleCapture extends ChangeNotifier {
  TareScaleCapture(this.scale, {DateTime Function()? clock})
      : _clock = clock ?? DateTime.now {
    _subscription = scale.readings.listen(_reading);
    scale.addListener(_connectionChanged);
  }
  final LefuScaleController scale;
  final DateTime Function() _clock;
  late final StreamSubscription<ScaleReading> _subscription;
  String? commandId, tag, identifier;
  Map<String, dynamic>? emptyBefore;
  final List<Map<String, dynamic>> samples = [];
  bool _disposed = false;
  bool get armed => commandId != null;
  bool _fresh(DateTime at) {
    final age = _clock().toUtc().difference(at);
    return age >= Duration.zero && age < const Duration(seconds: 3);
  }

  bool get matchesScale =>
      scale.connected && scale.connectedDevice?.id == identifier;
  double? get grams => samples.isEmpty
      ? null
      : samples.fold<double>(
              0, (sum, s) => sum + (s['weightG'] as num).toDouble()) /
          samples.length;
  bool get canAccept {
    final latest = scale.lastReading;
    if (!armed ||
        !matchesScale ||
        samples.length != 4 ||
        latest == null ||
        !_fresh(latest.receivedAt) ||
        latest.overloaded ||
        latest.grams <= 5 ||
        !_fresh(DateTime.parse(samples.last['measuredAt'] as String))) {
      return false;
    }
    final first = DateTime.parse(samples.first['measuredAt'] as String);
    final last = DateTime.parse(samples.last['measuredAt'] as String);
    final weights =
        samples.map((s) => (s['weightG'] as num).toDouble()).toList()
          ..add(latest.grams);
    weights.sort();
    return first.difference(
              DateTime.parse(emptyBefore!['measuredAt'] as String),
            ) <=
            const Duration(minutes: 2) &&
        last.difference(first).inMilliseconds >= 1000 &&
        last.difference(first).inMilliseconds <= bluetoothStableWindowMs &&
        samples
            .asMap()
            .entries
            .skip(1)
            .every(
              (entry) =>
                  DateTime.parse(entry.value['measuredAt'] as String)
                      .difference(
                        DateTime.parse(
                          samples[entry.key - 1]['measuredAt'] as String,
                        ),
                      )
                      .inMilliseconds <=
                  bluetoothMaxObservationGapMs,
            ) &&
        weights.last - weights.first <= 1.5;
  }

  Map<String, dynamic> _sample(ScaleReading reading, bool empty) => {
        'placementId': commandId,
        'eventId': newStocktakeId(),
        'tag': empty ? null : tag,
        'weightG': reading.grams,
        'measuredAt': reading.receivedAt.toUtc().toIso8601String(),
        'removed': empty,
      };
  void begin(String value) {
    final reading = scale.lastReading;
    if (!scale.connected ||
        reading == null ||
        !_fresh(reading.receivedAt) ||
        reading.overloaded ||
        reading.grams.abs() > 5) {
      throw StateError(
          'Remove the bottle and wait for a fresh empty-platform reading before scanning.');
    }
    reset();
    commandId = newStocktakeId();
    identifier = scale.connectedDevice!.id;
    tag = value.trim().toUpperCase();
    emptyBefore = _sample(reading, true);
    notifyListeners();
  }

  void _reading(ScaleReading reading) {
    if (!armed || !matchesScale || !_fresh(reading.receivedAt)) return;
    if (!reading.overloaded && reading.grams.abs() <= 5 && samples.isNotEmpty) {
      reset();
      return;
    }
    if (reading.overloaded || reading.grams <= 5) {
      samples.clear();
    } else if (samples.isEmpty ||
        reading.receivedAt
                .difference(
                    DateTime.parse(samples.last['measuredAt'] as String))
                .inMilliseconds >=
            400) {
      samples.add(_sample(reading, false));
      if (samples.length > 4) samples.removeAt(0);
    }
    notifyListeners();
  }

  void _connectionChanged() {
    if (armed && !matchesScale) reset();
  }

  Map<String, dynamic> payload(
      {required String method,
      required String accessories,
      required double? expectedTare}) {
    if (!canAccept) throw StateError('Wait for a fresh stable reading.');
    return {
      'commandId': commandId,
      'source': 'Bluetooth',
      'emptyBottleConfirmed': true,
      'tag': tag,
      'identificationMethod': method,
      'accessorySetup': accessories,
      'expectedTareWeightG': expectedTare,
      'bluetoothIdentifier': identifier,
      'acceptedAt': _clock().toUtc().toIso8601String(),
      'emptyBefore': emptyBefore,
      'samples': samples.map((s) => Map<String, dynamic>.from(s)).toList(),
    };
  }

  void reset() {
    commandId = null;
    tag = null;
    identifier = null;
    emptyBefore = null;
    samples.clear();
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    scale.removeListener(_connectionChanged);
    unawaited(_subscription.cancel());
    super.dispose();
  }
}
