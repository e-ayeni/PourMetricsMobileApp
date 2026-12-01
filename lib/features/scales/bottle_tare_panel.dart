import 'dart:async';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../stocktaking/data/stocktake_repository.dart';
import '../inventory/presentation/barcode_scanner_screen.dart';
import 'lefu_scale_controller.dart';
import 'scale_connection_controls.dart';
import 'tare_scale_capture.dart';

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
        throw StateError('This QR is not a received bottle in this venue.');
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

  Future<void> _save() async {
    if (_busy) return;
    try {
      if (_pending == null) {
        if (_accessories == null || !_emptyConfirmed) {
          throw StateError(
            'Confirm the bottle is empty and dry, and select its cap/pourer setup.',
          );
        }
        final bottle = _bottle;
        if (bottle == null) throw StateError('Select a received bottle.');
        final expected = (bottle['tareWeightG'] as num?)?.toDouble();
        if (_manual) {
          final grams = double.tryParse(_weight.text);
          if (grams == null ||
              !grams.isFinite ||
              grams <= 5 ||
              grams > 5000 ||
              _reason.text.trim().isEmpty) {
            throw StateError(
              'Enter an empty-bottle weight between 5 and 5000 g and a reason for manual entry.',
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
            throw StateError('Scan this bottle before capturing tare.');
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
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Bottle tare accepted')));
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
          ? 'Connection unavailable. Reconnect and retry tare acceptance.'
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
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Record empty-bottle tare',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const Text(
              'Use an empty, dry bottle. Keep the same cap/pourer setup for stock counts.',
            ),
            if (!_manual && !_locked) ...[
              const ScaleConnectionControls(),
              if (!c.armed) ...[
                const Text(
                  'Zero the empty platform, scan the bottle QR, then place the empty bottle on the scale.',
                ),
                OutlinedButton(
                  onPressed: scale.connected
                      ? () async {
                          final confirmed = await showDialog<bool>(
                            context: context,
                            builder: (dialog) => AlertDialog(
                              title: const Text('Is the platform empty?'),
                              content: const Text(
                                'Remove the bottle before zeroing.',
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
                        }
                      : null,
                  child: Text(
                    scale.supportsRemoteZero
                        ? 'Zero empty platform'
                        : 'Zero using scale button',
                  ),
                ),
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
                Text('${_bottle?['productName'] ?? ''} · ${c.tag}'),
                Text(
                  c.canAccept
                      ? 'Stable tare ready'
                      : 'Leave the empty bottle still on the scale.',
                ),
                if (c.grams != null) Text('${c.grams!.toStringAsFixed(1)} g'),
                TextButton(
                  onPressed: c.reset,
                  child: const Text('Cancel capture'),
                ),
              ],
            ],
            DropdownButtonFormField<String>(
              key: const ValueKey('tare-accessories'),
              initialValue: _accessories,
              decoration: const InputDecoration(
                labelText: 'Cap / pourer setup',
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
              value: _emptyConfirmed,
              title: const Text('Bottle is empty and dry'),
              onChanged: _locked
                  ? null
                  : (v) => setState(() => _emptyConfirmed = v == true),
            ),
            if (_manual) ...[
              DropdownButtonFormField<String>(
                key: ValueKey('manual-tare-${widget.bottleId}'),
                initialValue: widget.bottleId,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Bottle for manual tare',
                ),
                items: widget.bottles
                    .map(
                      (b) => DropdownMenuItem(
                        value: b['id'] as String,
                        child: Text('${b['productName']} · ${b['rfidTag']}'),
                      ),
                    )
                    .toList(),
                onChanged: _locked
                    ? null
                    : (id) {
                        if (id != null) widget.onSelected(id);
                      },
              ),
              TextField(
                controller: _weight,
                enabled: !_locked,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: const InputDecoration(
                  labelText: 'Measured empty-bottle weight (g)',
                ),
              ),
              TextField(
                controller: _reason,
                enabled: !_locked,
                maxLength: 500,
                decoration: const InputDecoration(
                  labelText: 'Reason for manual entry',
                ),
              ),
            ],
            if (!_locked)
              TextButton(
                onPressed: () => setState(() {
                  _manual = !_manual;
                  c.reset();
                  _error = null;
                }),
                child: Text(
                  _manual
                      ? 'Use Bluetooth scale instead'
                      : 'Enter tare manually instead',
                ),
              ),
            if (_pending != null)
              const Text(
                'Confirmation interrupted. Retry the same acceptance to check its result.',
              ),
            if (_pending != null || _manual || c.canAccept)
              FilledButton(
                onPressed:
                    _busy ||
                        (_pending == null &&
                            (!_emptyConfirmed || _accessories == null))
                    ? null
                    : _save,
                child: Text(
                  _pending != null ? 'Retry tare acceptance' : 'Accept tare',
                ),
              ),
            if (_error != null) Text(_error!),
            if (_busy) const LinearProgressIndicator(),
            const SizedBox(height: 12),
            const Text('Tare history'),
            if (_history != null)
              FutureBuilder<List<Map<String, dynamic>>>(
                future: _history,
                builder: (context, snapshot) {
                  if (snapshot.hasError) {
                    return TextButton(
                      onPressed: () => setState(_loadHistory),
                      child: const Text('Retry tare history'),
                    );
                  }
                  if (!snapshot.hasData) {
                    return const LinearProgressIndicator();
                  }
                  if (snapshot.data!.isEmpty) {
                    return const Text('No tare measurements recorded yet.');
                  }
                  return Column(
                    children: snapshot.data!
                        .map(
                          (m) => ListTile(
                            title: Text(
                              '${m['tareG'] ?? 'Product default'} g · ${m['source']}',
                            ),
                            subtitle: Text(
                              '${m['recordedAt']} · ${m['accessorySetup']}\nOperator: ${m['operatorId']} · Scale: ${m['bluetoothIdentifier'] ?? 'Manual'}\nPrevious override: ${m['previousTareG'] ?? 'Product default'}${m['reason'] == null ? '' : '\n${m['reason']}'}',
                            ),
                          ),
                        )
                        .toList(),
                  );
                },
              ),
          ],
        ),
      ),
    );
  }
}
