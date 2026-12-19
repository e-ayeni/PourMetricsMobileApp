import 'package:flutter/material.dart';
import '../../../core/ui/ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/widgets/ux_helpers.dart';
import '../../auth/providers/permissions_provider.dart';
import '../../scales/bottle_tare_panel.dart';
import '../data/stocktake_repository.dart';
import '../providers/monitoring_provider.dart';

const _stockAreasHelpPoints = [
  'Stock areas are counting zones in your venue, such as Main Bar or Store Room.',
  'Assign each bottle to the stock area where it is stored and counted.',
  'Stock areas cannot be changed for bottles during an active shift; record a movement or transfer instead.',
];

class StockSetupScreen extends ConsumerStatefulWidget {
  const StockSetupScreen({super.key, this.emptyWeight = false});
  final bool emptyWeight;
  @override
  ConsumerState<StockSetupScreen> createState() => _StockSetupState();
}

class _StockSetupState extends ConsumerState<StockSetupScreen> {
  List<Map<String, dynamic>> _bottles = [], _locations = [], _products = [];
  String? _bottle, _product, _location, _error, _venue;
  bool _busy = false, _loading = true, _qrTracking = true;
  final _manualEmptyG = TextEditingController();
  final _manualReason = TextEditingController();
  bool _emptyConfirmed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _manualEmptyG.dispose();
    _manualReason.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final access = await ref.read(monitoringAccessProvider.future);
      _venue = access?.venueId;
      if (_venue == null) throw StateError('Select a venue in Shifts first.');
      final repo = ref.read(stocktakeRepositoryProvider),
          locations = await repo.locations(_venue!);
      final bottles = await repo.bottles(_venue!);
      final products = await repo.products();
      if (!mounted) return;
      setState(() {
        _qrTracking = access?.qrTracking == true;
        _locations = locations;
        _bottles = bottles;
        _products = products;
        _location ??= locations.firstOrNull?['id'] as String?;
        _bottle ??= bottles.firstOrNull?['id'] as String?;
        _product ??= products.firstOrNull?['id'] as String?;
        final selected = bottles.where((b) => b['id'] == _bottle).firstOrNull;
        _location = selected?['stockLocationId'] as String? ?? _location;
      });
    } catch (e) {
      if (mounted) setState(() => _error = stocktakeError(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _run(Future<void> Function() action, String savedMessage) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
      await _load();
      if (mounted) {
        showPmSnack(context, savedMessage, tone: PmTone.success);
      }
    } catch (e) {
      if (mounted) setState(() => _error = stocktakeError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _createAreaDialog() async {
    var name = '';
    final created = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, update) => AlertDialog(
          title: const Text('Add stock area'),
          content: TextField(
            autofocus: true,
            maxLength: 100,
            decoration: const InputDecoration(
              labelText: 'Area name (e.g. Main Bar)',
            ),
            onChanged: (v) => update(() => name = v),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: name.trim().isEmpty
                  ? null
                  : () => Navigator.pop(ctx, name.trim()),
              child: const Text('Add area'),
            ),
          ],
        ),
      ),
    );
    if (created == null || _venue == null || !mounted) return;
    await _run(
      () => ref.read(stocktakeRepositoryProvider).command('locations', {
        'venueId': _venue,
        'name': created,
      }),
      'Stock area added',
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          title:
              Text(widget.emptyWeight ? 'Empty bottle weight' : 'Stock areas'),
          actions: [
            HelpIconButton(
              title: widget.emptyWeight
                  ? 'Empty bottle weight help'
                  : 'Stock areas help',
              points: widget.emptyWeight
                  ? emptyWeightHelpPoints
                  : _stockAreasHelpPoints,
            ),
            if (!widget.emptyWeight && ref.can('venues.manage'))
              IconButton(
                tooltip: 'Add stock area',
                icon: const Icon(Icons.add),
                onPressed: _busy || _venue == null ? null : _createAreaDialog,
              ),
          ],
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  if (_error != null) InlineErrorBanner(message: _error!),
                  if (widget.emptyWeight && ref.can('tare.measure'))
                    if (_qrTracking)
                      BottleTarePanel(
                        bottles: _bottles,
                        bottleId: _bottle,
                        onSelected: (id) => setState(() {
                          _bottle = id;
                          final bottle =
                              _bottles.firstWhere((b) => b['id'] == id);
                          _location =
                              bottle['stockLocationId'] as String? ?? _location;
                        }),
                        onSaved: _load,
                      )
                    else
                      PmCard(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text(
                              'Empty-bottle weight for a product',
                              style: PmText.title,
                            ),
                            const SizedBox(height: PmSpace.s1),
                            Text(
                              'Saved once for each product and used in every count.',
                              style: PmText.bodySm
                                  .copyWith(color: context.pm.inkMuted),
                            ),
                            const SizedBox(height: 12),
                            DropdownButtonFormField<String>(
                              key: ValueKey('tare-product-$_product'),
                              initialValue: _product,
                              isExpanded: true,
                              decoration: const InputDecoration(
                                labelText: 'Product',
                              ),
                              items: _products
                                  .map(
                                    (p) => DropdownMenuItem(
                                      value: p['id'] as String,
                                      child: Text(
                                        '${p['name']} · ${p['bottleVolumeMl']} ml (now ${p['emptyWeightG']} g)',
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                  )
                                  .toList(),
                              onChanged: _busy
                                  ? null
                                  : (v) => setState(() => _product = v),
                            ),
                            const SizedBox(height: 12),
                            TextField(
                              controller: _manualEmptyG,
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                decimal: true,
                              ),
                              decoration: const InputDecoration(
                                labelText: 'Empty bottle weight (g)',
                              ),
                            ),
                            const SizedBox(height: 12),
                            TextField(
                              controller: _manualReason,
                              decoration: const InputDecoration(
                                labelText:
                                    'Reason / cap setup (e.g. Bare bottle)',
                              ),
                            ),
                            CheckboxListTile(
                              contentPadding: EdgeInsets.zero,
                              value: _emptyConfirmed,
                              onChanged: _busy
                                  ? null
                                  : (v) => setState(
                                      () => _emptyConfirmed = v == true),
                              title: const Text('Bottle is empty and dry'),
                            ),
                            const SizedBox(height: 8),
                            FilledButton(
                              onPressed: _busy ||
                                      _product == null ||
                                      _venue == null ||
                                      !_emptyConfirmed
                                  ? null
                                  : () async {
                                      final grams = double.tryParse(
                                        _manualEmptyG.text.trim(),
                                      );
                                      final reason = _manualReason.text.trim();
                                      if (grams == null ||
                                          !grams.isFinite ||
                                          grams <= 5 ||
                                          grams > 5000 ||
                                          reason.isEmpty) {
                                        setState(
                                          () => _error =
                                              'Enter an empty weight between 5 and 5000 g and a short reason.',
                                        );
                                        return;
                                      }
                                      await _run(
                                        () => ref
                                            .read(stocktakeRepositoryProvider)
                                            .recordProductTare(_product!, {
                                          'venueId': _venue,
                                          'commandId': newStocktakeId(),
                                          'source': 'Manual',
                                          'accessorySetup': 'Bare bottle',
                                          'reason': reason,
                                          'manualWeightG': grams,
                                          'acceptedAt': DateTime.now()
                                              .toUtc()
                                              .toIso8601String(),
                                          'emptyBottleConfirmed': true,
                                        }),
                                        'Empty bottle weight saved',
                                      );
                                      if (mounted) {
                                        _manualEmptyG.clear();
                                        _manualReason.clear();
                                        setState(() => _emptyConfirmed = false);
                                      }
                                    },
                              child: const Text('Save empty bottle weight'),
                            ),
                          ],
                        ),
                      ),
                  if (!widget.emptyWeight) ...[
                    if (_locations.isEmpty) ...[
                      const NoticeBanner(
                        message:
                            'No stock areas yet. Add your first area (such as Main Bar or Store Room) before assigning bottles.',
                      ),
                      const SizedBox(height: 12),
                      if (ref.can('venues.manage'))
                        FilledButton.icon(
                          onPressed: _busy || _venue == null
                              ? null
                              : _createAreaDialog,
                          icon: const Icon(Icons.add),
                          label: const Text('Add stock area'),
                        ),
                    ] else ...[
                      Text(
                        'Assign bottle to area',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: 12),
                      DropdownButtonFormField<String>(
                        key: ValueKey('location-bottle-$_bottle'),
                        initialValue: _bottle,
                        isExpanded: true,
                        decoration: const InputDecoration(labelText: 'Bottle'),
                        items: _bottles
                            .map(
                              (b) => DropdownMenuItem(
                                value: b['id'] as String,
                                child: Text(
                                  '${b['productName']}${b['bottleVolumeMl'] != null ? ' · ${b['bottleVolumeMl']} ml' : ''}',
                                ),
                              ),
                            )
                            .toList(),
                        onChanged: _busy
                            ? null
                            : (v) => setState(() {
                                  _bottle = v;
                                  final b =
                                      _bottles.firstWhere((b) => b['id'] == v);
                                  _location = b['stockLocationId'] as String? ??
                                      _location;
                                }),
                      ),
                      const SizedBox(height: 12),
                      DropdownButtonFormField<String>(
                        key: ValueKey('stock-location-$_location'),
                        initialValue: _location,
                        isExpanded: true,
                        decoration:
                            const InputDecoration(labelText: 'Stock area'),
                        items: _locations
                            .map(
                              (l) => DropdownMenuItem(
                                value: l['id'] as String,
                                child: Text(l['name'] as String),
                              ),
                            )
                            .toList(),
                        onChanged:
                            _busy ? null : (v) => setState(() => _location = v),
                      ),
                      const SizedBox(height: 16),
                      FilledButton(
                        onPressed: !ref.can('stock.move') ||
                                _busy ||
                                _bottle == null ||
                                _location == null
                            ? null
                            : () => _run(() async {
                                  final bottle = _bottles.firstWhere(
                                    (b) => b['id'] == _bottle,
                                  );
                                  await ref
                                      .read(stocktakeRepositoryProvider)
                                      .assign(
                                        _bottle!,
                                        _location!,
                                        (bottle['tareWeightG'] as num?)
                                            ?.toDouble(),
                                        preserveTare: true,
                                      );
                                }, 'Bottle area saved'),
                        child: const Text('Save bottle area'),
                      ),
                    ],
                  ],
                ],
              ),
      );
}
