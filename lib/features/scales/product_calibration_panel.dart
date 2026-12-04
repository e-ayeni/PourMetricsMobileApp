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
    this.completionMessage = 'Calibration ready. Tap Save product to finish.',
  });
  final ProductCalibrationCapture capture;
  final bool locked;
  final String completionMessage;

  @override
  State<ProductCalibrationPanel> createState() =>
      _ProductCalibrationPanelState();
}

class _ProductCalibrationPanelState extends State<ProductCalibrationPanel> {
  Timer? _timer;
  String? _announced;
  bool _ready = false,
      _confirmed = false,
      _lastSecond = false,
      _announcedDone = false;
  CalibrationMode _lastMode = CalibrationMode.emptyAndFull;
  String? _error;
  ProductCalibrationCapture get capture => widget.capture;

  @override
  void initState() {
    super.initState();
    _lastSecond = capture.measuringSecond;
    _lastMode = capture.mode;
    capture.addListener(_changed);
    _timer = Timer.periodic(
      const Duration(milliseconds: 500),
      (_) => _changed(),
    );
  }

  void _changed() {
    if (!mounted) return;
    if (_lastSecond != capture.measuringSecond || _lastMode != capture.mode) {
      _lastSecond = capture.measuringSecond;
      _lastMode = capture.mode;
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
  Widget build(BuildContext context) {
    final isPourOut = capture.mode == CalibrationMode.fullAndPourOut;
    final pourMlText = capture.pourOutMl.toStringAsFixed(0);
    final stepTitle = isPourOut
        ? (capture.measuringSecond
              ? '2. Pour out $pourMlText ml, then weigh again'
              : '1. Weigh full bottle')
        : (capture.measuringSecond
              ? '2. Weigh full bottle'
              : '1. Weigh empty bottle');
    final measureButtonLabel = isPourOut
        ? (capture.measuringSecond
              ? 'Measure after $pourMlText ml pour'
              : 'Measure full bottle')
        : (capture.measuringSecond
              ? 'Measure full bottle'
              : 'Measure empty bottle');
    final placePrompt = isPourOut
        ? (capture.measuringSecond
              ? 'Place bottle after pouring out $pourMlText ml'
              : 'Place full bottle')
        : (capture.measuringSecond
              ? 'Place full bottle'
              : 'Place empty bottle');
    final confirmLabel = isPourOut
        ? (capture.measuringSecond
              ? 'I poured out exactly $pourMlText ml from this bottle'
              : 'Bottle is full to the labelled volume (no cap)')
        : (capture.measuringSecond
              ? 'Bottle is full to the labelled volume'
              : 'Bottle is empty and dry');
    final acceptButtonLabel = isPourOut
        ? (capture.measuringSecond
              ? 'Accept weight after pour'
              : 'Accept full weight')
        : (capture.measuringSecond
              ? 'Accept full weight'
              : 'Accept empty weight');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const ScaleConnectionControls(compact: true),
        if (capture.supportsPourOut) ...[
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              ChoiceChip(
                label: const Text('Empty + Full'),
                selected: !isPourOut,
                onSelected: widget.locked
                    ? null
                    : (_) => capture.setMode(CalibrationMode.emptyAndFull),
              ),
              ChoiceChip(
                label: const Text('Full + pour out'),
                selected: isPourOut,
                onSelected: widget.locked
                    ? null
                    : (_) => capture.setMode(CalibrationMode.fullAndPourOut),
              ),
            ],
          ),
          if (isPourOut) ...[
            const SizedBox(height: 8),
            Text(
              'No empty bottle needed: weigh full, pour out a measured amount, then weigh again.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: [50.0, 100.0]
                  .map(
                    (ml) => ChoiceChip(
                      label: Text('Pour ${ml.toStringAsFixed(0)} ml'),
                      selected: capture.pourOutMl == ml,
                      onSelected: widget.locked || capture.measuringSecond
                          ? null
                          : (_) => capture.setPourOutMl(ml),
                    ),
                  )
                  .toList(),
            ),
          ],
        ],
        const SizedBox(height: 12),
        if (capture.fullWeight != null)
          Text('Full bottle: ${capture.fullWeight!.toStringAsFixed(1)} g'),
        if (capture.afterPourWeight != null)
          Text(
            'After $pourMlText ml pour: ${capture.afterPourWeight!.toStringAsFixed(1)} g',
          ),
        if (capture.emptyWeight != null)
          Text(
            isPourOut
                ? 'Calculated empty bottle: ${capture.emptyWeight!.toStringAsFixed(1)} g'
                : 'Empty bottle: ${capture.emptyWeight!.toStringAsFixed(1)} g',
          ),
        if (capture.calculatedDensity != null)
          Text(
            'Liquid density: ${capture.calculatedDensity!.toStringAsFixed(3)} g/ml',
          ),
        if (!capture.complete) ...[
          const SizedBox(height: 8),
          Text(stepTitle, style: Theme.of(context).textTheme.titleMedium),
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
              child: Text(measureButtonLabel),
            ),
          ] else ...[
            Text(
              capture.placement.grams == null
                  ? placePrompt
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
            if (capture.secondStepError != null)
              InlineErrorBanner(message: capture.secondStepError!),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(confirmLabel),
              value: _confirmed,
              onChanged: widget.locked
                  ? null
                  : (v) => setState(() => _confirmed = v == true),
            ),
            if (_ready && capture.canAccept)
              FilledButton(
                onPressed: widget.locked || !_confirmed ? null : capture.accept,
                child: Text(acceptButtonLabel),
              ),
          ],
        ] else ...[
          const SizedBox(height: 8),
          Text(widget.completionMessage),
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
}
