import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../data/stocktake_repository.dart';
import '../providers/monitoring_provider.dart';
import '../../scales/bottle_tare_panel.dart';

class StockSetupScreen extends ConsumerStatefulWidget {
  const StockSetupScreen({super.key});
  @override
  ConsumerState<StockSetupScreen> createState() => _StockSetupState();
}

class _StockSetupState extends ConsumerState<StockSetupScreen> {
  List<Map<String, dynamic>> _bottles = [], _locations = [];
  String? _bottle, _location, _error, _venue;
  bool _busy = false, _loading = true;
  final _name = TextEditingController();
  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _name.dispose();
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
      if (!mounted) return;
      setState(() {
        _locations = locations;
        _bottles = bottles;
        _location ??= locations.firstOrNull?['id'] as String?;
        _bottle ??= bottles.firstOrNull?['id'] as String?;
        final selected = bottles.where((b) => b['id'] == _bottle).firstOrNull;
        _location = selected?['stockLocationId'] as String? ?? _location;
      });
    } catch (e) {
      if (mounted) setState(() => _error = stocktakeError(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
      await _load();
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Stock setup saved')));
      }
    } catch (e) {
      if (mounted) setState(() => _error = stocktakeError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Locations & bottle tare')),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  const Text(
                    'Receive new QR-labelled bottles from Inventory → Receive Stock. Use this screen for stock locations and individual empty-bottle tare overrides.',
                  ),
                  if (_error != null)
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Text(_error!),
                      ),
                    ),
                  BottleTarePanel(
                    bottles: _bottles,
                    bottleId: _bottle,
                    onSelected: (id) => setState(() {
                      _bottle = id;
                      final bottle = _bottles.firstWhere((b) => b['id'] == id);
                      _location =
                          bottle['stockLocationId'] as String? ?? _location;
                    }),
                    onSaved: _load,
                  ),
                  const SizedBox(height: 24),
                  const Text('Stock location management'),
                  TextField(
                    controller: _name,
                    decoration: const InputDecoration(
                      labelText: 'New stock location name',
                    ),
                    maxLength: 100,
                  ),
                  OutlinedButton(
                    onPressed: _busy || _venue == null
                        ? null
                        : () => _run(
                              () =>
                                  ref.read(stocktakeRepositoryProvider).command(
                                'locations',
                                {'venueId': _venue, 'name': _name.text.trim()},
                              ),
                            ),
                    child: const Text('Add stock location'),
                  ),
                  const SizedBox(height: 24),
                  DropdownButtonFormField<String>(
                    key: ValueKey('location-bottle-$_bottle'),
                    initialValue: _bottle,
                    isExpanded: true,
                    decoration: const InputDecoration(
                        labelText: 'Bottle for stock location'),
                    items: _bottles
                        .map(
                          (b) => DropdownMenuItem(
                            value: b['id'] as String,
                            child:
                                Text('${b['productName']} · ${b['rfidTag']}'),
                          ),
                        )
                        .toList(),
                    onChanged: _busy
                        ? null
                        : (v) => setState(() {
                              _bottle = v;
                              final b =
                                  _bottles.firstWhere((b) => b['id'] == v);
                              _location =
                                  b['stockLocationId'] as String? ?? _location;
                            }),
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    key: ValueKey('stock-location-$_location'),
                    initialValue: _location,
                    isExpanded: true,
                    decoration:
                        const InputDecoration(labelText: 'Stock location'),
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
                  const SizedBox(height: 12),
                  const Text(
                    'Use a consistent cap/pourer setup. Location/tare changes are blocked during active shifts; record movements instead.',
                  ),
                  FilledButton(
                    onPressed: _busy || _bottle == null || _location == null
                        ? null
                        : () => _run(() async {
                              final bottle = _bottles
                                  .firstWhere((b) => b['id'] == _bottle);
                              await ref
                                  .read(stocktakeRepositoryProvider)
                                  .assign(
                                      _bottle!,
                                      _location!,
                                      (bottle['tareWeightG'] as num?)
                                          ?.toDouble(),
                                      preserveTare: true);
                            }),
                    child: const Text('Save stock location'),
                  ),
                ],
              ),
      );
}
