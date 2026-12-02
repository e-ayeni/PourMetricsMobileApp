import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'product_calibration_capture.dart';
import 'scale_connection_controls.dart';

class ProductCalibrationPanel extends StatefulWidget {
  const ProductCalibrationPanel({
    super.key,
    required this.capture,
    this.locked = false,
  });
  final ProductCalibrationCapture capture;
  final bool locked;
  @override
  State<ProductCalibrationPanel> createState() =>
      _ProductCalibrationPanelState();
}

class _ProductCalibrationPanelState extends State<ProductCalibrationPanel> {
  Timer? _timer;
  String? _announced;
  bool _ready = false,
      _confirmed = false,
      _lastFull = false,
      _announcedDone = false;
  String? _error;
  ProductCalibrationCapture get capture => widget.capture;
  @override
  void initState() {
    super.initState();
    _lastFull = capture.measuringFull;
    capture.addListener(_changed);
    _timer = Timer.periodic(
      const Duration(milliseconds: 500),
      (_) => _changed(),
    );
  }

  void _changed() {
    if (!mounted) return;
    if (_lastFull != capture.measuringFull) {
      _lastFull = capture.measuringFull;
      _confirmed = false;
    }
    if (!capture.canAccept) _ready = false;
    if (capture.canAccept &&
        _announced == capture.placement.commandId &&
        _announcedDone)
      _ready = true;
    final command = capture.placement.commandId;
    if (capture.canAccept && command != null && _announced != command) {
      _announced = command;
      unawaited(_announce(command));
    }
    setState(() {});
  }

  Future<void> _announce(String command) async {
    try {
      await HapticFeedback.mediumImpact();
    } catch (_) {}
    if (mounted && capture.placement.commandId == command)
      _announcedDone = true;
    if (mounted && capture.canAccept && capture.placement.commandId == command)
      setState(() => _ready = true);
  }

  void _begin() {
    try {
      capture.begin();
      setState(() {
        _error = null;
        _confirmed = false;
        _ready = false;
        _announced = null;
        _announcedDone = false;
      });
    } catch (e) {
      setState(() => _error = e.toString());
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    capture.removeListener(_changed);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const ScaleConnectionControls(),
      const SizedBox(height: 16),
      const Text(
        'Use the same bottle type and labelled size for both readings, with the same cap or pourer fitted. Use a full bottle containing the labelled volume.',
      ),
      if (capture.emptyWeight != null)
        Text(
          'Empty bottle accepted: ${capture.emptyWeight!.toStringAsFixed(1)} g',
        ),
      if (capture.fullWeight != null)
        Text(
          'Full bottle accepted: ${capture.fullWeight!.toStringAsFixed(1)} g',
        ),
      if (!capture.complete) ...[
        Text(
          capture.measuringFull
              ? '2. Measure the full bottle'
              : '1. Measure an empty, dry bottle',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        if (!capture.placement.armed) ...[
          const Text(
            'Remove the bottle, zero the empty platform using the scale button, and wait for a fresh 0 g reading. Then tap Measure before placing the bottle.',
          ),
          FilledButton(
            onPressed: widget.locked || !capture.canBegin ? null : _begin,
            child: Text(
              capture.measuringFull
                  ? 'Measure full bottle'
                  : 'Measure empty bottle',
            ),
          ),
        ] else ...[
          Text(
            capture.measuringFull
                ? 'Place the full bottle on the scale and leave it still.'
                : 'Place the empty, dry bottle on the scale and leave it still.',
          ),
          if (capture.placement.grams != null)
            Text(
              '${capture.placement.grams!.toStringAsFixed(1)} g',
              style: Theme.of(context).textTheme.headlineSmall,
            ),
          if (capture.measuringFull &&
              capture.placement.grams != null &&
              capture.placement.grams! <= capture.emptyWeight!)
            const Text(
              'The full bottle must weigh more than the empty bottle.',
            ),
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(
              capture.measuringFull
                  ? 'Bottle is full to the labelled volume'
                  : 'Bottle is empty and dry',
            ),
            value: _confirmed,
            onChanged: widget.locked
                ? null
                : (v) => setState(() => _confirmed = v == true),
          ),
          if (_ready && capture.canAccept)
            FilledButton(
              onPressed: widget.locked || !_confirmed ? null : capture.accept,
              child: Text(
                capture.measuringFull
                    ? 'Accept full weight'
                    : 'Accept empty weight',
              ),
            )
          else
            const Text(
              'Waiting for a stable reading. The phone will vibrate when it is ready.',
            ),
        ],
      ] else
        const Text(
          'Both readings accepted. Density is calculated automatically from the weights and labelled bottle volume. Save the product to finish.',
        ),
      if (_error != null) Text(_error!),
      if (capture.identifier != null)
        TextButton(
          onPressed: widget.locked ? null : capture.reset,
          child: const Text('Start measurements again'),
        ),
    ],
  );
}
