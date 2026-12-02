import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../core/widgets/ux_helpers.dart';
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
        _announcedDone) {
      _ready = true;
    }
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
    if (mounted && capture.placement.commandId == command) {
      _announcedDone = true;
    }
    if (mounted && capture.canAccept && capture.placement.commandId == command) {
      setState(() => _ready = true);
    }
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
      setState(() => _error = e.toString().replaceFirst('Bad state: ', ''));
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
      const ScaleConnectionControls(compact: true),
      const SizedBox(height: 12),
      if (capture.emptyWeight != null)
        Text('Empty bottle: ${capture.emptyWeight!.toStringAsFixed(1)} g'),
      if (capture.fullWeight != null)
        Text('Full bottle: ${capture.fullWeight!.toStringAsFixed(1)} g'),
      if (!capture.complete) ...[
        const SizedBox(height: 8),
        Text(
          capture.measuringFull
              ? '2. Weigh full bottle'
              : '1. Weigh empty bottle',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: 6),
        if (!capture.placement.armed) ...[
          Text(
            capture.canBegin
                ? 'Tap Measure, then place the bottle.'
                : 'Remove everything from the scale and wait for 0 g.',
          ),
          const SizedBox(height: 12),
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
            capture.placement.grams == null
                ? (capture.measuringFull
                      ? 'Place full bottle'
                      : 'Place empty bottle')
                : (_ready && capture.canAccept
                      ? 'Ready to accept'
                      : 'Hold bottle still'),
            style: Theme.of(context).textTheme.bodyLarge,
          ),
          if (capture.placement.grams != null) ...[
            const SizedBox(height: 4),
            Text(
              '${capture.placement.grams!.toStringAsFixed(1)} g',
              style: Theme.of(context).textTheme.headlineSmall,
            ),
          ],
          if (capture.measuringFull &&
              capture.placement.grams != null &&
              capture.placement.grams! <= capture.emptyWeight!)
            const InlineErrorBanner(
              message:
                  'Full bottle must weigh more than the empty bottle. Check the bottle on the scale.',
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
            ),
        ],
      ] else ...[
        const SizedBox(height: 8),
        const Text('Both weights saved. Tap Save product to finish.'),
      ],
      if (_error != null) InlineErrorBanner(message: _error!),
      if (capture.identifier != null)
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton(
            onPressed: widget.locked ? null : capture.reset,
            child: const Text('Measure again'),
          ),
        ),
    ],
  );
}
