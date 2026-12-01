import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../stocktaking/data/stocktake_repository.dart';
import '../stocktaking/data/offline_count_sync.dart';
import '../inventory/presentation/barcode_scanner_screen.dart';
import 'offline_bluetooth_capture.dart';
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
  OfflineBluetoothCapture? _capture;
  String? _error;
  Timer? _timer;
  final _notified = <String>{};
  @override
  void initState() {
    super.initState();
    unawaited(_prepare());
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => _changed());
  }

  Future<void> _prepare({bool refresh = false}) async {
    try {
      final sync = ref.read(offlineCountSyncProvider);
      final context = await sync.prepare(
        widget.session['id'] as String,
        refresh: refresh,
      );
      if (!mounted) return;
      final capture = OfflineBluetoothCapture(
        context: context,
        scale: ref.read(lefuScaleProvider),
        sync: sync,
      );
      await capture.restore();
      if (!mounted) {
        capture.dispose();
        return;
      }
      _capture?.dispose();
      _capture = capture..addListener(_changed);
      _error = null;
      _changed();
    } catch (e) {
      if (mounted) setState(() => _error = stocktakeError(e));
    }
  }

  void _changed() {
    if (!mounted) return;
    final capture = _capture;
    if (capture?.canAccept == true && _notified.add(capture!.placementId!)) {
      unawaited(HapticFeedback.mediumImpact());
    }
    setState(() {});
  }

  Future<void> _scan() async {
    final result = await Navigator.of(context).push<Map<String, dynamic>>(
      MaterialPageRoute(
        builder: (_) => const BarcodeScannerScreen(
          qrOnly: true,
          title: 'Scan bottle QR',
          returnMethod: true,
        ),
      ),
    );
    if (result == null || !mounted) return;
    try {
      final tag = (result['value'] as String).trim().toUpperCase();
      final entry = objects(widget.session['entries'])
          .where((e) => (e['tag'] as String).trim().toUpperCase() == tag)
          .firstOrNull;
      if (entry?['quantityMl'] != null) {
        final confirmed = await showDialog<bool>(
          context: context,
          builder: (c) => AlertDialog(
            title: const Text('Count this bottle again?'),
            content: const Text(
              'The new accepted reading replaces its draft quantity. Both acceptances remain auditable.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(c, false),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(c, true),
                child: const Text('Count again'),
              ),
            ],
          ),
        );
        if (confirmed != true || !mounted) return;
      }
      _capture!.begin(
        result['value'] as String,
        identification: result['method'] as String,
      );
      _error = null;
    } catch (e) {
      _error = e.toString().replaceFirst('Bad state: ', '');
    }
    _changed();
  }

  Future<void> _review(Map<String, dynamic> row) async {
    final controller = TextEditingController();
    final reason = await showDialog<String>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('Keep the server reading?'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'This accepted reading will be retained in the audit without changing the server quantity. Recount the bottle if needed.',
            ),
            TextField(
              controller: controller,
              decoration: const InputDecoration(labelText: 'Reason'),
              maxLength: 500,
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, controller.text.trim()),
            child: const Text('Keep server reading'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (reason == null || reason.isEmpty || !mounted) return;
    await ref
        .read(offlineCountSyncProvider)
        .reviewKeepingServer(row['payload']['commandId'] as String, reason);
    if (mounted) {
      await widget.onRefresh();
      await _prepare(refresh: true);
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _capture?.removeListener(_changed);
    _capture?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scale = ref.watch(lefuScaleProvider);
    ref.watch(offlineCountSyncProvider);
    final c = _capture;
    if (c != null) c.paused = widget.paused;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const ScaleConnectionControls(),
            if (c == null) ...[
              const Text('Preparing this count…'),
              if (_error != null)
                TextButton(
                  onPressed: _prepare,
                  child: const Text('Retry count preparation'),
                ),
            ],
            if (c != null && scale.connected && !c.matchesScale)
              const Text('Connect the scale assigned to this count.'),
            if (c != null && c.matchesScale) ...[
              if (!c.hasPlacement) ...[
                const Text(
                  'Remove all bottles, wait for zero, then scan the QR sticker on the next bottle.',
                ),
                TextButton(
                  onPressed: c.busy || widget.paused
                      ? null
                      : () => _prepare(refresh: true),
                  child: const Text('Refresh checklist and calibration'),
                ),
                OutlinedButton(
                  onPressed: c.busy || widget.paused
                      ? null
                      : () async {
                          final confirmed = await showDialog<bool>(
                            context: context,
                            builder: (dialog) => AlertDialog(
                              title: const Text('Is the platform empty?'),
                              content: const Text(
                                'Remove all bottles before setting zero.',
                              ),
                              actions: [
                                TextButton(
                                  onPressed: () => Navigator.pop(dialog, false),
                                  child: const Text('Cancel'),
                                ),
                                FilledButton(
                                  onPressed: () => Navigator.pop(dialog, true),
                                  child: const Text('Platform is empty'),
                                ),
                              ],
                            ),
                          );
                          if (confirmed == true) await scale.zero();
                        },
                  child: Text(
                    scale.supportsRemoteZero
                        ? 'Zero empty platform'
                        : 'Zero using scale button',
                  ),
                ),
                FilledButton.icon(
                  onPressed:
                      c.busy ||
                          widget.paused ||
                          scale.lastReading?.platformEmpty != true
                      ? null
                      : _scan,
                  icon: const Icon(Icons.qr_code_scanner),
                  label: const Text('Scan bottle QR'),
                ),
              ],
              if (c.hasPlacement) ...[
                if (c.productName != null)
                  Text(
                    c.productName!,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                Text(
                  c.awaitingRemoval
                      ? 'Accepted — remove the bottle'
                      : c.canAccept
                      ? 'Stable reading ready'
                      : 'Place the bottle on the scale and leave it still.',
                ),
                if (c.grams != null) Text('${c.grams!.toStringAsFixed(1)} g'),
                if (c.quantity != null)
                  Text('${c.quantity!.toStringAsFixed(1)} ml'),
                if (c.canAccept)
                  FilledButton(
                    onPressed: () async {
                      await c.accept();
                      if (mounted) await widget.onRefresh();
                    },
                    child: const Text('Accept & Next'),
                  ),
                if (c.awaitingRemoval &&
                    scale.lastReading?.platformEmpty == true)
                  OutlinedButton(
                    onPressed: c.busy ? null : c.confirmRemoval,
                    child: const Text('Confirm platform empty'),
                  ),
              ],
              if (scale.lastReading?.fresh != true)
                const Text(
                  'Waiting for a fresh scale reading. Wake the scale if needed.',
                ),
            ],
            FutureBuilder<List<Map<String, dynamic>>>(
              future: ref
                  .read(offlineCountSyncProvider)
                  .commands(widget.session['id'] as String),
              builder: (context, snapshot) {
                final blocked = (snapshot.data ?? [])
                    .where(
                      (r) => ['blocked', 'reviewPending'].contains(r['status']),
                    )
                    .toList();
                return Column(
                  children: [
                    for (final row in blocked)
                      ListTile(
                        title: const Text('Accepted reading needs review'),
                        subtitle: Text(
                          row['status'] == 'reviewPending'
                              ? 'Review decision awaiting reconciliation.'
                              : '${row['payload']['bottleId']} · ${row['issue'] ?? 'Retry or review before finalising.'}',
                        ),
                        trailing: row['status'] == 'blocked'
                            ? PopupMenuButton<String>(
                                enabled:
                                    !widget.paused && c?.hasPlacement != true,
                                onSelected: (value) async {
                                  if (value == 'retry') {
                                    await ref
                                        .read(offlineCountSyncProvider)
                                        .retryBlocked(
                                          row['payload']['commandId'] as String,
                                        );
                                  } else {
                                    await _review(row);
                                  }
                                  if (mounted) await widget.onRefresh();
                                },
                                itemBuilder: (_) => [
                                  const PopupMenuItem(
                                    value: 'retry',
                                    child: Text('Retry reconciliation'),
                                  ),
                                  const PopupMenuItem(
                                    value: 'review',
                                    child: Text(
                                      'Review and keep server reading',
                                    ),
                                  ),
                                ],
                              )
                            : null,
                      ),
                  ],
                );
              },
            ),
            if (_error != null) Text(_error!),
            if (c?.error != null) Text(c!.error!),
            if (c?.busy == true) const LinearProgressIndicator(),
          ],
        ),
      ),
    );
  }
}
