import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/widgets/ux_helpers.dart';
import '../inventory/presentation/barcode_scanner_screen.dart';
import '../stocktaking/data/offline_count_sync.dart';
import '../stocktaking/data/stocktake_repository.dart';
import 'lefu_scale_controller.dart';
import 'offline_bluetooth_capture.dart';
import 'scale_connection_controls.dart';

const _countHelpPoints = [
  'Set the scale to grams (g) and zero the empty scale using its physical button.',
  'Scan the bottle QR sticker before placing the bottle on the scale.',
  'Hold the bottle still until your phone vibrates, tap Accept & Next, then remove the bottle.',
  'PourMetrics subtracts the bottle’s saved empty weight to calculate remaining liquor in ml.',
];

final countScannerProvider =
    Provider<Future<Map<String, dynamic>?> Function(BuildContext)>(
      (ref) =>
          (context) => Navigator.of(context).push<Map<String, dynamic>>(
            MaterialPageRoute(
              builder: (_) => const BarcodeScannerScreen(
                qrOnly: true,
                title: 'Scan bottle QR',
                returnMethod: true,
              ),
            ),
          ),
    );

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
    final result = await ref.read(countScannerProvider)(context);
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
              'The new accepted reading replaces its draft quantity. Both readings stay in the audit log.',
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

  Future<void> _zeroScale(LefuScaleController scale) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('Is the scale empty?'),
        content: const Text('Remove any bottle before zeroing the scale.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: const Text('Scale is empty'),
          ),
        ],
      ),
    );
    if (confirmed == true) await scale.zero();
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
              'This reading stays in the audit log without changing the server quantity. Recount the bottle if needed.',
            ),
            const SizedBox(height: 12),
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

  String _bottleLabel(String? bottleId) {
    if (bottleId == null) return 'Bottle';
    final fromContext = objects(_capture?.context['bottles'])
        .where((b) => b['bottleId'] == bottleId)
        .firstOrNull;
    if (fromContext?['productName'] is String) {
      return fromContext!['productName'] as String;
    }
    final fromEntries = objects(widget.session['entries'])
        .where((e) => e['bottleId'] == bottleId)
        .firstOrNull;
    if (fromEntries?['productName'] is String) {
      return fromEntries!['productName'] as String;
    }
    return 'Bottle';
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
            Row(
              children: [
                const Expanded(child: ScaleConnectionControls(compact: true)),
                if (c != null && c.matchesScale) ...[
                  const HelpIconButton(
                    title: 'Scale help',
                    tooltip: 'Scale help',
                    points: _countHelpPoints,
                  ),
                  PopupMenuButton<String>(
                    tooltip: 'Scale options',
                    enabled: !c.busy && !widget.paused && !c.hasPlacement,
                    onSelected: (action) {
                      if (action == 'refresh') {
                        _prepare(refresh: true);
                      } else if (action == 'zero') {
                        _zeroScale(scale);
                      }
                    },
                    itemBuilder: (_) => [
                      PopupMenuItem(
                        value: 'zero',
                        child: Text(
                          scale.supportsRemoteZero
                              ? 'Zero empty scale'
                              : 'Zero using scale button',
                        ),
                      ),
                      const PopupMenuItem(
                        value: 'refresh',
                        child: Text('Refresh checklist and calibration'),
                      ),
                    ],
                  ),
                ],
              ],
            ),
            if (c == null) ...[
              const SizedBox(height: 8),
              if (_error != null)
                InlineErrorBanner(
                  message: _error!,
                  actionLabel: 'Retry preparation',
                  onAction: _prepare,
                )
              else
                const Text('Preparing this count…'),
            ],
            if (c != null && scale.connected && !c.matchesScale)
              const InlineErrorBanner(
                message:
                    'Wrong scale connected. Disconnect and connect the scale assigned to this count.',
              ),
            if (c != null && c.matchesScale) ...[
              const SizedBox(height: 8),
              if (!c.hasPlacement) ...[
                if (scale.lastReading != null)
                  Text(
                    '${scale.lastReading!.grams.toStringAsFixed(1)} g',
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                const SizedBox(height: 4),
                Text(
                  scale.lastReading?.platformEmpty == true
                      ? 'Scan next bottle'
                      : 'Remove everything from the scale',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 12),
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
                if (c.quantity != null)
                  Text(
                    '${c.quantity!.toStringAsFixed(1)} ml',
                    style: Theme.of(context).textTheme.headlineMedium,
                  ),
                if (c.grams != null) Text('${c.grams!.toStringAsFixed(1)} g'),
                const SizedBox(height: 8),
                Semantics(
                  liveRegion: true,
                  child: Text(
                    c.guidance,
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                ),
                if (c.canAccept) ...[
                  const SizedBox(height: 12),
                  FilledButton(
                    onPressed: () async {
                      await c.accept();
                      if (mounted) await widget.onRefresh();
                    },
                    child: const Text('Accept & Next'),
                  ),
                ],
                if (c.awaitingRemoval &&
                    scale.lastReading?.platformEmpty == true) ...[
                  const SizedBox(height: 12),
                  OutlinedButton(
                    onPressed: c.busy ? null : c.confirmRemoval,
                    child: const Text('Retry bottle removal'),
                  ),
                ],
              ],
            ],
            if (_error != null && c != null)
              InlineErrorBanner(message: _error!),
            if (c?.error != null) InlineErrorBanner(message: c!.error!),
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
                if (blocked.isEmpty) return const SizedBox.shrink();
                return Column(
                  children: [
                    const SizedBox(height: 8),
                    for (final row in blocked)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Accepted reading needs review'),
                        subtitle: Text(
                          row['status'] == 'reviewPending'
                              ? 'Review decision awaiting sync.'
                              : '${_bottleLabel(row['payload']['bottleId'] as String?)} · ${row['issue'] ?? 'Retry or review before finalising.'}',
                        ),
                        onTap: () => showDetailsDialog(
                          context,
                          title: _bottleLabel(
                            row['payload']['bottleId'] as String?,
                          ),
                          details: [
                            (
                              'Bottle ID',
                              '${row['payload']['bottleId'] ?? '—'}',
                            ),
                            (
                              'Issue',
                              '${row['issue'] ?? 'Needs review before finalising.'}',
                            ),
                          ],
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
                                itemBuilder: (_) => const [
                                  PopupMenuItem(
                                    value: 'retry',
                                    child: Text('Retry sync'),
                                  ),
                                  PopupMenuItem(
                                    value: 'review',
                                    child: Text('Keep server reading'),
                                  ),
                                ],
                              )
                            : null,
                      ),
                  ],
                );
              },
            ),
            if (c?.busy == true) ...[
              const SizedBox(height: 8),
              const LinearProgressIndicator(),
            ],
          ],
        ),
      ),
    );
  }
}
