import 'dart:async';
import 'package:flutter/foundation.dart';
import '../stocktaking/data/stocktake_repository.dart';
import 'lefu_scale_controller.dart';

/// Sends actual BLE observations. Cached weights are never sampled by a timer.
class BluetoothCountCapture extends ChangeNotifier {
  BluetoothCountCapture({
    required this.sessionId,
    required this.identifier,
    required this.scale,
    required this.repository,
  }) {
    _subscription = scale.readings.listen(_onReading);
    scale.addListener(_scaleChanged);
  }
  final String sessionId, identifier;
  final LefuScaleController scale;
  final StocktakeRepository repository;
  late final StreamSubscription<ScaleReading> _subscription;
  String? _placementId, _tag;
  final _removedPlacements = <String>{};
  Map<String, dynamic>? _pending;
  DateTime? _lastSentAt;
  Future<void>? _inFlight;
  bool _armed = false, _sentAny = false, _accepted = false;
  bool _accepting = false, _disposed = false;
  bool paused = false;
  String? error;
  bool get busy => _inFlight != null || _accepting;
  bool get armed => _armed;
  bool get awaitingRemoval => _accepted;
  bool get hasPlacement => _placementId != null;
  bool get hasPending => _pending != null;
  bool get matchesScale =>
      scale.connected && scale.connectedDevice!.id == identifier;
  bool get canAccept =>
      _armed &&
      matchesScale &&
      !busy &&
      !paused &&
      !hasPending &&
      scale.lastReading?.fresh == true &&
      scale.lastReading?.overloaded == false;

  void updateSession(Map<String, dynamic> session) {
    final candidate = object(session['candidate']);
    final placement = candidate['placementId'] as String?;
    if (placement != null && !_removedPlacements.contains(placement)) {
      _placementId ??= placement;
      _tag ??= candidate['tag'] as String?;
      _sentAny = true;
    }
    if (candidate['state'] == 'AcceptedAwaitingRemoval' &&
        !_removedPlacements.contains(placement)) {
      _accepted = true;
      _armed = false;
      if (_pending?['removed'] != true) _pending = null;
    }
  }

  void _scaleChanged() {
    if (!matchesScale) _armed = false;
  }

  void begin(String tag) {
    if (!matchesScale ||
        hasPlacement ||
        busy ||
        paused ||
        scale.lastReading?.platformEmpty != true) {
      throw StateError(
        'Remove all bottles and wait for a fresh empty platform reading.',
      );
    }
    _placementId = newStocktakeId();
    _tag = tag;
    _armed = true;
    _sentAny = false;
    _accepted = false;
    _lastSentAt = null;
    error = null;
    notifyListeners();
  }

  void _onReading(ScaleReading reading) {
    if (_disposed ||
        paused ||
        busy ||
        hasPending ||
        !matchesScale ||
        !hasPlacement ||
        !reading.fresh ||
        reading.overloaded) {
      return;
    }
    if (reading.platformEmpty) {
      if (_sentAny) unawaited(confirmRemoval());
      return;
    }
    if (!_armed || _accepted || reading.grams < 0) return;
    if (_lastSentAt != null &&
        reading.receivedAt.difference(_lastSentAt!) <
            const Duration(milliseconds: 400)) {
      return;
    }
    _lastSentAt = reading.receivedAt;
    _pending = _sample(reading, false);
    _sentAny = true;
    unawaited(retry());
  }

  Map<String, dynamic> _sample(ScaleReading reading, bool removed) => {
        'placementId': _placementId,
        'eventId': newStocktakeId(),
        'tag': removed ? null : _tag,
        'weightG': reading.grams.abs(),
        'measuredAt': reading.receivedAt.toUtc().toIso8601String(),
        'removed': removed,
      };

  Future<void> retry() async {
    if (busy || _pending == null || !matchesScale || paused) return;
    // Keep the exact event and timestamp on a network retry for server deduplication.
    final sample = _pending!;
    final work = repository.command('sessions/$sessionId/bluetooth-samples', {
      'bluetoothIdentifier': identifier,
      'sample': sample,
    });
    _inFlight = work;
    _changed();
    try {
      await work;
      _pending = null;
      error = null;
      if (sample['removed'] == true) {
        _removedPlacements.add(sample['placementId'] as String);
        _placementId = null;
        _tag = null;
        _armed = false;
        _sentAny = false;
        _accepted = false;
      }
    } catch (e) {
      error = stocktakeError(e);
    } finally {
      _inFlight = null;
      _changed();
    }
  }

  Future<void> confirmRemoval() async {
    final reading = scale.lastReading;
    if (!matchesScale ||
        busy ||
        paused ||
        !hasPlacement ||
        reading?.platformEmpty != true) {
      return;
    }
    if (!_sentAny) {
      _placementId = null;
      _tag = null;
      _armed = false;
      _changed();
      return;
    }
    // A new observed empty-platform event also recovers an uncertain old request.
    _pending = _sample(reading!, true);
    await retry();
  }

  Future<void> accept() async {
    if (!canAccept || _placementId == null) return;
    _accepting = true;
    _changed();
    try {
      await repository.command('sessions/$sessionId/accept', {
        'placementId': _placementId,
      });
      _accepted = true;
      _armed = false;
      error = null;
    } catch (e) {
      error = stocktakeError(e);
    } finally {
      _accepting = false;
      _changed();
    }
  }

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    scale.removeListener(_scaleChanged);
    unawaited(_subscription.cancel());
    super.dispose();
  }
}
