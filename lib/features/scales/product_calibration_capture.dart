import 'package:flutter/widgets.dart';
import 'lefu_scale_controller.dart';
import 'tare_scale_capture.dart';

enum CalibrationMode { emptyAndFull, fullAndPourOut }

/// Two independently accepted, stable placements from the same scale.
/// Supports either Empty + Full weighing or Full + Pour-out (e.g. 50 ml / 100 ml).
class ProductCalibrationCapture extends ChangeNotifier
    with WidgetsBindingObserver {
  ProductCalibrationCapture(
    this.scale, {
    DateTime Function()? clock,
    CalibrationMode initialMode = CalibrationMode.emptyAndFull,
    double? bottleVolumeMl,
    double pourOutMl = 50,
  }) : _clock = clock ?? DateTime.now,
       _mode = initialMode,
       _bottleVolumeMl = bottleVolumeMl,
       _pourOutMl = pourOutMl {
    placement = TareScaleCapture(scale, clock: _clock);
    placement.addListener(_changed);
    scale.addListener(_connectionChanged);
    WidgetsBinding.instance.addObserver(this);
  }

  final LefuScaleController scale;
  final DateTime Function() _clock;
  late final TareScaleCapture placement;

  CalibrationMode _mode;
  double? _bottleVolumeMl;
  double _pourOutMl;

  double? emptyWeight, fullWeight, afterPourWeight, calculatedDensity;
  String? identifier;
  DateTime? _firstAcceptedAt;
  bool _disposed = false;

  CalibrationMode get mode => _mode;
  double? get bottleVolumeMl => _bottleVolumeMl;
  double get pourOutMl => _pourOutMl;
  bool get supportsPourOut =>
      _bottleVolumeMl != null && _bottleVolumeMl!.isFinite && _bottleVolumeMl! > 0;

  bool get complete => emptyWeight != null && fullWeight != null;
  bool get measuringSecond => _mode == CalibrationMode.emptyAndFull
      ? emptyWeight != null
      : fullWeight != null;

  /// Backwards-compatible getter for empty-then-full callers.
  bool get measuringFull => measuringSecond;

  double? get _candidatePourDensity {
    if (_mode != CalibrationMode.fullAndPourOut ||
        fullWeight == null ||
        placement.grams == null ||
        _pourOutMl <= 0) {
      return null;
    }
    return (fullWeight! - placement.grams!) / _pourOutMl;
  }

  double? get _candidatePourEmpty {
    final density = _candidatePourDensity;
    if (density == null || !supportsPourOut) return null;
    return fullWeight! - _bottleVolumeMl! * density;
  }

  String? get secondStepError {
    if (!measuringSecond || placement.grams == null) return null;
    if (_mode == CalibrationMode.emptyAndFull) {
      if (placement.grams! <= emptyWeight!) {
        return 'Full bottle must weigh more than the empty bottle. Check the bottle on the scale.';
      }
      if (supportsPourOut) {
        final d = (placement.grams! - emptyWeight!) / _bottleVolumeMl!;
        if (d < 0.70 || d > 1.40) {
          return 'Weight difference gives an unrealistic liquid density (${d.toStringAsFixed(2)} g/ml). Check bottle volume and weights.';
        }
      }
      return null;
    }
    if (!supportsPourOut) {
      return 'Enter the bottle volume (ml) first to use Full + pour-out calibration.';
    }
    final drop = fullWeight! - placement.grams!;
    if (drop <= 0) {
      return 'Bottle must weigh less after pouring out ${_pourOutMl.toStringAsFixed(0)} ml.';
    }
    final density = drop / _pourOutMl;
    if (density < 0.70 || density > 1.40) {
      return 'Weight drop (${drop.toStringAsFixed(1)} g for ${_pourOutMl.toStringAsFixed(0)} ml) implies ${density.toStringAsFixed(2)} g/ml. Double-check that you poured exactly ${_pourOutMl.toStringAsFixed(0)} ml.';
    }
    final empty = fullWeight! - _bottleVolumeMl! * density;
    if (empty <= 0) {
      return 'Calculated empty weight (${empty.toStringAsFixed(1)} g) is not valid. Check bottle volume and poured amount.';
    }
    return null;
  }

  bool get canAccept =>
      !complete &&
      placement.canAccept &&
      (!measuringSecond || secondStepError == null);

  bool get canBegin {
    final reading = scale.lastReading;
    if (complete ||
        placement.armed ||
        !scale.connected ||
        reading == null ||
        reading.overloaded ||
        reading.grams.abs() > 5) {
      return false;
    }
    if (_mode == CalibrationMode.fullAndPourOut && !supportsPourOut) {
      return false;
    }
    final age = _clock().difference(reading.receivedAt);
    return age >= Duration.zero &&
        age < const Duration(seconds: 3) &&
        (!measuringSecond ||
            (scale.connectedDevice?.id == identifier &&
                reading.receivedAt.isAfter(_firstAcceptedAt!)));
  }

  void setMode(CalibrationMode value) {
    if (_mode == value) return;
    _mode = value;
    reset();
  }

  void setPourOutMl(double ml) {
    if (ml <= 0 || _pourOutMl == ml) return;
    _pourOutMl = ml;
    if (_mode == CalibrationMode.fullAndPourOut) {
      if (afterPourWeight != null) {
        reset();
      } else {
        _changed();
      }
    }
  }

  void setBottleVolumeMl(double? ml) {
    if (_bottleVolumeMl == ml) return;
    _bottleVolumeMl = ml;
    if (_mode == CalibrationMode.fullAndPourOut && !supportsPourOut) {
      _mode = CalibrationMode.emptyAndFull;
    }
    _changed();
  }

  void begin() {
    if (!canBegin) {
      throw StateError(
        'Remove the bottle, zero the platform and wait for a new 0 g reading.',
      );
    }
    identifier ??= scale.connectedDevice!.id;
    final tag = _mode == CalibrationMode.emptyAndFull
        ? (measuringSecond ? 'PRODUCT-FULL' : 'PRODUCT-EMPTY')
        : (measuringSecond ? 'PRODUCT-AFTER-POUR' : 'PRODUCT-FULL');
    placement.begin(tag);
  }

  void accept() {
    if (!canAccept) {
      throw StateError(
        secondStepError ??
            'Wait for a fresh stable reading before accepting.',
      );
    }
    if (_mode == CalibrationMode.emptyAndFull) {
      if (!measuringSecond) {
        emptyWeight = placement.grams;
        _firstAcceptedAt = _clock();
      } else {
        fullWeight = placement.grams;
        if (supportsPourOut) {
          calculatedDensity = double.parse(
            ((fullWeight! - emptyWeight!) / _bottleVolumeMl!)
                .toStringAsFixed(4),
          );
        }
      }
    } else {
      if (!measuringSecond) {
        fullWeight = placement.grams;
        _firstAcceptedAt = _clock();
      } else {
        afterPourWeight = placement.grams;
        final density = _candidatePourDensity!;
        final empty = _candidatePourEmpty!;
        calculatedDensity = double.parse(density.toStringAsFixed(4));
        emptyWeight = double.parse(empty.toStringAsFixed(1));
      }
    }
    placement.reset();
    _changed();
  }

  void reset() {
    emptyWeight = null;
    fullWeight = null;
    afterPourWeight = null;
    calculatedDensity = null;
    identifier = null;
    _firstAcceptedAt = null;
    placement.reset();
    _changed();
  }

  void _connectionChanged() {
    if (!complete &&
        identifier != null &&
        (!scale.connected || scale.connectedDevice?.id != identifier)) {
      reset();
    } else {
      _changed();
    }
  }

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!complete &&
        state == AppLifecycleState.paused &&
        (identifier != null || placement.armed)) {
      reset();
    } else {
      _changed();
    }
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
