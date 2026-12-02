import 'dart:async';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/widgets/ux_helpers.dart';
import '../inventory/presentation/barcode_scanner_screen.dart';
import '../stocktaking/data/stocktake_repository.dart';
import 'lefu_scale_controller.dart';
import 'scale_connection_controls.dart';
import 'tare_scale_capture.dart';

const emptyWeightHelpPoints = [
  'Empty bottle weight is the weight of a completely empty, dry bottle with its usual cap or pourer.',
  'PourMetrics subtracts this weight during counts to calculate the remaining liquor in ml.',
  'Always weigh with the same cap or pourer you use during service.',
  'Empty bottle weights cannot be changed while a shift count is active.',
];

class BottleTarePanel extends ConsumerStatefulWidget {
  const BottleTarePanel({
    super.key,
    required this.bottles,
    required this.bottleId,
    required this.onSelected,
    required this.onSaved,
    this.scanQr,
  });
  final List<Map<String, dynamic>> bottles;
  final String? bottleId;
  final void Function(String) onSelected;
  final Future<void> Function() onSaved;
  final Future<Map<String, dynamic>?> Function()? scanQr;

  @override
  ConsumerState<BottleTarePanel> createState() => _BottleTarePanelState();
}

class _BottleTarePanelState extends ConsumerState<BottleTarePanel> {
  TareScaleCapture? _capture;
  Timer? _timer;
  String? _accessories, _error, _notified, _pendingBottle;
  String _method = 'QrScan';
  bool _manual = false, _busy = false, _emptyConfirmed = false;
  Map<String, dynamic>? _pending;
  final _weight = TextEditingController(), _reason = TextEditingController();
  Future<List<Map<String, dynamic>>>? _history;
  bool get _locked => _busy || _pending != null;
  Map<String, dynamic>? get _bottle =>
      widget.bottles.where((b) => b['id'] == widget.bottleId).firstOrNull;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => _changed());
    _loadHistory();
  }

  void _loadHistory() {
    final id = widget.bottleId;
    _history = id == null
        ? null
        : ref.read(stocktakeRepositoryProvider).tareHistory(id);
  }

  @override
  void didUpdateWidget(covariant BottleTarePanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.bottleId != widget.bottleId) {
      if (_capture?.tag !=
          _bottle?['rfidTag']?.toString().trim().toUpperCase()) {
        _capture?.reset();
      }
      _loadHistory();
    }
  }

  void _changed() {
    if (!mounted) return;
    if (_capture?.canAccept == true && _notified != _capture?.commandId) {
      _notified = _capture!.commandId;
      unawaited(HapticFeedback.mediumImpact());
    }
    setState(() {});
  }

  Future<void> _scan() async {
    final navigator = Navigator.of(context);
    final result = widget.scanQr != null
        ? await widget.scanQr!()
        : await navigator.push<Map<String, dynamic>>(
            MaterialPageRoute(
              builder: (_) => const BarcodeScannerScreen(
                qrOnly: true,
                title: 'Scan empty bottle QR',
                returnMethod: true,
              ),
            ),
          );
    if (!mounted || result == null) return;
    try {
      final tag = (result['value'] as String).trim().toUpperCase();
      final matches = widget.bottles
          .where((b) => b['rfidTag']?.toString().trim().toUpperCase() == tag)
          .toList();
      if (matches.length != 1) {
        throw StateError(
          'This QR is not a received bottle in this venue. Receive the bottle first.',
        );
      }
      _capture!.begin(tag);
      _method = result['method'] == 'QrScan' ? 'QrScan' : 'ManualQr';
      widget.onSelected(matches.single['id'] as String);
      _error = null;
    } catch (e) {
      _error = stocktakeError(e);
    }
    _changed();
  }

  Future<void> _zeroScale(LefuScaleController scale) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('Is the scale empty?'),
        content: const Text('Remove the bottle before zeroing.'),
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

  Future<void> _save() async {
    if (_busy) return;
    try {
      if (_pending == null) {
        if (_accessories == null || !_emptyConfirmed) {
          throw StateError(
            'Confirm the bottle is empty and dry, and choose its cap or pourer setup.',
          );
        }
        final bottle = _bottle;
        if (bottle == null) throw StateError('Select a received bottle first.');
        final expected = (bottle['tareWeightG'] as num?)?.toDouble();
        if (_manual) {
          final grams = double.tryParse(_weight.text);
          if (grams == null ||
              !grams.isFinite ||
              grams <= 5 ||
              grams > 5000 ||
              _reason.text.trim().isEmpty) {
            throw StateError(
              'Enter an empty bottle weight between 5 and 5000 g and a reason for manual entry.',
            );
          }
          _pending = {
            'commandId': newStocktakeId(),
            'source': 'Manual',
            'emptyBottleConfirmed': true,
            'tag': bottle['rfidTag'],
            'identificationMethod': 'BottleSelection',
            'accessorySetup': _accessories,
            'reason': _reason.text.trim(),
            'expectedTareWeightG': expected,
            'manualWeightG': grams,
            'acceptedAt': DateTime.now().toUtc().toIso8601String(),
          };
        } else {
          if (_capture?.tag !=
              bottle['rfidTag']?.toString().trim().toUpperCase()) {
            throw StateError(
              'Scan this bottle QR before saving its empty bottle weight.',
            );
          }
          _pending = _capture!.payload(
            method: _method,
            accessories: _accessories!,
            expectedTare: expected,
          );
        }
        _pendingBottle = bottle['id'] as String;
      }
      setState(() {
        _busy = true;
        _error = null;
      });
      await ref
          .read(stocktakeRepositoryProvider)
          .recordTare(_pendingBottle!, _pending!);
      if (!mounted) return;
      _pending = null;
      _pendingBottle = null;
      _capture?.reset();
      _weight.clear();
      _reason.clear();
      _emptyConfirmed = false;
      if (!mounted) return;
      await widget.onSaved();
      if (!mounted) return;
      _loadHistory();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Empty bottle weight saved')),
      );
    } catch (e) {
      // An uncertain network result retains the exact command ID/evidence for an idempotent retry.
      if (e is DioException &&
          e.response != null &&
          (e.response!.statusCode ?? 500) < 500) {
        _pending = null;
        _pendingBottle = null;
        _capture?.reset();
      }
      _error = e is DioException && e.response == null
          ? 'Connection lost. Reconnect and tap Retry saving weight.'
          : stocktakeError(e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _capture?.dispose();
    _weight.dispose();
    _reason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scale = ref.watch(lefuScaleProvider);
    if (_capture?.scale != scale) {
      _capture?.dispose();
      _capture = TareScaleCapture(scale)..addListener(_changed);
    }
    final c = _capture!;
    final showWeightFields = c.armed || _manual || _pending != null;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    _manual ? 'Enter empty bottle weight' : 'Weigh empty bottle',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                if (!_locked)
                  PopupMenuButton<String>(
                    tooltip: 'More options',
                    onSelected: (value) {
                      if (value == 'toggle_manual') {
                        setState(() {
                          _manual = !_manual;
                          c.reset();
                          _error = null;
                        });
                      } else if (value == 'zero') {
                        _zeroScale(scale);
                      } else if (value == 'help') {
                        showHelpSheet(
                          context,
                          title: 'Empty bottle weight help',
                          points: emptyWeightHelpPoints,
                        );
                      }
                    },
                    itemBuilder: (_) => [
                      if (!_manual && scale.connected && !c.armed)
                        PopupMenuItem(
                          value: 'zero',
                          child: Text(
                            scale.supportsRemoteZero
                                ? 'Zero empty scale'
                                : 'Zero using scale button',
                          ),
                        ),
                      PopupMenuItem(
                        value: 'toggle_manual',
                        child: Text(
                          _manual
                              ? 'Use Bluetooth scale instead'
                              : 'Enter weight manually',
                        ),
                      ),
                      const PopupMenuItem(
                        value: 'help',
                        child: Text('Empty bottle weight help'),
                      ),
                    ],
                  ),
              ],
            ),
            if (!_manual && !_locked) ...[
              const SizedBox(height: 8),
              const ScaleConnectionControls(compact: true),
              const SizedBox(height: 12),
              if (!c.armed) ...[
                Text(
                  scale.connected
                      ? (scale.lastReading?.platformEmpty == true
                            ? 'Scale ready'
                            : 'Remove everything from the scale')
                      : 'Connect your scale to begin',
                  style: Theme.of(context).textTheme.bodyLarge,
                ),
                const SizedBox(height: 12),
                FilledButton.icon(
                  onPressed:
                      scale.connected &&
                          scale.lastReading?.platformEmpty == true
                      ? _scan
                      : null,
                  icon: const Icon(Icons.qr_code_scanner),
                  label: const Text('Scan empty bottle QR'),
                ),
              ] else ...[
                Text(
                  _bottle?['productName']?.toString() ?? 'Selected bottle',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 4),
                Text(
                  c.canAccept
                      ? 'Ready to save'
                      : c.grams == null
                      ? 'Place empty bottle'
                      : 'Hold bottle still',
                ),
                if (c.grams != null) ...[
                  const SizedBox(height: 4),
                  Text(
                    '${c.grams!.toStringAsFixed(1)} g',
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                ],
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton(
                    onPressed: c.reset,
                    child: const Text('Cancel capture'),
                  ),
                ),
              ],
            ],
            if (showWeightFields) ...[
              const SizedBox(height: 12),
              if (_manual) ...[
                DropdownButtonFormField<String>(
                  key: ValueKey('manual-tare-${widget.bottleId}'),
                  initialValue: widget.bottleId,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Bottle'),
                  items: widget.bottles
                      .map(
                        (b) => DropdownMenuItem(
                          value: b['id'] as String,
                          child: Text(
                            '${b['productName']}${b['bottleVolumeMl'] != null ? ' · ${b['bottleVolumeMl']} ml' : ''}',
                          ),
                        ),
                      )
                      .toList(),
                  onChanged: _locked
                      ? null
                      : (id) {
                          if (id != null) widget.onSelected(id);
                        },
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _weight,
                  enabled: !_locked,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(
                    labelText: 'Empty bottle weight (g)',
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _reason,
                  enabled: !_locked,
                  maxLength: 500,
                  decoration: const InputDecoration(
                    labelText: 'Reason for manual entry',
                  ),
                ),
              ],
              DropdownButtonFormField<String>(
                key: const ValueKey('tare-accessories'),
                initialValue: _accessories,
                decoration: const InputDecoration(
                  labelText: 'Cap or pourer setup',
                ),
                items: const [
                  'No cap or pourer',
                  'Original cap fitted',
                  'Pourer fitted',
                ].map((s) => DropdownMenuItem(value: s, child: Text(s))).toList(),
                onChanged: _locked
                    ? null
                    : (v) => setState(() => _accessories = v),
              ),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: _emptyConfirmed,
                title: const Text('Bottle is empty and dry'),
                onChanged: _locked
                    ? null
                    : (v) => setState(() => _emptyConfirmed = v == true),
              ),
            ],
            if (_pending != null)
              const NoticeBanner(
                message:
                    'Saving was interrupted. Tap Retry saving weight to confirm safely.',
              ),
            if (_error != null) InlineErrorBanner(message: _error!),
            if (_pending != null || _manual || c.canAccept) ...[
              const SizedBox(height: 8),
              FilledButton(
                onPressed:
                    _busy ||
                        (_pending == null &&
                            (!_emptyConfirmed || _accessories == null))
                    ? null
                    : _save,
                child: Text(
                  _pending != null
                      ? 'Retry saving weight'
                      : 'Save empty bottle weight',
                ),
              ),
            ],
            if (_busy) ...[
              const SizedBox(height: 8),
              const LinearProgressIndicator(),
            ],
            if (_history != null) ...[
              const SizedBox(height: 8),
              ExpansionTile(
                tilePadding: EdgeInsets.zero,
                title: const Text('Previous weights'),
                children: [
                  FutureBuilder<List<Map<String, dynamic>>>(
                    future: _history,
                    builder: (context, snapshot) {
                      if (snapshot.hasError) {
                        return InlineErrorBanner(
                          message: 'Could not load weight history.',
                          actionLabel: 'Retry',
                          onAction: () => setState(_loadHistory),
                        );
                      }
                      if (!snapshot.hasData) {
                        return const LinearProgressIndicator();
                      }
                      if (snapshot.data!.isEmpty) {
                        return const Padding(
                          padding: EdgeInsets.only(bottom: 12),
                          child: Text('No empty bottle weights saved yet.'),
                        );
                      }
                      return Column(
                        children: snapshot.data!
                            .map(
                              (m) => ListTile(
                                contentPadding: EdgeInsets.zero,
                                title: Text(
                                  '${m['tareG'] ?? 'Product default'} g · ${m['source']}',
                                ),
                                subtitle: Text(
                                  '${m['accessorySetup']}${m['reason'] == null ? '' : ' · ${m['reason']}'}',
                                ),
                                trailing: const Icon(
                                  Icons.chevron_right,
                                  size: 18,
                                ),
                                onTap: () => showDetailsDialog(
                                  context,
                                  title: 'Weight details',
                                  details: [
                                    (
                                      'Weight',
                                      '${m['tareG'] ?? 'Product default'} g',
                                    ),
                                    ('Source', '${m['source'] ?? '—'}'),
                                    (
                                      'Cap / pourer',
                                      '${m['accessorySetup'] ?? '—'}',
                                    ),
                                    ('Recorded', '${m['recordedAt'] ?? '—'}'),
                                    (
                                      'Previous weight',
                                      '${m['previousTareG'] ?? 'Product default'}',
                                    ),
                                    (
                                      'Scale',
                                      '${m['bluetoothIdentifier'] ?? 'Manual'}',
                                    ),
                                    ('Operator ID', '${m['operatorId'] ?? '—'}'),
                                    if (m['reason'] != null)
                                      ('Reason', '${m['reason']}'),
                                  ],
                                ),
                              ),
                            )
                            .toList(),
                      );
                    },
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}
