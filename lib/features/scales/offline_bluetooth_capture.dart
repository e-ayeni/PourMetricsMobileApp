import 'scale_observation_rules.dart';
import 'dart:async';
import 'package:flutter/foundation.dart';
import '../stocktaking/data/stocktake_repository.dart';
import '../stocktaking/data/offline_count_sync.dart';
import 'lefu_scale_controller.dart';

class OfflineBluetoothCapture extends ChangeNotifier {
  OfflineBluetoothCapture({
    required this.context,
    required this.scale,
    required this.sync,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now {
    _subscription = scale.readings.listen(_reading);
    scale.addListener(_connectionChanged);
  }
  final DateTime Function() _clock;
  bool _fresh(ScaleReading reading) {
    final age = _clock().difference(reading.receivedAt);
    return age >= Duration.zero && age < const Duration(seconds: 3);
  }

  final Map<String, dynamic> context;
  final LefuScaleController scale;
  final OfflineCountSync sync;
  late StreamSubscription<ScaleReading> _subscription;
  final List<Map<String, dynamic>> _window = [];
  Map<String, dynamic>? _bottle, _before, _acceptedPayload, _locked;
  bool _nativeStabilitySeen = false;
  String? placementId;
  String method = 'QrScan';
  double accessoryOffsetG = 0;
  DateTime? _identifiedAt, _lockedAt;
  bool busy = false, paused = false, _disposed = false;
  String? error;
  // The prepared grant owns the mode, including legacy QR grants queued offline.
  bool get qrTracking => context['qrTrackingEnabled'] != false;
  String get sessionId => context['sessionId'] as String;
  String get identifier => context['bluetoothIdentifier'] as String;
  DateTime get now => _clock().toUtc().add(
    Duration(milliseconds: (context['_clockOffsetMs'] as num?)?.toInt() ?? 0),
  );
  bool get matchesScale =>
      scale.connected &&
      scale.connectedDevice?.id.toUpperCase() == identifier.toUpperCase();
  bool get awaitingRemoval => _acceptedPayload != null;
  bool get hasPlacement => placementId != null;
  String? get productName => _bottle?['productName'] as String?;

  /// Bottle size of the placed product, for showing how full it is.
  double? get capacityMl => (_bottle?['bottleVolumeMl'] as num?)?.toDouble();
  double? get grams => _locked != null
      ? (_locked!['weightG'] as num).toDouble()
      : _window.isEmpty
      ? null
      : _window
                .map((s) => (s['weightG'] as num).toDouble())
                .reduce((a, b) => a + b) /
            _window.length;
  bool get stable {
    if (_locked != null) return true;
    if (_nativeStabilitySeen) return false;
    if (_window.length != 4) return false;
    final first = DateTime.parse(_window.first['measuredAt'] as String),
        last = DateTime.parse(
          (_locked ?? _window.last)['measuredAt'] as String,
        );
    final span = last.difference(first).inMilliseconds;
    final weights =
        _window.map((s) => (s['weightG'] as num).toDouble()).toList()..sort();
    if (scale.lastReading != null) weights.add(scale.lastReading!.grams);
    weights.sort();
    final gaps = <int>[
      for (var i = 1; i < _window.length; i++)
        DateTime.parse(_window[i]['measuredAt'] as String)
            .difference(DateTime.parse(_window[i - 1]['measuredAt'] as String))
            .inMilliseconds,
    ];
    return span >= 1000 &&
        span <= bluetoothStableWindowMs &&
        gaps.every(
          (gap) => gap >= 400 && gap <= bluetoothMaxObservationGapMs,
        ) &&
        weights.last - weights.first <= 1.5;
  }

  String? get productId => _bottle?['productId'] as String?;

  double? get quantity {
    if (_bottle == null || grams == null) return null;
    final tare = (_bottle!['tareG'] as num).toDouble() + accessoryOffsetG,
        density = (_bottle!['density'] as num).toDouble(),
        capacity = (_bottle!['bottleVolumeMl'] as num).toDouble();
    if (!tare.isFinite ||
        !density.isFinite ||
        tare <= 0 ||
        density <= 0 ||
        capacity <= 0) {
      return null;
    }
    final ml = (grams! - tare) / density;
    return ml.isFinite && ml >= -10 && ml <= capacity + 60
        ? ml.clamp(0, capacity).toDouble()
        : null;
  }

  bool get canAccept =>
      hasPlacement &&
      !awaitingRemoval &&
      !busy &&
      !paused &&
      matchesScale &&
      stable &&
      (_locked == null ||
          (scale.lastReading?.completed == true &&
              scale.lastReading!.receivedAt == _lockedAt)) &&
      quantity != null &&
      scale.lastReading != null &&
      _fresh(scale.lastReading!) &&
      scale.lastReading?.overloaded == false &&
      scale.lastReading!.grams > 5 &&
      (_locked != null || _window.isNotEmpty) &&
      now
              .difference(
                DateTime.parse(
                  (_locked ?? _window.last)['measuredAt'] as String,
                ),
              )
              .inMilliseconds <
          3000 &&
      now.isBefore(DateTime.parse(context['expiresAt'] as String));
  String get guidance {
    if (awaitingRemoval) return 'Remove bottle';
    if (busy) return 'Saving reading…';
    if (paused) return 'Count paused while another action finishes.';
    if (!matchesScale) return 'Reconnect the scale assigned to this count.';
    if (!now.isBefore(DateTime.parse(context['expiresAt'] as String))) {
      return 'Count preparation expired. Reconnect and refresh the count.';
    }
    final latest = scale.lastReading;
    if (latest == null || !_fresh(latest)) {
      return 'Waiting for a fresh scale reading. Wake the scale if needed.';
    }
    if (latest.overloaded) return 'Scale overloaded. Remove the item.';
    if (!hasPlacement) {
      return qrTracking
          ? 'Remove everything from scale, then scan bottle QR.'
          : 'Remove everything from scale, then scan bottle barcode.';
    }
    if (_window.isEmpty && _locked == null) return 'Place bottle';
    if (quantity == null) {
      final tare = (_bottle!['tareG'] as num).toDouble() + accessoryOffsetG;
      final density = (_bottle!['density'] as num).toDouble();
      final capacity = (_bottle!['bottleVolumeMl'] as num).toDouble();
      final expectedFull = tare + capacity * density;
      if (grams! < tare - 10 * density) {
        return 'The scale reads ${grams!.round()} g, less than this bottle weighs empty (${tare.round()} g). Check it is the right product, or set its empty-bottle weight again.';
      }
      return 'The scale reads ${grams!.round()} g, more than this bottle weighs full (${expectedFull.round()} g). Check the bottle size and the pourer switch, or set up this product again.';
    }
    if (canAccept) return 'Ready to accept';
    if (_nativeStabilitySeen || _window.length < 4 || !stable) {
      return 'Hold bottle still';
    }
    return 'Waiting for a fresh scale reading.';
  }

  Map<String, dynamic> _sample(ScaleReading reading, bool empty) => {
    'placementId': placementId,
    'eventId': newStocktakeId(),
    'tag': empty ? null : _bottle!['tag'],
    'weightG': reading.grams.abs(),
    'measuredAt': reading.receivedAt
        .toUtc()
        .add(
          Duration(
            milliseconds: (context['_clockOffsetMs'] as num?)?.toInt() ?? 0,
          ),
        )
        .toIso8601String(),
    'removed': empty,
    if (!empty && reading.completed) 'scaleStable': true,
  };
  Future<void> restore() async {
    final rows = await sync.commands(sessionId);
    final pending = rows
        .where((r) => r['status'] == 'awaitingRemoval')
        .lastOrNull;
    if (pending != null) {
      _acceptedPayload = object(pending['payload']);
      placementId = _acceptedPayload!['commandId'] as String;
      if (qrTracking) {
        _bottle = objects(context['bottles'])
            .where((b) => b['bottleId'] == _acceptedPayload!['bottleId'])
            .firstOrNull;
      } else {
        final prod = objects(context['products'])
            .where((p) => p['productId'] == _acceptedPayload!['productId'])
            .firstOrNull;
        if (prod != null) {
          _bottle = _productAsBottle(prod);
          accessoryOffsetG =
              (_acceptedPayload!['accessoryOffsetG'] as num?)?.toDouble() ?? 0;
        }
      }
    }
    _changed();
  }

  static Map<String, dynamic> _productAsBottle(Map<String, dynamic> product) =>
      {
        'bottleId': '00000000-0000-0000-0000-000000000000',
        'productId': product['productId'],
        'productName': product['name'],
        'tag': (product['barcode'] as String?) ?? '',
        'tareG': product['tareG'],
        'density': product['density'],
        'bottleVolumeMl': product['bottleVolumeMl'],
      };

  void beginProduct(
    Map<String, dynamic> product, {
    String identification = 'BarcodeScan',
    double accessoryOffset = 0,
  }) {
    if (hasPlacement ||
        busy ||
        paused ||
        !matchesScale ||
        scale.lastReading?.platformEmpty != true) {
      throw StateError(
        'Remove all bottles and wait for a fresh empty-platform reading.',
      );
    }
    if (!now.isBefore(DateTime.parse(context['expiresAt'] as String))) {
      throw StateError('Reconnect to refresh this count before weighing.');
    }
    final tare = (product['tareG'] as num?)?.toDouble() ?? 0;
    final density = (product['density'] as num?)?.toDouble() ?? 0;
    if (tare <= 0 || density <= 0) {
      throw StateError(
        'Set empty bottle weight for ${product['name']} in Stock before weighing.',
      );
    }
    _bottle = _productAsBottle(product);
    accessoryOffsetG = accessoryOffset;
    placementId = newStocktakeId();
    method = identification;
    _identifiedAt = now;
    _before = _sample(scale.lastReading!, true);
    _nativeStabilitySeen = _nativeStabilitySeen || scale.lastReading!.completed;
    _locked = null;
    _lockedAt = null;
    _window.clear();
    error = null;
    _changed();
  }

  void beginByBarcode(String raw, {double accessoryOffset = 0}) {
    final code = raw.trim();
    final matches = objects(context['products']).where((p) {
      final bc = (p['barcode'] as String?)?.trim();
      if (bc == null || bc.isEmpty) return false;
      if (bc == code) return true;
      if (code.length == 12 && bc == '0$code') return true;
      if (code.length == 13 &&
          code.startsWith('0') &&
          bc == code.substring(1)) {
        return true;
      }
      return false;
    }).toList();
    if (matches.isEmpty) {
      throw StateError(
        'Barcode $code is not linked to an active product. Add it in Stock or tap Find product.',
      );
    }
    beginProduct(
      matches.first,
      identification: 'BarcodeScan',
      accessoryOffset: accessoryOffset,
    );
  }

  void begin(String raw, {String identification = 'QrScan'}) {
    if (hasPlacement ||
        busy ||
        paused ||
        !matchesScale ||
        scale.lastReading?.platformEmpty != true) {
      throw StateError(
        'Remove all bottles and wait for a fresh empty-platform reading.',
      );
    }
    if (!now.isBefore(DateTime.parse(context['expiresAt'] as String))) {
      throw StateError('Reconnect to refresh this count before weighing.');
    }
    final tag = raw.trim().toUpperCase();
    final matches = objects(
      context['bottles'],
    ).where((b) => (b['tag'] as String).trim().toUpperCase() == tag).toList();
    if (matches.length != 1) {
      throw StateError(
        'This QR is not on this count’s checklist. Check the venue/location or receive the bottle first.',
      );
    }
    final bottle = matches.single;
    if ((bottle['tareG'] as num) <= 0 || (bottle['density'] as num) <= 0) {
      throw StateError('Calibrate this bottle before weighing.');
    }
    _bottle = bottle;
    placementId = newStocktakeId();
    method = identification;
    _identifiedAt = now;
    _before = _sample(scale.lastReading!, true);
    _nativeStabilitySeen = _nativeStabilitySeen || scale.lastReading!.completed;
    _locked = null;
    _lockedAt = null;
    _window.clear();
    error = null;
    _changed();
  }

  void _connectionChanged() {
    if (!matchesScale && !awaitingRemoval && !busy) {
      _nativeStabilitySeen = false;
      _clear();
    }
    _changed();
  }

  void _reading(ScaleReading reading) {
    if (_disposed ||
        busy ||
        paused ||
        !hasPlacement ||
        !matchesScale ||
        !_fresh(reading)) {
      return;
    }
    if (reading.completed) _nativeStabilitySeen = true;
    if (reading.platformEmpty) {
      if (awaitingRemoval) {
        unawaited(confirmRemoval());
      } else if (_window.isNotEmpty) {
        _clear();
        _changed();
      }
      return;
    }
    if (awaitingRemoval) return;
    if (reading.overloaded || reading.grams < 0) {
      _locked = null;
      _window.clear();
      _changed();
      return;
    }
    final sample = _sample(reading, false);
    // A firmware lock is a real observation, even if it follows a process event
    // inside the 400 ms spacing used by the fallback window.
    _locked = reading.completed ? sample : null;
    _lockedAt = reading.completed ? reading.receivedAt : null;
    if (_window.isNotEmpty &&
        DateTime.parse(sample['measuredAt'] as String)
                .difference(
                  DateTime.parse(_window.last['measuredAt'] as String),
                )
                .inMilliseconds <
            400) {
      _changed();
      return;
    }
    _window.add(sample);
    if (_window.length > 4) _window.removeAt(0);
    _changed();
  }

  Future<void> accept() async {
    if (!canAccept) return;
    // Freeze exactly what the user accepted before any storage await. New BLE
    // packets cannot change the accepted weight, time, volume or stability kind.
    final acceptedAt = now;
    final acceptedQuantity = quantity!;
    final acceptedBottle = Map<String, dynamic>.from(_bottle!);
    final acceptedId = placementId!;
    final identifiedAt = _identifiedAt!.toIso8601String();
    final acceptedMethod = method;
    final emptyBefore = Map<String, dynamic>.from(_before!);
    final selectedSamples = _locked != null
        ? [Map<String, dynamic>.from(_locked!)]
        : _window.map((s) => Map<String, dynamic>.from(s)).toList();
    final stabilityMethod = _locked != null
        ? 'ScaleLocked'
        : 'ObservationWindow';
    busy = true;
    _changed();
    try {
      final rows = await sync.commands(sessionId);
      final prior = qrTracking
          ? rows
                .where(
                  (r) =>
                      r['payload']['bottleId'] == acceptedBottle['bottleId'] &&
                      r['payload']['contextToken'] == context['token'] &&
                      r['status'] != 'discarded',
                )
                .lastOrNull
          : null;
      final payload = <String, dynamic>{
        'commandId': acceptedId,
        'contextToken': context['token'],
        'bottleId': acceptedBottle['bottleId'],
        if (!qrTracking) 'productId': acceptedBottle['productId'],
        if (!qrTracking) 'productName': acceptedBottle['productName'],
        if (!qrTracking && accessoryOffsetG > 0)
          'accessoryOffsetG': accessoryOffsetG,
        'previousCommandId': prior?['payload']['commandId'],
        'identificationMethod': acceptedMethod,
        'identifiedAt': identifiedAt,
        'acceptedAt': acceptedAt.toIso8601String(),
        'stabilityMethod': stabilityMethod,
        'emptyBefore': emptyBefore,
        'samples': selectedSamples,
      };
      await sync.saveAccepted(
        sessionId,
        payload,
        acceptedQuantity,
        expectedOwner: context['_ownerScope'] as String?,
      );
      _acceptedPayload = payload;
      error = null;
    } catch (_) {
      error =
          'The reading could not be accepted. Keep the bottle in place and try again.';
    } finally {
      busy = false;
      _changed();
    }
    if (awaitingRemoval && scale.lastReading?.platformEmpty == true) {
      await confirmRemoval();
    }
  }

  Future<void> confirmRemoval() async {
    if (!awaitingRemoval ||
        busy ||
        !matchesScale ||
        scale.lastReading?.platformEmpty != true) {
      return;
    }
    busy = true;
    _changed();
    try {
      await sync.removed(placementId!, _sample(scale.lastReading!, true));
      _clear();
      unawaited(sync.sync());
    } catch (_) {
      error = 'Keep the platform empty and retry to continue.';
    } finally {
      busy = false;
      _changed();
    }
  }

  void cancelPlacement() {
    if (!hasPlacement || awaitingRemoval || busy) return;
    _clear();
    error = null;
    _changed();
  }

  void _clear() {
    placementId = null;
    _bottle = null;
    accessoryOffsetG = 0;
    _acceptedPayload = null;
    _before = null;
    _locked = null;
    _lockedAt = null;
    _window.clear();
    _identifiedAt = null;
  }

  void _changed() {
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
