import 'dart:async';
import 'dart:convert';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../core/widgets/error_view.dart';
import '../../../core/widgets/ux_helpers.dart';
import '../../auth/providers/permissions_provider.dart';
import '../../inventory/presentation/barcode_scanner_screen.dart';
import '../../scales/bluetooth_count_panel.dart';
import '../data/offline_count_sync.dart';
import '../data/sales_csv.dart';
import '../data/stocktake_repository.dart';
import '../providers/monitoring_provider.dart';
import 'sealed_count_sheet.dart';

const _countingHelpPoints = [
  'Count open bottles on the scale and record unopened bottles using Sealed count.',
  'PourMetrics uses each product’s saved empty bottle weight and calibration to estimate remaining liquor in ml.',
  'Tap any item in the list to view details, mark finished products (0 ml), or enter a manual reading.',
  'Use the top-right menu during service to record movements, transfers, or sales imports.',
];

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
    List<(String, String, bool)> fields,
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
                  keyboardType: fields[i].$3
                      ? const TextInputType.numberWithOptions(decimal: true)
                      : TextInputType.text,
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
    Future.delayed(const Duration(milliseconds: 400), () {
      for (final control in controls) {
        control.dispose();
      }
    });
    return result;
  }

  bool get _qrTracking {
    if (_data == null) return false;
    final flag = _shift['qrTrackingEnabled'];
    if (flag is bool) return flag;
    return ref.read(monitoringAccessProvider).valueOrNull?.qrTracking ?? false;
  }

  Future<void> _recordSealed(
    Map<String, dynamic> session, [
    Map<String, dynamic>? presetProduct,
  ]) async {
    final presetId =
        presetProduct?['id'] as String? ??
        presetProduct?['productId'] as String?;
    final initialProduct = presetId == null
        ? null
        : _products.where((p) => p['id'] == presetId).firstOrNull;
    final entries = objects(session['entries']);
    final existingSealed = presetId == null
        ? null
        : entries
            .where(
              (e) =>
                  e['productId'] == presetId &&
                  e['entryKind'] == 'SealedCount' &&
                  e['quantityMl'] != null,
            )
            .firstOrNull;
    final expectedSealed = presetId == null
        ? null
        : entries
            .where((e) => e['productId'] == presetId)
            .map((e) => (e['expectedSealedQuantity'] as num?)?.toInt())
            .where((v) => v != null && v > 0)
            .firstOrNull;

    final result = await showSealedCountSheet(
      context,
      products: _products,
      initialProduct: initialProduct,
      initialQuantity: (existingSealed?['sealedQuantity'] as num?)?.toInt(),
      expectedQuantity: expectedSealed,
      existingHasPhoto: existingSealed?['hasPhoto'] == true,
      existingNote: existingSealed?['exceptionReason'] as String?,
    );
    if (result == null || !mounted) return;
    await _saveSealedResult(session, result);
  }

  Future<void> _scanSealedBarcode(Map<String, dynamic> session) async {
    final scanned = await Navigator.of(context).push<Map<String, dynamic>>(
      MaterialPageRoute(
        builder: (_) => const BarcodeScannerScreen(
          qrOnly: false,
          title: 'Scan sealed bottle barcode',
          returnMethod: true,
        ),
      ),
    );
    if (scanned == null || !mounted) return;
    final raw = (scanned['value'] as String? ?? '').trim();
    final stripped = raw.replaceFirst(RegExp(r'^0+'), '');
    final matched = _products.where((p) {
      final code = (p['barcode'] as String? ?? '').trim();
      if (code.isEmpty) return false;
      return code == raw || code.replaceFirst(RegExp(r'^0+'), '') == stripped;
    }).firstOrNull;
    if (matched == null) {
      setState(
        () => _error =
            'No active product matched barcode "$raw". Search and pick it below.',
      );
      await _recordSealed(session);
      return;
    }
    await _recordSealed(session, matched);
  }

  Future<void> _quickConfirmSealed(
    Map<String, dynamic> session,
    Map<String, dynamic> entry,
    int expectedQty,
  ) async {
    final productId = entry['productId'] as String;
    final product = _products.where((p) => p['id'] == productId).firstOrNull;
    final vol =
        (product?['bottleVolumeMl'] as num?)?.toDouble() ??
        (((entry['expectedQuantityMl'] as num?)?.toDouble() ?? 0) /
            expectedQty);
    if (vol <= 0) {
      await _recordSealed(session, {'id': productId});
      return;
    }
    await _saveSealedResult(
      session,
      SealedCountResult(
        productId: productId,
        productName:
            (product?['name'] as String?) ??
            (entry['productName'] as String? ?? 'Product'),
        bottleVolumeMl: vol,
        quantity: expectedQty,
      ),
    );
  }

  Future<void> _saveSealedResult(
    Map<String, dynamic> session,
    SealedCountResult result,
  ) async {
    final sync = ref.read(offlineCountSyncProvider);
    await _run(() async {
      await sync.saveSealedCount(
        sessionId: session['id'] as String,
        productId: result.productId,
        productName: result.productName,
        bottleVolumeMl: result.bottleVolumeMl,
        quantity: result.quantity,
        reason: result.reason,
        photoBase64: result.photoBase64,
        photoContentType: result.photoContentType,
        clearPhoto: result.clearPhoto,
      );
    });
  }

  Future<void> _viewEntryPhoto(Map<String, dynamic> entry) async {
    final localBase64 = entry['_localPhotoBase64'] as String?;
    final entryId = entry['id'] as String;
    final title =
        '${entry['productName'] ?? 'Product'} · ${entry['sealedQuantity'] ?? 0} sealed';
    await showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      title,
                      style: Theme.of(ctx).textTheme.titleMedium,
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.pop(ctx),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              if (localBase64 != null)
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: Image.memory(
                    base64Decode(localBase64),
                    fit: BoxFit.contain,
                  ),
                )
              else
                FutureBuilder<Uint8List>(
                  future: _repo.entryPhoto(entryId),
                  builder: (_, snap) {
                    if (snap.connectionState != ConnectionState.done) {
                      return const SizedBox(
                        height: 180,
                        child: Center(child: CircularProgressIndicator()),
                      );
                    }
                    if (snap.hasError || snap.data == null || snap.data!.isEmpty) {
                      return Text(
                        snap.hasError
                            ? stocktakeError(snap.error!)
                            : 'Shelf photo is unavailable.',
                      );
                    }
                    return ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: Image.memory(snap.data!, fit: BoxFit.contain),
                    );
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _productManualWeight(
    Map<String, dynamic> session, [
    String? presetProductId,
  ]) async {
    String? productId =
        presetProductId ?? _products.firstOrNull?['id'] as String?;
    final weightCtrl = TextEditingController();
    final reasonCtrl = TextEditingController();
    String? dialogError;
    final result = await showDialog<(String, double, String)>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModal) => AlertDialog(
          title: const Text('Manual scale reading'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                DropdownButtonFormField<String>(
                  initialValue: productId,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Product'),
                  items: _products
                      .map(
                        (p) => DropdownMenuItem(
                          value: p['id'] as String,
                          child: Text(
                            p['name'] as String,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      )
                      .toList(),
                  onChanged: (v) => setModal(() => productId = v),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: weightCtrl,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(
                    labelText: 'Total bottle weight (g)',
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: reasonCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Reason for manual entry',
                  ),
                ),
                if (dialogError != null) InlineErrorBanner(message: dialogError!),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                final w = double.tryParse(weightCtrl.text.trim());
                if (productId == null ||
                    w == null ||
                    !w.isFinite ||
                    w < 0 ||
                    reasonCtrl.text.trim().isEmpty) {
                  setModal(
                    () => dialogError =
                        'Select a product, valid weight (g), and reason.',
                  );
                  return;
                }
                Navigator.pop(ctx, (productId!, w, reasonCtrl.text.trim()));
              },
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
    Future.delayed(const Duration(milliseconds: 400), () {
      weightCtrl.dispose();
      reasonCtrl.dispose();
    });
    if (result == null || !mounted) return;
    await _run(
      () => _repo.recordProductManualWeight(
        session['id'] as String,
        result.$1,
        result.$2,
        result.$3,
      ),
    );
  }

  Future<void> _manual(Map<String, dynamic> session, [String tag = '']) async {
    if (!_qrTracking) {
      await _productManualWeight(session);
      return;
    }
    final values = await _fields('Manual scale reading', [
      ('Bottle QR or RFID sticker', tag, false),
      ('Total bottle weight (g)', '', true),
      ('Reason for manual entry', '', false),
    ]);
    if (values == null || !mounted) return;
    final weight = double.tryParse(values[1]);
    if (weight == null || !weight.isFinite || weight < 0 || values[2].isEmpty) {
      setState(
        () => _error =
            'Enter a valid bottle weight in grams and explain why you entered it manually.',
      );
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
    final values = await _fields('Resolve missing or broken bottle', [
      ('Confirmed remaining quantity (ml)', '', true),
      ('Reason — missing does not mean empty', '', false),
    ]);
    if (values == null || !mounted) return;
    final qty = double.tryParse(values[0]);
    if (qty == null || !qty.isFinite || qty < 0 || values[1].isEmpty) {
      setState(
        () => _error =
            'Enter the confirmed quantity in ml and explain the exception.',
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
      if (mounted) {
        setState(
          () => _error =
              'Remove the last bottle and reconnect to sync all readings before finalising.',
        );
      }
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
                'This sets the trading cutoff. Keep bottles unchanged while counting.',
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: device,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Scale'),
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
    String? dialogError;
    final body = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => AlertDialog(
          title: const Text('Record movement or sales'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                DropdownButtonFormField<String>(
                  initialValue: kind,
                  decoration: const InputDecoration(labelText: 'Type'),
                  items: const [
                    'Sale',
                    'Refund',
                    'Inbound',
                    'Outbound',
                    'Waste',
                    'Comp',
                    'Breakage',
                  ].map((v) => DropdownMenuItem(value: v, child: Text(v))).toList(),
                  onChanged: (v) => set(() {
                    kind = v!;
                    bottle = null;
                    dialogError = null;
                  }),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: product,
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
                    dialogError = null;
                  }),
                ),
                if (_qrTracking && (kind == 'Inbound' || kind == 'Outbound')) ...[
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    initialValue: bottle,
                    isExpanded: true,
                    decoration: InputDecoration(
                      labelText: kind == 'Inbound'
                          ? 'Bottle (required)'
                          : 'Bottle (optional)',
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
                ],
                const SizedBox(height: 12),
                TextField(
                  controller: quantity,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(labelText: 'Quantity (ml)'),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: reason,
                  decoration: const InputDecoration(labelText: 'Reason'),
                ),
                ExpansionTile(
                  tilePadding: EdgeInsets.zero,
                  title: const Text('Custom reference (optional)'),
                  children: [
                    TextField(
                      controller: reference,
                      decoration: const InputDecoration(
                        labelText: 'Movement reference',
                      ),
                    ),
                  ],
                ),
                if (dialogError != null)
                  InlineErrorBanner(message: dialogError!),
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
                if (product == null) {
                  set(() => dialogError = 'Select a product.');
                  return;
                }
                if (_qrTracking && kind == 'Inbound' && bottle == null) {
                  set(
                    () => dialogError =
                        'Select the bottle for an inbound movement.',
                  );
                  return;
                }
                if (qty == null || !qty.isFinite || qty <= 0) {
                  set(() => dialogError = 'Enter a quantity greater than 0 ml.');
                  return;
                }
                if (reason.text.trim().isEmpty) {
                  set(() => dialogError = 'Enter a short reason.');
                  return;
                }
                Navigator.pop(c, {
                  'kind': kind,
                  'productId': product,
                  'bottleId': bottle,
                  'quantityMl': qty,
                  'reason': reason.text.trim(),
                  'reference': reference.text.trim().isEmpty
                      ? newStocktakeId()
                      : reference.text.trim(),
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
      ('reference,productId,quantity,servingMl', '', false),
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
    final bottles = _qrTracking
        ? (await _repo.bottles(
            _shift['venueId'] as String,
          )).where((b) => b['stockLocationId'] == _shift['locationId']).toList()
        : <Map<String, dynamic>>[];
    if (!mounted) return;
    if (shifts.isEmpty ||
        (_qrTracking ? bottles.isEmpty : _products.isEmpty)) {
      setState(
        () => _error = _qrTracking
            ? 'A transfer needs an active bottle here and an open shift in another stock area.'
            : 'A transfer needs a configured product and an active shift in another stock area.',
      );
      return;
    }
    String destination = shifts.first['id'] as String;
    String? bottle = _qrTracking ? bottles.first['id'] as String : null;
    String? productId = !_qrTracking ? _products.first['id'] as String : null;
    final qty = TextEditingController(),
        reason = TextEditingController(),
        reference = newStocktakeId();
    String? dialogError;
    final body = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => AlertDialog(
          title: Text(_qrTracking ? 'Transfer bottle' : 'Transfer stock'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                DropdownButtonFormField<String>(
                  initialValue: destination,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Destination'),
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
                const SizedBox(height: 12),
                if (_qrTracking)
                  DropdownButtonFormField<String>(
                    initialValue: bottle,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Bottle'),
                    items: bottles
                        .map(
                          (b) => DropdownMenuItem(
                            value: b['id'] as String,
                            child: Text(
                              '${b['productName'] ?? 'Bottle'} · ${b['rfidTag']}',
                            ),
                          ),
                        )
                        .toList(),
                    onChanged: (v) => set(() => bottle = v!),
                  )
                else
                  DropdownButtonFormField<String>(
                    initialValue: productId,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Product'),
                    items: _products
                        .map(
                          (p) => DropdownMenuItem(
                            value: p['id'] as String,
                            child: Text(
                              '${p['name']} · ${p['bottleVolumeMl']} ml',
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        )
                        .toList(),
                    onChanged: (v) => set(() => productId = v!),
                  ),
                const SizedBox(height: 12),
                TextField(
                  controller: qty,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(
                    labelText: 'Quantity transferred (ml)',
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: reason,
                  decoration: const InputDecoration(labelText: 'Reason'),
                ),
                if (dialogError != null)
                  InlineErrorBanner(message: dialogError!),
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
                if (ml == null || !ml.isFinite || ml <= 0) {
                  set(() => dialogError = 'Enter a quantity greater than 0 ml.');
                  return;
                }
                if (reason.text.trim().isEmpty) {
                  set(() => dialogError = 'Enter a short reason.');
                  return;
                }
                Navigator.pop(c, {
                  'destinationShiftId': destination,
                  'bottleId': bottle,
                  if (!_qrTracking) 'productId': productId,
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
          'Receive this bottle and link its sticker before continuing.',
        );
      }
      if (session['stage'] != 'Opening') {
        throw StateError(
          'Record an inbound movement for this new bottle from the menu, then refresh.',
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
        'Bottle tag',
        entries.where((e) => e['quantityMl'] == null).firstOrNull?['tag']
                as String? ??
            '',
        false,
      ),
      ('Weight (g)', '1100', true),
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

  Future<void> _cancelShift() async {
    final v = await _fields('Cancel shift', [('Reason', '', false)]);
    if (v != null && v[0].isNotEmpty && mounted) {
      await _run(
        () => _repo.command('shifts/${widget.shiftId}/cancel', v[0]),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = _session;
    final status = _data == null ? null : _shift['status'] as String;
    final station = session == null
        ? null
        : _stations.where((d) => d['id'] == session['deviceId']).firstOrNull;
    final bluetoothIdentifier = station?['bluetoothIdentifier'] as String?;
    final candidate = session == null ? null : object(session['candidate']);
    final candidateState = candidate?['state'] as String?;

    final menuItems = <PopupMenuEntry<String>>[];
    if (_data != null) {
      if (session != null &&
          bluetoothIdentifier == null &&
          ref.can('counts.override') &&
          candidateState == 'Idle') {
        menuItems.add(
          const PopupMenuItem(
            value: 'manual',
            child: Text('Manual scale reading'),
          ),
        );
      }
      if (status == 'Trading' && ref.can('stock.move')) {
        menuItems.add(
          const PopupMenuItem(
            value: 'transfer',
            child: Text('Transfer to another area'),
          ),
        );
      }
      if (['Trading', 'Closing'].contains(status) && ref.can('stock.adjust')) {
        menuItems.add(
          const PopupMenuItem(
            value: 'adjust',
            child: Text('Record movement or sales'),
          ),
        );
      }
      if (['Trading', 'Closing'].contains(status) && ref.can('sales.import')) {
        menuItems.add(
          const PopupMenuItem(
            value: 'import',
            child: Text('Import sales CSV'),
          ),
        );
      }
      if (kDebugMode &&
          _data!['simulatorAvailable'] == true &&
          session != null) {
        menuItems.add(
          const PopupMenuItem(
            value: 'sim_place',
            child: Text('Place simulated bottle'),
          ),
        );
        if (candidate?['placementId'] != null) {
          menuItems.add(
            const PopupMenuItem(
              value: 'sim_remove',
              child: Text('Remove simulated bottle'),
            ),
          );
        }
      }
      if (ref.can('counts.approve') &&
          !['Closed', 'Cancelled'].contains(status)) {
        menuItems.add(
          const PopupMenuItem(value: 'cancel', child: Text('Cancel shift')),
        );
      }
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(_data == null ? 'Count bottles' : _shift['name'] as String),
        actions: [
          const HelpIconButton(
            title: 'Counting help',
            points: _countingHelpPoints,
          ),
          IconButton(
            tooltip: 'Refresh',
            onPressed: _busy ? null : () => _load(setup: true),
            icon: const Icon(Icons.refresh),
          ),
          if (menuItems.isNotEmpty)
            PopupMenuButton<String>(
              tooltip: 'Shift actions',
              enabled: !_busy,
              onSelected: (action) {
                switch (action) {
                  case 'manual':
                    if (session != null) _manual(session);
                  case 'transfer':
                    _transfer();
                  case 'adjust':
                    _adjust();
                  case 'import':
                    _importSales();
                  case 'cancel':
                    _cancelShift();
                  case 'sim_place':
                    if (session != null) _simulate(session);
                  case 'sim_remove':
                    if (session != null && candidate?['placementId'] != null) {
                      _run(
                        () => _repo.command(
                          'sessions/${session['id']}/simulate',
                          {
                            'placementId': candidate!['placementId'],
                            'eventId': newStocktakeId(),
                            'tag': null,
                            'weightG': 0,
                            'measuredAt': DateTime.now()
                                .toUtc()
                                .toIso8601String(),
                            'removed': true,
                          },
                        ),
                      );
                    }
                }
              },
              itemBuilder: (_) => menuItems,
            ),
        ],
      ),
      body: _data == null
          ? (_error == null
                ? const Center(child: CircularProgressIndicator())
                : ErrorView(
                    message: _error!,
                    onRetry: () => _load(setup: true),
                  ))
          : RefreshIndicator(
              onRefresh: () => _load(setup: true),
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  if (session == null)
                    Text(
                      _shift['status'] as String,
                      style: Theme.of(context).textTheme.headlineSmall,
                    ),
                  if (_error != null) InlineErrorBanner(message: _error!),
                  if (_busy) const LinearProgressIndicator(),
                  if (_pendingAdjustment != null) ...[
                    const NoticeBanner(
                      message:
                          'A movement did not finish saving. Tap below to retry safely without duplicating.',
                    ),
                    FilledButton(
                      onPressed: _busy ? null : _retryAdjustment,
                      child: const Text('Retry pending movement'),
                    ),
                  ],
                  if (session != null) ..._countWidgets(session),
                  if (_shift['status'] == 'Trading') ...[
                    const SizedBox(height: 8),
                    const Text(
                      'Opening count complete. Record any movements during service, then start the closing count when service ends.',
                    ),
                    const SizedBox(height: 12),
                    FilledButton(
                      onPressed: _busy || !ref.can('counts.perform')
                          ? null
                          : _closing,
                      child: const Text('Stop service & start closing count'),
                    ),
                    if (ref.can('stock.adjust') || ref.can('stock.move')) ...[
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          if (ref.can('stock.adjust'))
                            OutlinedButton.icon(
                              onPressed: _busy ? null : _adjust,
                              icon: const Icon(Icons.swap_vert, size: 18),
                              label: const Text('Record movement'),
                            ),
                          if (ref.can('stock.move'))
                            OutlinedButton.icon(
                              onPressed: _busy ? null : _transfer,
                              icon: const Icon(Icons.compare_arrows, size: 18),
                              label: const Text('Transfer stock'),
                            ),
                        ],
                      ),
                    ],
                  ],
                  if (_data!['report'] != null) ...[
                    const SizedBox(height: 8),
                    const Text('Shift closed. Quantities are locked.'),
                    const SizedBox(height: 8),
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
                  ],
                  const SizedBox(height: 12),
                  ExpansionTile(
                    title: const Text('Movements and sales'),
                    children: objects(_data!['adjustments']).isEmpty
                        ? [
                            const Padding(
                              padding: EdgeInsets.all(12),
                              child: Text('No movements recorded.'),
                            ),
                          ]
                        : objects(_data!['adjustments'])
                              .map(
                                (a) => ListTile(
                                  title: Text(
                                    '${a['kind']} · ${a['quantityMl']} ml',
                                  ),
                                  subtitle: Text('${a['reason']}'),
                                  trailing: const Icon(
                                    Icons.chevron_right,
                                    size: 18,
                                  ),
                                  onTap: () => showDetailsDialog(
                                    context,
                                    title: '${a['kind']} · ${a['quantityMl']} ml',
                                    details: [
                                      ('Reason', '${a['reason']}'),
                                      ('Reference', '${a['reference']}'),
                                    ],
                                  ),
                                ),
                              )
                              .toList(),
                  ),
                  ExpansionTile(
                    title: const Text('Audit history'),
                    children: objects(_data!['audit']).isEmpty
                        ? [
                            const Padding(
                              padding: EdgeInsets.all(12),
                              child: Text('No audit entries yet.'),
                            ),
                          ]
                        : objects(_data!['audit'])
                              .map(
                                (a) => ListTile(
                                  title: Text(a['action'] as String),
                                  subtitle: Text('${a['detail']}'),
                                  onTap: () => showDetailsDialog(
                                    context,
                                    title: a['action'] as String,
                                    details: [
                                      ('Time', '${a['at']}'),
                                      ('Detail', '${a['detail']}'),
                                    ],
                                  ),
                                ),
                              )
                              .toList(),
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
    final counted = entries.where((e) => e['quantityMl'] != null).length;
    final allCounted = entries.every((e) => e['quantityMl'] != null);
    final station = _stations
        .where((d) => d['id'] == session['deviceId'])
        .firstOrNull;
    final bluetoothIdentifier = station?['bluetoothIdentifier'] as String?;
    return [
      const SizedBox(height: 8),
      Text(
        '${session['stage']} count · $counted / ${entries.length}',
        style: Theme.of(context).textTheme.titleLarge,
      ),
      const SizedBox(height: 8),
      if (ref.can('counts.perform')) ...[
        () {
          final sealedRows = entries
              .where(
                (e) =>
                    e['entryKind'] == 'SealedCount' && e['quantityMl'] != null,
              )
              .toList();
          final totalSealedBottles = sealedRows.fold<int>(
            0,
            (sum, e) => sum + ((e['sealedQuantity'] as num?)?.toInt() ?? 0),
          );
          final totalSealedMl = sealedRows.fold<double>(
            0,
            (sum, e) => sum + ((e['quantityMl'] as num?)?.toDouble() ?? 0),
          );
          return Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.inventory_2_outlined, size: 20),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Sealed bottles (no scale needed)',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    totalSealedBottles == 0
                        ? 'Count unopened back-bar or storeroom bottles anytime, even offline.'
                        : '$totalSealedBottles sealed ${totalSealedBottles == 1 ? 'bottle' : 'bottles'} counted · ${totalSealedMl.toStringAsFixed(0)} ml',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: FilledButton.icon(
                          onPressed: _busy || state != 'Idle'
                              ? null
                              : () => _scanSealedBarcode(session),
                          icon: const Icon(Icons.barcode_reader, size: 18),
                          label: const Text('Scan barcode'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: _busy || state != 'Idle'
                              ? null
                              : () => _recordSealed(session),
                          icon: const Icon(Icons.add_box_outlined, size: 18),
                          label: const Text('Count sealed'),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          );
        }(),
        const SizedBox(height: 8),
      ],
      if (bluetoothIdentifier == null && !_qrTracking && ref.can('counts.override'))
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Open bottle manual weight',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: _busy
                      ? null
                      : () => _productManualWeight(session),
                  icon: const Icon(Icons.edit_outlined),
                  label: const Text('Manual open weight'),
                ),
              ],
            ),
          ),
        ),
      if (bluetoothIdentifier == null && _qrTracking)
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  switch (state) {
                    'Idle' => 'Place bottle',
                    'ReadyToAccept' => 'Stable reading ready',
                    'AcceptedAwaitingRemoval' => 'Remove bottle',
                    _ => 'Hold bottle still',
                  },
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                if (candidate['productName'] != null) ...[
                  const SizedBox(height: 6),
                  Text(
                    candidate['productName'] as String,
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                ],
                if (candidate['quantityMl'] != null)
                  Text(
                    'Estimated remaining: ${(candidate['quantityMl'] as num).toStringAsFixed(1)} ml',
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                if (candidate['weightG'] != null)
                  Text(
                    '${(candidate['weightG'] as num).toStringAsFixed(1)} g',
                  ),
                if (candidate['issue'] != null)
                  InlineErrorBanner(message: candidate['issue'] as String),
                if (ref.can('counts.perform') && state == 'ReadyToAccept') ...[
                  const SizedBox(height: 12),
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
                ],
                if (state == 'UnknownTag' && candidate['tag'] != null) ...[
                  const SizedBox(height: 8),
                  OutlinedButton(
                    onPressed: _busy
                        ? null
                        : () => _registerCandidate(session, candidate),
                    child: const Text('Receive this bottle'),
                  ),
                ],
              ],
            ),
          ),
        ),
      if (bluetoothIdentifier != null && ref.can('counts.perform'))
        BluetoothCountPanel(
          key: ValueKey('${session['id']}-$_qrTracking'),
          session: session,
          identifier: bluetoothIdentifier,
          paused: _busy,
          qrTracking: _qrTracking,
          onRecordSealed: ([product]) => _recordSealed(session, product),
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
      const SizedBox(height: 8),
      ...entries.map((e) {
        final entryKind = (e['entryKind'] as String?) ?? 'WeighedBottle';
        final sealedQty = (e['sealedQuantity'] as num?)?.toInt();
        final unitSeq = (e['unitSequence'] as int?) ?? 1;
        final isMeasured = e['quantityMl'] != null;
        final hasPhoto = e['hasPhoto'] == true;
        final isPendingSync =
            e['source'] == 'SealedCountOffline' ||
            e['source'] == 'MobileBluetoothOffline';
        final expMl = (e['expectedQuantityMl'] as num?)?.toDouble();
        final expSealed = (e['expectedSealedQuantity'] as num?)?.toInt();
        final expOpen = (e['expectedOpenCount'] as num?)?.toInt();
        final expParts = <String>[
          if (expOpen != null && expOpen > 0) '$expOpen open',
          if (expSealed != null && expSealed > 0) '$expSealed sealed',
        ];
        final expHint = expMl != null
            ? 'Expected: ${expParts.isNotEmpty ? '${expParts.join(', ')} · ' : ''}${expMl.toStringAsFixed(0)} ml'
            : null;
        final subtitleText = entryKind == 'SealedCount' && isMeasured
            ? '${sealedQty ?? 0} sealed · ${(e['quantityMl'] as num).toStringAsFixed(0)} ml'
                  '${isPendingSync ? ' · Pending sync' : ''}'
                  '${hasPhoto ? ' · Photo attached' : ''}'
                  '${expHint != null ? '\n$expHint' : ''}'
            : _qrTracking
            ? '${!isMeasured ? (expHint ?? 'Not counted') : '${(e['quantityMl'] as num).toStringAsFixed(1)} ml'}${e['exceptionReason'] != null ? '\n${e['exceptionReason']}' : ''}'
            : !isMeasured
            ? '${expHint ?? 'Not counted yet'} — weigh, enter sealed, or mark finished'
            : entryKind == 'ConfirmedEmpty'
            ? 'Confirmed finished · 0 ml${expHint != null ? '\n$expHint' : ''}'
            : 'Open bottle #$unitSeq · ${(e['quantityMl'] as num).toStringAsFixed(1)} ml${isPendingSync ? ' · Pending sync' : ''}${expHint != null ? '\n$expHint' : ''}';
        final showQuickConfirm =
            !isMeasured &&
            expSealed != null &&
            expSealed > 0 &&
            ref.can('counts.perform') &&
            state == 'Idle';
        return Card(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ListTile(
                title: Text(e['productName'] as String),
                subtitle: Text(subtitleText),
                onTap: () {
                  if (entryKind == 'SealedCount' &&
                      ref.can('counts.perform') &&
                      state == 'Idle') {
                    _recordSealed(session, {'id': e['productId']});
                    return;
                  }
                  showDetailsDialog(
                    context,
                    title: e['productName'] as String,
                    details: [
                      if (_qrTracking && entryKind != 'SealedCount')
                        ('Bottle QR', '${e['tag']}'),
                      ('Count type', entryKind),
                      if (e['source'] != null && '${e['source']}'.isNotEmpty)
                        ('Source', '${e['source']}'),
                      if (hasPhoto) ('Shelf photo', 'Attached'),
                      if (e['exceptionReason'] != null)
                        ('Note', '${e['exceptionReason']}'),
                    ],
                  );
                },
                trailing: PopupMenuButton<String>(
                  enabled:
                      !_busy &&
                      state == 'Idle' &&
                      (_qrTracking
                          ? (ref.can('counts.override') ||
                                (entryKind == 'SealedCount' &&
                                    ref.can('counts.perform')))
                          : (ref.can('counts.perform') ||
                                ref.can('counts.override'))),
                  onSelected: (v) {
                    if (v == 'manual') {
                      if (_qrTracking) {
                        _manual(session, e['tag'] as String);
                      } else {
                        _productManualWeight(session, e['productId'] as String);
                      }
                    } else if (v == 'exception') {
                      _resolve(session, e);
                    } else if (v == 'sealed') {
                      _recordSealed(session, {'id': e['productId']});
                    } else if (v == 'photo') {
                      _viewEntryPhoto(e);
                    } else if (v == 'empty') {
                      _run(
                        () => _repo.confirmProductEmpty(
                          session['id'] as String,
                          e['productId'] as String,
                        ),
                      );
                    } else if (v == 'delete') {
                      _run(
                        () => _repo.deleteProductEntry(
                          session['id'] as String,
                          e['id'] as String,
                        ),
                      );
                    }
                  },
                  itemBuilder: (_) => _qrTracking && entryKind != 'SealedCount'
                      ? [
                          if (ref.can('counts.perform'))
                            const PopupMenuItem(
                              value: 'sealed',
                              child: Text('Set sealed count'),
                            ),
                          if (ref.can('counts.override'))
                            const PopupMenuItem(
                              value: 'manual',
                              child: Text('Manual scale reading'),
                            ),
                          if (ref.can('counts.override'))
                            const PopupMenuItem(
                              value: 'exception',
                              child: Text('Resolve exception'),
                            ),
                        ]
                      : [
                          if (ref.can('counts.perform'))
                            PopupMenuItem(
                              value: 'sealed',
                              child: Text(
                                entryKind == 'SealedCount' && isMeasured
                                    ? 'Edit sealed count / photo'
                                    : 'Set sealed count',
                              ),
                            ),
                          if (hasPhoto)
                            const PopupMenuItem(
                              value: 'photo',
                              child: Text('View shelf photo'),
                            ),
                          if (!_qrTracking &&
                              ref.can('counts.perform') &&
                              !isMeasured)
                            const PopupMenuItem(
                              value: 'empty',
                              child: Text('Mark finished (0 ml)'),
                            ),
                          if (!_qrTracking && ref.can('counts.override'))
                            const PopupMenuItem(
                              value: 'manual',
                              child: Text('Manual weight'),
                            ),
                          if (ref.can('counts.perform') && isMeasured)
                            const PopupMenuItem(
                              value: 'delete',
                              child: Text('Remove count entry'),
                            ),
                        ],
                ),
              ),
              if (showQuickConfirm || hasPhoto)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      if (showQuickConfirm)
                        FilledButton.tonalIcon(
                          onPressed: _busy
                              ? null
                              : () => _quickConfirmSealed(
                                    session,
                                    e,
                                    expSealed,
                                  ),
                          icon: const Icon(Icons.check, size: 16),
                          label: Text('Confirm $expSealed sealed'),
                        ),
                      if (showQuickConfirm)
                        OutlinedButton(
                          onPressed: _busy
                              ? null
                              : () => _recordSealed(session, {
                                    'id': e['productId'],
                                  }),
                          child: const Text('Adjust / add photo'),
                        ),
                      if (hasPhoto)
                        OutlinedButton.icon(
                          onPressed: _busy ? null : () => _viewEntryPhoto(e),
                          icon: const Icon(Icons.photo_outlined, size: 16),
                          label: const Text('View shelf photo'),
                        ),
                    ],
                  ),
                ),
            ],
          ),
        );
      }),
      const SizedBox(height: 12),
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
      if (entries.isEmpty &&
          session['stage'] == 'Opening' &&
          ref.can('counts.approve')) ...[
        const SizedBox(height: 12),
        const NoticeBanner(
          message:
              'Need to receive stock first or started this shift by mistake? Cancel this shift to unlock stock receiving.',
        ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: _busy ? null : _cancelShift,
          icon: const Icon(Icons.cancel_outlined),
          label: const Text('Cancel shift'),
        ),
      ],
    ];
  }
}
