import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'lefu_scale_controller.dart';
import 'tare_scale_capture.dart';

/// Two independently accepted, stable placements from the same scale.
class ProductCalibrationCapture extends ChangeNotifier
    with WidgetsBindingObserver {
  ProductCalibrationCapture(this.scale, {DateTime Function()? clock})
    : _clock = clock ?? DateTime.now {
    placement = TareScaleCapture(scale, clock: _clock);
    placement.addListener(_changed);
    scale.addListener(_connectionChanged);
    WidgetsBinding.instance.addObserver(this);
  }
  final LefuScaleController scale;
  final DateTime Function() _clock;
  late final TareScaleCapture placement;
  double? emptyWeight, fullWeight;
  String? identifier;
  DateTime? _emptyAcceptedAt;
  bool _disposed = false;
  bool get complete => emptyWeight != null && fullWeight != null;
  bool get measuringFull => emptyWeight != null;
  bool get canAccept =>
      !complete &&
      placement.canAccept &&
      (!measuringFull || placement.grams! > emptyWeight!);
  bool get canBegin {
    final reading = scale.lastReading;
    if (complete ||
        placement.armed ||
        !scale.connected ||
        reading == null ||
        reading.overloaded ||
        reading.grams.abs() > 5)
      return false;
    final age = _clock().difference(reading.receivedAt);
    return age >= Duration.zero &&
        age < const Duration(seconds: 3) &&
        (!measuringFull ||
            (scale.connectedDevice?.id == identifier &&
                reading.receivedAt.isAfter(_emptyAcceptedAt!)));
  }

  void begin() {
    if (!canBegin)
      throw StateError(
        'Remove the bottle, zero the platform and wait for a new 0 g reading.',
      );
    identifier ??= scale.connectedDevice!.id;
    placement.begin(measuringFull ? 'PRODUCT-FULL' : 'PRODUCT-EMPTY');
  }

  void accept() {
    if (!canAccept)
      throw StateError(
        'Wait for a fresh stable reading. The full bottle must weigh more than the empty bottle.',
      );
    if (!measuringFull) {
      emptyWeight = placement.grams;
      _emptyAcceptedAt = _clock();
    } else {
      fullWeight = placement.grams;
    }
    placement.reset();
    _changed();
  }

  void reset() {
    emptyWeight = null;
    fullWeight = null;
    identifier = null;
    _emptyAcceptedAt = null;
    placement.reset();
    _changed();
  }

  void _connectionChanged() {
    if (!complete &&
        identifier != null &&
        (!scale.connected || scale.connectedDevice?.id != identifier))
      reset();
    else
      _changed();
  }

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!complete &&
        state == AppLifecycleState.paused &&
        (identifier != null || placement.armed))
      reset();
    else
      _changed();
  }

  @override
  void dispose() {
    _disposed = true;
    WidgetsBinding.instance.removeObserver(this);
    scale.removeListener(_connectionChanged);
    placement.removeListener(_changed);
    placement.dispose();
    super.dispose();
  }
}
