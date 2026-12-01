import '../../auth/providers/permissions_provider.dart';
import 'dart:async';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../data/stocktake_repository.dart';
import '../data/offline_count_sync.dart';
import '../data/sales_csv.dart';
import '../../scales/bluetooth_count_panel.dart';

class ShiftDetailScreen extends ConsumerStatefulWidget {
  const ShiftDetailScreen({super.key, required this.shiftId});
  final String shiftId;
  @override
  ConsumerState<ShiftDetailScreen> createState() => _ShiftDetailState();
}

class _ShiftDetailState extends ConsumerState<ShiftDetailScreen>
    with WidgetsBindingObserver {
  Map<String, dynamic>? _data;
  List<Map<String, dynamic>> _products = [], _bottles = [], _stations = [];
  String? _error;
  bool _busy = false, _fetching = false;
  Timer? _timer;
  final _notifiedPlacements = <(String, String)>{};
  (String, Map<String, dynamic>)? _pendingAdjustment;
  StocktakeRepository get _repo => ref.read(stocktakeRepositoryProvider);
  Map<String, dynamic> get _shift => object(_data!['shift']);
  Map<String, dynamic>? get _session => _data == null
      ? null
      : objects(
          _data!['sessions'],
        ).where((s) => s['isFinalised'] != true).firstOrNull;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load(setup: true);
    _startPolling();
  }

  @override
  void dispose() {
    _timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _timer?.cancel();
    if (state == AppLifecycleState.resumed) {
      _load();
      _startPolling();
    }
  }

  void _startPolling() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 2), (_) {
      if (!_busy && !_fetching && _session != null) _load();
    });
  }

  Future<void> _load({bool setup = false}) async {
    if (_fetching) return;
    _fetching = true;
    try {
      final data = await ref
          .read(offlineCountSyncProvider)
          .overlay(await _repo.detail(widget.shiftId));
      if (setup) {
        final venue = object(data['shift'])['venueId'] as String;
        _products = await _repo.products();
        _bottles = await _repo.bottles(venue);
        _stations = (await _repo.devices(venue))
            .where((d) => d['kind'] == 'Station' && d['isActive'] != false)
            .toList();
      }
      if (mounted) {
        final session = objects(
          data['sessions'],
        ).where((s) => s['isFinalised'] != true).firstOrNull;
        if (session != null) {
          final candidate = object(session['candidate']);
          final placementId = candidate['placementId'] as String?;
          final station = _stations
              .where((d) => d['id'] == session['deviceId'])
              .firstOrNull;
          final bluetooth = station?['bluetoothIdentifier'] as String?;
          final available = bluetooth == null;
          if (available &&
              candidate['state'] == 'ReadyToAccept' &&
              placementId != null &&
              _notifiedPlacements.add((session['id'] as String, placementId))) {
            unawaited(HapticFeedback.mediumImpact());
          }
        }
        setState(() {
          _data = data;
          _error = null;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = stocktakeError(e));
    } finally {
      _fetching = false;
    }
  }

  Future<bool> _run(Future<void> Function() action) async {
    if (_busy) return false;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
      await _load();
      return true;
    } catch (e) {
      if (mounted) setState(() => _error = stocktakeError(e));
      return false;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<bool> _confirm(String title, String description) async =>
      await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text(title),
          content: Text(description),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('Keep reviewing'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: const Text('Confirm'),
            ),
          ],
        ),
      ) ??
      false;
  Future<List<String>?> _fields(
    String title,
    List<(String, String)> fields,
  ) async {
    final controls = fields
        .map((f) => TextEditingController(text: f.$2))
        .toList();
    final result = await showDialog<List<String>>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(title),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: List.generate(
              fields.length,
              (i) => Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: TextField(
                  controller: controls[i],
                  maxLines: fields[i].$1.startsWith('reference,') ? 8 : 1,
                  decoration: InputDecoration(labelText: fields[i].$1),
                ),
              ),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.pop(c, controls.map((c) => c.text.trim()).toList()),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    // The dialog route may still be animating; controllers are disposed after its transition.
    Future.delayed(const Duration(milliseconds: 400), () {
      for (final control in controls) {
        control.dispose();
      }
    });
    return result;
  }

  Future<void> _manual(Map<String, dynamic> session, [String tag = '']) async {
    final values = await _fields('Manual scale reading', [
      ('Registered RFID identifier', tag),
      ('Gross bottle weight (g)', ''),
      ('Reason for manual entry', ''),
    ]);
    if (values == null || !mounted) return;
    final weight = double.tryParse(values[1]);
    if (weight == null || !weight.isFinite || weight < 0 || values[2].isEmpty) {
      setState(() => _error = 'Enter a valid weight and explanation.');
      return;
    }
    await _run(
      () => _repo.command('sessions/${session['id']}/manual', {
        'tag': values[0],
        'weightG': weight,
        'reason': values[2],
      }),
    );
  }

  Future<void> _resolve(
    Map<String, dynamic> session,
    Map<String, dynamic> entry,
  ) async {
    final values = await _fields('Resolve missing / exceptional bottle', [
      ('Confirmed remaining quantity (ml)', ''),
      ('Reason — missing does not mean empty', ''),
    ]);
    if (values == null || !mounted) return;
    final qty = double.tryParse(values[0]);
    if (qty == null || !qty.isFinite || qty < 0 || values[1].isEmpty) {
      setState(
        () => _error = 'Confirm the quantity and explain the exception.',
      );
      return;
    }
    await _run(
      () => _repo.command(
        'sessions/${session['id']}/entries/${entry['id']}/resolve',
        {'quantityMl': qty, 'reason': values[1]},
      ),
    );
  }

  Future<void> _finalise(Map<String, dynamic> session) async {
    final sync = ref.read(offlineCountSyncProvider);
    await sync.sync();
    if (await sync.hasUnsettled(session['id'] as String)) {
      if (mounted)
        setState(
          () => _error =
              'Finish removal and reconnect to reconcile all accepted readings before finalising.',
        );
      return;
    }

    final entries = objects(session['entries']);
    if (!await _confirm(
      'Finalise ${session['stage']} count?',
      '${entries.length} bottles; ${entries.where((e) => e['source'] == 'Manual').length} manual readings; ${entries.where((e) => e['source'] == 'Exception').length} explained exceptions. Finalised readings are locked.',
    )) {
      return;
    }
    if (mounted) {
      await _run(() => _repo.command('sessions/${session['id']}/finalise'));
    }
  }

  Future<void> _closing() async {
    String? device = _stations.firstOrNull?['id'] as String?;
    final selected = await showDialog<String>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => AlertDialog(
          title: const Text('Stop service and start closing'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'This records the trading cutoff. Keep stock unchanged while counting.',
              ),
              DropdownButtonFormField<String>(
                value: device,
                isExpanded: true,
                items: _stations
                    .map(
                      (s) => DropdownMenuItem(
                        value: s['id'] as String,
                        child: Text(s['barLocation'] as String),
                      ),
                    )
                    .toList(),
                onChanged: (v) => set(() => device = v),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: device == null ? null : () => Navigator.pop(c, device),
              child: const Text('Start closing count'),
            ),
          ],
        ),
      ),
    );
    if (selected != null && mounted) {
      await _run(
        () => _repo.command('shifts/${widget.shiftId}/closing', {
          'deviceId': selected,
        }),
      );
    }
  }

  Future<void> _adjust() async {
    if (_pendingAdjustment != null) {
      await _retryAdjustment();
      return;
    }
    final venue = _shift['venueId'] as String;
    try {
      _bottles = await _repo.bottles(venue);
    } catch (e) {
      if (mounted) setState(() => _error = stocktakeError(e));
      return;
    }
    if (!mounted) return;
    String kind = 'Sale';
    String? product = _products.firstOrNull?['id'] as String?, bottle;
    final quantity = TextEditingController(),
        reason = TextEditingController(),
        reference = TextEditingController(text: newStocktakeId());
    final body = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => AlertDialog(
          title: const Text('Record movement or sales'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<String>(
                  value: kind,
                  decoration: const InputDecoration(labelText: 'Type'),
                  items:
                      [
                            'Sale',
                            'Refund',
                            'Inbound',
                            'Outbound',
                            'Waste',
                            'Comp',
                            'Breakage',
                          ]
                          .map(
                            (v) => DropdownMenuItem(value: v, child: Text(v)),
                          )
                          .toList(),
                  onChanged: (v) => set(() {
                    kind = v!;
                    bottle = null;
                  }),
                ),
                DropdownButtonFormField<String>(
                  value: product,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Product'),
                  items: _products
                      .map(
                        (p) => DropdownMenuItem(
                          value: p['id'] as String,
                          child: Text(p['name'] as String),
                        ),
                      )
                      .toList(),
                  onChanged: (v) => set(() {
                    product = v;
                    bottle = null;
                  }),
                ),
                DropdownButtonFormField<String>(
                  value: bottle,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Bottle (required for inbound)',
                  ),
                  items: _bottles
                      .where((b) => b['productId'] == product)
                      .map(
                        (b) => DropdownMenuItem(
                          value: b['id'] as String,
                          child: Text(b['rfidTag'] as String),
                        ),
                      )
                      .toList(),
                  onChanged: (v) => set(() => bottle = v),
                ),
                TextField(
                  controller: quantity,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(labelText: 'Quantity (ml)'),
                ),
                TextField(
                  controller: reference,
                  decoration: const InputDecoration(
                    labelText: 'Unique receipt-line / movement reference',
                  ),
                ),
                TextField(
                  controller: reason,
                  decoration: const InputDecoration(labelText: 'Reason'),
                ),
                const Text(
                  'Inbound/outbound changes stock at this location. Waste, comps and breakage explain physical depletion; record each once.',
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                final qty = double.tryParse(quantity.text);
                if (product == null ||
                    qty == null ||
                    !qty.isFinite ||
                    qty <= 0 ||
                    reason.text.trim().isEmpty ||
                    reference.text.trim().isEmpty ||
                    kind == 'Inbound' && bottle == null) {
                  return;
                }
                Navigator.pop(c, {
                  'kind': kind,
                  'productId': product,
                  'bottleId': bottle,
                  'quantityMl': qty,
                  'reason': reason.text.trim(),
                  'reference': reference.text.trim(),
                  'effectiveAt':
                      _data!['tradingEndedAt'] ??
                      DateTime.now().toUtc().toIso8601String(),
                });
              },
              child: const Text('Record'),
            ),
          ],
        ),
      ),
    );
    Future.delayed(const Duration(milliseconds: 400), () {
      quantity.dispose();
      reason.dispose();
      reference.dispose();
    });
    if (body == null || !mounted) return;
    _pendingAdjustment = ('shifts/${widget.shiftId}/adjustments', body);
    await _retryAdjustment();
  }

  Future<void> _retryAdjustment() async {
    final pending = _pendingAdjustment;
    if (pending == null) return;
    await _run(() async {
      try {
        await _repo.command(pending.$1, pending.$2);
        if (mounted) setState(() => _pendingAdjustment = null);
      } on DioException catch (e) {
        final status = e.response?.statusCode;
        // A rejected request can be corrected; a timeout keeps its original reference for retry.
        if (mounted &&
            status != null &&
            status >= 400 &&
            status < 500 &&
            status != 408 &&
            status != 429) {
          setState(() => _pendingAdjustment = null);
        }
        rethrow;
      }
    });
  }

  Future<void> _importSales() async {
    if (_pendingAdjustment != null) {
      await _retryAdjustment();
      return;
    }
    final values = await _fields('Paste mapped sales CSV', [
      ('reference,productId,quantity,servingMl', ''),
    ]);
    if (values == null || !mounted) return;
    try {
      final rows = parseMappedSalesCsv(values[0]);
      if (rows.any((r) => !_products.any((p) => p['id'] == r['productId']))) {
        throw const FormatException(
          'Map every sale to a registered product before importing.',
        );
      }
      final preview = rows
          .take(20)
          .map(
            (r) =>
                '${r['reference']} · ${_products.firstWhere((p) => p['id'] == r['productId'])['name']} · ${r['quantity']} × ${r['servingMl']} ml',
          )
          .join('\n');
      if (!await _confirm(
        'Import ${rows.length} mapped sale lines?',
        '$preview\nNegative quantities are refunds. References prevent duplicate imports.',
      )) {
        return;
      }
      if (!mounted) return;
      _pendingAdjustment = (
        'shifts/${widget.shiftId}/sales-import',
        {'rows': rows},
      );
      await _retryAdjustment();
    } catch (e) {
      if (mounted) setState(() => _error = stocktakeError(e));
    }
  }

  Future<void> _transfer() async {
    if (_pendingAdjustment != null) {
      await _retryAdjustment();
      return;
    }
    try {
      await _prepareTransfer();
    } catch (e) {
      if (mounted) setState(() => _error = stocktakeError(e));
    }
  }

  Future<void> _prepareTransfer() async {
    final shifts = (await _repo.shifts(_shift['venueId'] as String))
        .where(
          (s) =>
              s['status'] == 'Trading' &&
              s['id'] != widget.shiftId &&
              s['locationId'] != _shift['locationId'],
        )
        .toList();
    final bottles = (await _repo.bottles(
      _shift['venueId'] as String,
    )).where((b) => b['stockLocationId'] == _shift['locationId']).toList();
    if (!mounted) return;
    if (shifts.isEmpty || bottles.isEmpty) {
      setState(
        () => _error =
            'A transfer needs an active bottle here and a trading shift at another location in this venue.',
      );
      return;
    }
    String destination = shifts.first['id'] as String,
        bottle = bottles.first['id'] as String;
    final qty = TextEditingController(),
        reason = TextEditingController(),
        reference = newStocktakeId();
    final body = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => AlertDialog(
          title: const Text('Transfer bottle'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<String>(
                  value: destination,
                  items: shifts
                      .map(
                        (s) => DropdownMenuItem(
                          value: s['id'] as String,
                          child: Text(s['name'] as String),
                        ),
                      )
                      .toList(),
                  onChanged: (v) => set(() => destination = v!),
                ),
                DropdownButtonFormField<String>(
                  value: bottle,
                  items: bottles
                      .map(
                        (b) => DropdownMenuItem(
                          value: b['id'] as String,
                          child: Text(b['rfidTag'] as String),
                        ),
                      )
                      .toList(),
                  onChanged: (v) => set(() => bottle = v!),
                ),
                TextField(
                  controller: qty,
                  decoration: const InputDecoration(
                    labelText: 'Quantity transferred (ml)',
                  ),
                ),
                TextField(
                  controller: reason,
                  decoration: const InputDecoration(labelText: 'Reason'),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                final ml = double.tryParse(qty.text);
                if (ml == null ||
                    !ml.isFinite ||
                    ml <= 0 ||
                    reason.text.trim().isEmpty) {
                  return;
                }
                Navigator.pop(c, {
                  'destinationShiftId': destination,
                  'bottleId': bottle,
                  'quantityMl': ml,
                  'reason': reason.text.trim(),
                  'reference': reference,
                });
              },
              child: const Text('Transfer'),
            ),
          ],
        ),
      ),
    );
    Future.delayed(const Duration(milliseconds: 400), () {
      qty.dispose();
      reason.dispose();
    });
    if (body != null && mounted) {
      _pendingAdjustment = ('shifts/${widget.shiftId}/transfer', body);
      await _retryAdjustment();
    }
  }

  Future<void> _registerCandidate(
    Map<String, dynamic> session,
    Map<String, dynamic> candidate,
  ) async {
    await context.push(
      Uri(
        path: '/inventory/register-bottle',
        queryParameters: {
          'rfidTag': candidate['tag'] as String,
          'venueId': _shift['venueId'] as String,
          'deviceId': session['deviceId'] as String,
        },
      ).toString(),
    );
    if (!mounted) return;
    await _run(() async {
      final bottles = await _repo.bottles(_shift['venueId'] as String);
      final bottle = bottles
          .where((b) => b['rfidTag'] == candidate['tag'])
          .firstOrNull;
      if (bottle == null) {
        throw StateError(
          'Register the issued sticker and bottle before continuing.',
        );
      }
      if (session['stage'] != 'Opening') {
        throw StateError(
          'Record an inbound movement for this new bottle, then refresh the count.',
        );
      }
      await _repo.command('sessions/${session['id']}/include-bottle', {
        'bottleId': bottle['id'],
      });
    });
  }

  Future<void> _simulate(Map<String, dynamic> session) async {
    final entries = objects(session['entries']);
    final values = await _fields('Development station simulator', [
      (
        'RFID tag',
        entries.where((e) => e['quantityMl'] == null).firstOrNull?['tag']
                as String? ??
            '',
      ),
      ('Weight (g)', '1100'),
    ]);
    if (values == null || !mounted) return;
    final weight = double.tryParse(values[1]);
    if (weight == null || !weight.isFinite || weight < 0) return;
    final candidate = object(session['candidate']),
        placement = candidate['placementId'] as String? ?? newStocktakeId(),
        now = DateTime.now().toUtc();
    await _run(() async {
      for (var i = 0; i < 4; i++) {
        await _repo.command('sessions/${session['id']}/simulate', {
          'placementId': placement,
          'eventId': newStocktakeId(),
          'tag': values[0],
          'weightG': weight,
          'measuredAt': now
              .subtract(Duration(milliseconds: 1500 - i * 500))
              .toIso8601String(),
          'removed': false,
        });
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final session = _session;
    return Scaffold(
      appBar: AppBar(
        title: Text(_data == null ? 'Stocktake' : _shift['name'] as String),
        actions: [
          IconButton(
            onPressed: _busy ? null : () => _load(setup: true),
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: _data == null
          ? Center(
              child: _error == null
                  ? const CircularProgressIndicator()
                  : Text(_error!),
            )
          : RefreshIndicator(
              onRefresh: () => _load(setup: true),
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  Text(
                    _shift['status'] as String,
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                  if (_error != null)
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Text(_error!),
                      ),
                    ),
                  if (_busy) const LinearProgressIndicator(),
                  if (_pendingAdjustment != null)
                    FilledButton(
                      onPressed: _busy ? null : _retryAdjustment,
                      child: const Text(
                        'Retry pending movement using the same reference',
                      ),
                    ),
                  if (session != null) ..._countWidgets(session),
                  if (_shift['status'] == 'Trading') ...[
                    const Text(
                      'Opening count approved. Record stock movements and sales during service.',
                    ),
                    FilledButton(
                      onPressed: _busy || !ref.can('counts.perform')
                          ? null
                          : _closing,
                      child: const Text('Stop service & start closing count'),
                    ),
                    OutlinedButton(
                      onPressed: _busy || !ref.can('stock.move')
                          ? null
                          : _transfer,
                      child: const Text('Transfer to another bar location'),
                    ),
                  ],
                  if (['Trading', 'Closing'].contains(_shift['status']))
                    OutlinedButton(
                      onPressed: _busy || !ref.can('stock.adjust')
                          ? null
                          : _adjust,
                      child: const Text('Record movement / sales'),
                    ),
                  if (['Trading', 'Closing'].contains(_shift['status']))
                    OutlinedButton(
                      onPressed: _busy || !ref.can('sales.import')
                          ? null
                          : _importSales,
                      child: const Text('Import mapped sales CSV'),
                    ),
                  if (_data!['report'] != null) ...[
                    const Text(
                      'Shift closed. Approved quantities and reconciliation are locked.',
                    ),
                    ...objects(_data!['report']).map(
                      (r) => Card(
                        child: ListTile(
                          title: Text(r['productName'] as String),
                          subtitle: Text(
                            'Physical: ${r['physicalMl']} ml · Sales: ${r['salesMl']} ml\nDocumented non-sale: ${r['nonSaleMl']} ml',
                          ),
                          trailing: Text('${r['varianceMl']} ml\nvariance'),
                        ),
                      ),
                    ),
                    const Text(
                      'Detailed reports and CSV exports are available in the web dashboard. Variance is a review signal, not proof of theft.',
                    ),
                  ],
                  ExpansionTile(
                    title: const Text('Movements and sales'),
                    children: objects(_data!['adjustments'])
                        .map(
                          (a) => ListTile(
                            title: Text('${a['kind']} · ${a['quantityMl']} ml'),
                            subtitle: Text(
                              '${a['reference']} · ${a['reason']}',
                            ),
                          ),
                        )
                        .toList(),
                  ),
                  ExpansionTile(
                    title: const Text('Audit history'),
                    children: objects(_data!['audit'])
                        .map(
                          (a) => ListTile(
                            title: Text(a['action'] as String),
                            subtitle: Text('${a['at']} · ${a['detail']}'),
                          ),
                        )
                        .toList(),
                  ),
                  if (ref.can('counts.approve') &&
                      !['Closed', 'Cancelled'].contains(_shift['status']))
                    TextButton(
                      onPressed: _busy
                          ? null
                          : () async {
                              final v = await _fields('Cancel shift', [
                                ('Reason', ''),
                              ]);
                              if (v != null && v[0].isNotEmpty && mounted) {
                                await _run(
                                  () => _repo.command(
                                    'shifts/${widget.shiftId}/cancel',
                                    v[0],
                                  ),
                                );
                              }
                            },
                      child: const Text(
                        'Cancel shift and retain audit records',
                      ),
                    ),
                ],
              ),
            ),
    );
  }

  List<Widget> _countWidgets(Map<String, dynamic> session) {
    final entries = objects(session['entries']),
        candidate = object(session['candidate']),
        state = candidate['state'] as String;
    final allCounted = entries.every((e) => e['quantityMl'] != null);
    final station = _stations
        .where((d) => d['id'] == session['deviceId'])
        .firstOrNull;
    final bluetoothIdentifier = station?['bluetoothIdentifier'] as String?;
    return [
      const SizedBox(height: 16),
      Text(
        '${session['stage']} count · ${entries.where((e) => e['quantityMl'] != null).length} / ${entries.length}',
        style: Theme.of(context).textTheme.titleLarge,
      ),
      if (bluetoothIdentifier == null)
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(switch (state) {
                  'Idle' => 'Place the next tagged bottle on the station',
                  'ReadyToAccept' => 'Stable reading ready',
                  'AcceptedAwaitingRemoval' => 'Accepted — remove the bottle',
                  _ => 'Waiting for a stable, identified reading',
                }),
                if (candidate['productName'] != null)
                  Text(candidate['productName'] as String),
                if (candidate['tag'] != null) Text('RFID: ${candidate['tag']}'),
                if (candidate['weightG'] != null)
                  Text(
                    '${(candidate['weightG'] as num).toStringAsFixed(1)} g',
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                if (candidate['quantityMl'] != null)
                  Text(
                    'Estimated remaining: ${(candidate['quantityMl'] as num).toStringAsFixed(1)} ml',
                  ),
                if (candidate['issue'] != null)
                  Text(candidate['issue'] as String),
                if (ref.can('counts.perform') &&
                    state == 'ReadyToAccept' &&
                    bluetoothIdentifier == null)
                  FilledButton(
                    onPressed: _busy
                        ? null
                        : () => _run(
                            () => _repo.command(
                              'sessions/${session['id']}/accept',
                              {'placementId': candidate['placementId']},
                            ),
                          ),
                    child: const Text('Accept & Next'),
                  ),
                OutlinedButton(
                  onPressed:
                      !_busy && ref.can('counts.override') && state == 'Idle'
                      ? () => _manual(session)
                      : null,
                  child: const Text('Enter an explained manual scale reading'),
                ),
                if (state == 'UnknownTag' && candidate['tag'] != null)
                  TextButton(
                    onPressed: _busy
                        ? null
                        : () => _registerCandidate(session, candidate),
                    child: const Text('Register this bottle'),
                  ),
                const Text(
                  'Bottle tare and liquid density determine the estimate. Real hardware accuracy must be validated.',
                ),
              ],
            ),
          ),
        ),
      if (bluetoothIdentifier != null && ref.can('counts.perform'))
        BluetoothCountPanel(
          key: ValueKey(session['id']),
          session: session,
          identifier: bluetoothIdentifier,
          paused: _busy,
          onRefresh: () async {
            if (_data != null) {
              final data = await ref
                  .read(offlineCountSyncProvider)
                  .overlay(_data!);
              if (mounted) setState(() => _data = data);
            }
            unawaited(_load());
          },
        ),
      if (kDebugMode && _data!['simulatorAvailable'] == true)
        ExpansionTile(
          title: const Text('Development simulator'),
          children: [
            TextButton(
              onPressed: _busy || state == 'AcceptedAwaitingRemoval'
                  ? null
                  : () => _simulate(session),
              child: const Text('Place / update simulated bottle'),
            ),
            TextButton(
              onPressed: _busy || candidate['placementId'] == null
                  ? null
                  : () => _run(
                      () =>
                          _repo.command('sessions/${session['id']}/simulate', {
                            'placementId': candidate['placementId'],
                            'eventId': newStocktakeId(),
                            'tag': null,
                            'weightG': 0,
                            'measuredAt': DateTime.now()
                                .toUtc()
                                .toIso8601String(),
                            'removed': true,
                          }),
                    ),
              child: const Text('Remove simulated bottle'),
            ),
          ],
        ),
      ...entries.map(
        (e) => Card(
          child: ListTile(
            title: Text(e['productName'] as String),
            subtitle: Text(
              '${e['tag']}\n${e['quantityMl'] ?? 'Not counted'}${e['quantityMl'] != null ? ' ml · ${e['source'] == 'MobileBluetoothOffline' ? 'QR scale reading' : e['source']}' : ''}${e['exceptionReason'] != null ? '\n${e['exceptionReason']}' : ''}',
            ),
            isThreeLine: true,
            trailing: PopupMenuButton<String>(
              enabled: !_busy && ref.can('counts.override') && state == 'Idle',
              onSelected: (v) {
                if (v == 'manual') {
                  _manual(session, e['tag'] as String);
                } else {
                  _resolve(session, e);
                }
              },
              itemBuilder: (_) => [
                const PopupMenuItem(
                  value: 'manual',
                  child: Text('Manual scale reading'),
                ),
                const PopupMenuItem(
                  value: 'exception',
                  child: Text('Resolve exception'),
                ),
              ],
            ),
          ),
        ),
      ),
      FilledButton(
        onPressed:
            !_busy &&
                state == 'Idle' &&
                allCounted &&
                entries.isNotEmpty &&
                ref.can('counts.approve')
            ? () => _finalise(session)
            : null,
        child: const Text('Review & finalise count'),
      ),
    ];
  }
}
