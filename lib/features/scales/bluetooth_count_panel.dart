import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../stocktaking/data/stocktake_repository.dart';
import 'bluetooth_count_capture.dart';
import 'lefu_scale_controller.dart';
import 'scale_connection_controls.dart';

class BluetoothCountPanel extends ConsumerStatefulWidget {
  const BluetoothCountPanel({
    super.key,
    required this.session,
    required this.identifier,
    required this.paused,
    required this.onRefresh,
  });
  final Map<String, dynamic> session;
  final String identifier;
  final bool paused;
  final Future<void> Function() onRefresh;
  @override
  ConsumerState<BluetoothCountPanel> createState() =>
      _BluetoothCountPanelState();
}

class _BluetoothCountPanelState extends ConsumerState<BluetoothCountPanel> {
  late final BluetoothCountCapture _capture;
  String? _selectedTag;
  final _notifiedPlacements = <String>{};
  Timer? _freshnessTimer;
  @override
  void initState() {
    super.initState();
    _capture = BluetoothCountCapture(
      sessionId: widget.session['id'] as String,
      identifier: widget.identifier,
      scale: ref.read(lefuScaleProvider),
      repository: ref.read(stocktakeRepositoryProvider),
    )..addListener(_changed);
    _capture.updateSession(widget.session);
    _freshnessTimer = Timer.periodic(
      const Duration(seconds: 1),
      (_) => _changed(),
    );
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _freshnessTimer?.cancel();
    _capture.removeListener(_changed);
    _capture.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scale = ref.watch(lefuScaleProvider);
    _capture.paused = widget.paused;
    _capture.updateSession(widget.session);
    final entries = objects(widget.session['entries']);
    final candidate = object(widget.session['candidate']);
    final idle = candidate['state'] == 'Idle' && !_capture.hasPlacement;
    final ready = candidate['state'] == 'ReadyToAccept';
    if (ready &&
        _capture.canAccept &&
        _notifiedPlacements.add(candidate['placementId'] as String)) {
      unawaited(HapticFeedback.mediumImpact());
    }
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const ScaleConnectionControls(),
            if (scale.connected && !_capture.matchesScale)
              const Text(
                'Connect the scale assigned to this count. Check its identifier in Devices.',
              ),
            if (_capture.matchesScale) ...[
              if (scale.lastReading?.fresh != true)
                const Text(
                  'Waiting for a fresh scale reading. Wake the scale if needed.',
                ),
              if (idle) ...[
                const Text(
                  'Remove all bottles before zeroing the platform. Select the bottle you will place next.',
                ),
                OutlinedButton(
                  onPressed: _capture.busy || widget.paused
                      ? null
                      : () async {
                          final confirmed = await showDialog<bool>(
                            context: context,
                            builder: (c) => AlertDialog(
                              title: const Text('Is the platform empty?'),
                              content: const Text(
                                'Remove all bottles before setting zero.',
                              ),
                              actions: [
                                TextButton(
                                  onPressed: () => Navigator.pop(c, false),
                                  child: const Text('Cancel'),
                                ),
                                FilledButton(
                                  onPressed: () => Navigator.pop(c, true),
                                  child: const Text('Platform is empty'),
                                ),
                              ],
                            ),
                          );
                          if (confirmed == true) await scale.zero();
                        },
                  child: const Text('Zero empty platform'),
                ),
                DropdownButtonFormField<String>(
                  initialValue: _selectedTag,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Bottle on scale',
                  ),
                  items: entries
                      .map(
                        (e) => DropdownMenuItem(
                          value: e['tag'] as String,
                          child: Text("${e['productName']} · ${e['tag']}"),
                        ),
                      )
                      .toList(),
                  onChanged: widget.paused
                      ? null
                      : (v) => setState(() => _selectedTag = v),
                ),
                FilledButton(
                  onPressed:
                      _selectedTag == null ||
                          widget.paused ||
                          scale.lastReading?.platformEmpty != true
                      ? null
                      : () => _capture.begin(_selectedTag!),
                  child: const Text('Weigh selected bottle'),
                ),
              ],
              if (_capture.hasPlacement &&
                  !_capture.armed &&
                  !_capture.awaitingRemoval &&
                  candidate['state'] != 'AcceptedAwaitingRemoval')
                const Text(
                  'Remove the bottle to restart weighing after reconnecting or resuming this count.',
                ),
              if (_capture.awaitingRemoval &&
                  candidate['state'] != 'AcceptedAwaitingRemoval')
                const Text('Accepted — remove the bottle'),
              if (_capture.armed)
                const Text(
                  'Place the selected bottle on the scale and leave it still.',
                ),
              if (ready && _capture.hasPlacement && _capture.canAccept)
                FilledButton(
                  onPressed: () async {
                    await _capture.accept();
                    if (mounted) await widget.onRefresh();
                  },
                  child: const Text('Accept & Next'),
                ),
              if (_capture.hasPlacement &&
                  scale.lastReading?.platformEmpty == true)
                OutlinedButton(
                  onPressed: _capture.busy || widget.paused
                      ? null
                      : () async {
                          await _capture.confirmRemoval();
                          if (mounted) await widget.onRefresh();
                        },
                  child: const Text('Confirm platform empty'),
                ),
              if (_capture.hasPending)
                TextButton(
                  onPressed: _capture.busy || widget.paused
                      ? null
                      : _capture.retry,
                  child: const Text('Retry saved scale reading'),
                ),
            ],
            if (_capture.error != null) Text(_capture.error!),
            if (_capture.busy) const LinearProgressIndicator(),
          ],
        ),
      ),
    );
  }
}
