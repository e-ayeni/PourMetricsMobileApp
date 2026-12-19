import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../design/pm_colors.dart';
import '../design/pm_text.dart';
import '../design/pm_tokens.dart';
import '../format/pm_format.dart';

/// One option in a [PmFilterBar].
class PmFilterOption<T> {
  const PmFilterOption(this.value, this.label,
      {this.count, this.alert = false});
  final T value;
  final String label;
  final int? count;

  /// Shows the count in the danger colour: something here needs action.
  final bool alert;
}

/// A single row of pills that narrows the list below. Every option shows
/// its count. One selection at a time; scrolls sideways, never wraps.
class PmFilterBar<T> extends StatelessWidget {
  const PmFilterBar({
    super.key,
    required this.options,
    required this.value,
    required this.onChanged,
    this.padding = const EdgeInsets.symmetric(horizontal: PmSpace.s4),
  });

  final List<PmFilterOption<T>> options;
  final T value;
  final ValueChanged<T> onChanged;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final c = context.pm;
    return SizedBox(
      height: PmSize.touch,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: padding,
        itemCount: options.length,
        separatorBuilder: (_, __) => const SizedBox(width: PmSpace.s2),
        itemBuilder: (context, i) {
          final o = options[i];
          final selected = o.value == value;
          final fg = selected ? c.bg : c.ink;
          return Center(
            child: Semantics(
              button: true,
              selected: selected,
              child: Material(
                color: selected ? c.ink : c.surface,
                shape: StadiumBorder(
                    side: BorderSide(color: selected ? c.ink : c.borderStrong)),
                child: InkWell(
                  customBorder: const StadiumBorder(),
                  onTap: () => onChanged(o.value),
                  child: Container(
                    height: 36,
                    padding: const EdgeInsets.symmetric(horizontal: PmSpace.s3),
                    alignment: Alignment.center,
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      Text(o.label, style: PmText.label.copyWith(color: fg)),
                      if (o.count != null) ...[
                        const SizedBox(width: PmSpace.s1),
                        Text(
                          PmFormat.count(o.count!),
                          style: PmText.metricSm.copyWith(
                            fontSize: 14,
                            color: o.alert && o.count! > 0 && !selected
                                ? c.danger
                                : fg,
                          ),
                        ),
                      ],
                    ]),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// A whole number changed with two big buttons. Starts at the expected
/// value so agreeing costs nothing. Tap the number to type it.
class PmStepper extends StatefulWidget {
  const PmStepper({
    super.key,
    required this.value,
    required this.onChanged,
    this.min = 0,
    this.max = 10000,
    this.semanticLabel = 'Quantity',
    this.valueKey,
  });

  final int value;
  final ValueChanged<int> onChanged;
  final int min;
  final int max;
  final String semanticLabel;
  final Key? valueKey;

  @override
  State<PmStepper> createState() => _PmStepperState();
}

class _PmStepperState extends State<PmStepper> {
  Timer? _repeat;

  void _step(int delta) {
    final next = (widget.value + delta).clamp(widget.min, widget.max);
    if (next != widget.value) {
      HapticFeedback.selectionClick();
      widget.onChanged(next);
    }
  }

  void _startRepeat(int delta) {
    _repeat?.cancel();
    _repeat =
        Timer.periodic(const Duration(milliseconds: 120), (_) => _step(delta));
  }

  void _stopRepeat() {
    _repeat?.cancel();
    _repeat = null;
  }

  @override
  void dispose() {
    _stopRepeat();
    super.dispose();
  }

  Future<void> _type() async {
    final controller = TextEditingController(text: '${widget.value}');
    final result = await showDialog<int>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(widget.semanticLabel),
        content: TextField(
          controller: controller,
          autofocus: true,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          style: PmText.metricLg,
          textAlign: TextAlign.center,
          onSubmitted: (v) => Navigator.pop(dialog, int.tryParse(v)),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(dialog),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: () =>
                  Navigator.pop(dialog, int.tryParse(controller.text)),
              child: const Text('Use number')),
        ],
      ),
    );
    controller.dispose();
    if (result != null) {
      widget.onChanged(result.clamp(widget.min, widget.max));
    }
  }

  Widget _button(IconData icon, String label, int delta, bool enabled) {
    final c = context.pm;
    return Tooltip(
      message: label,
      excludeFromSemantics: true,
      child: Semantics(
        button: true,
        label: label,
        enabled: enabled,
        child: GestureDetector(
          onLongPressStart: enabled ? (_) => _startRepeat(delta) : null,
          onLongPressEnd: (_) => _stopRepeat(),
          child: Material(
            color: c.surface,
            shape: CircleBorder(side: BorderSide(color: c.borderStrong)),
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: enabled ? () => _step(delta) : null,
              child: SizedBox(
                width: 64,
                height: 64,
                child: Icon(icon, size: 28, color: enabled ? c.ink : c.border),
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.pm;
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        _button(Icons.remove, 'One fewer', -1, widget.value > widget.min),
        const SizedBox(width: PmSpace.s4),
        Semantics(
          label: widget.semanticLabel,
          value: '${widget.value}',
          button: true,
          child: InkWell(
            onTap: _type,
            borderRadius: PmRadius.mdAll,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 104),
              child: Text(
                '${widget.value}',
                key: widget.valueKey,
                textAlign: TextAlign.center,
                style: PmText.metric2xl.copyWith(color: c.ink),
              ),
            ),
          ),
        ),
        const SizedBox(width: PmSpace.s4),
        _button(Icons.add, 'One more', 1, widget.value < widget.max),
      ],
    );
  }
}
