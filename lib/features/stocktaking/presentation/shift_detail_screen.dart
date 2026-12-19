import 'dart:async';
import 'dart:convert';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../core/ui/ui.dart';
import '../../../core/widgets/error_view.dart';
import '../../../core/widgets/ux_helpers.dart';
import '../../auth/providers/permissions_provider.dart';
import '../../inventory/presentation/barcode_scanner_screen.dart';
import '../../scales/bluetooth_count_panel.dart';
import '../data/offline_count_sync.dart';
import '../data/sales_csv.dart';
import '../data/stocktake_repository.dart';
import '../providers/monitoring_provider.dart';
import '../domain/count_models.dart';
import 'count_review_screen.dart';
import 'sealed_count_sheet.dart';
import 'widgets/count_row.dart';

const _countingHelpPoints = [
  'Sealed bottles: tap the expected number on the row, or Different to change it. No scale needed.',
  'Open bottles: scan, stand the bottle on the scale, wait for the buzz, then tap Accept and next.',
  'Finished products: tap None left.',
  'Tap a row for more: shelf photo, a reading by hand, or removing a count.',
  'Every reading is saved on this phone straight away, even with no signal.',
];

enum _CountFilter { toCount, counted, check }

class ShiftDetailScreen extends ConsumerStatefulWidget {
  const ShiftDetailScreen({super.key, required this.shiftId, this.weighRequest});
  final String shiftId;

  /// Lets tests and the design gallery ask the scale dock to weigh a
  /// product, as the Weigh button on a count row does.
  @visibleForTesting
  final ValueNotifier<String?>? weighRequest;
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
  _CountFilter _filter = _CountFilter.toCount;
  final _ownWeighRequest = ValueNotifier<String?>(null);
  ValueNotifier<String?> get _weighRequest =>
      widget.weighRequest ?? _ownWeighRequest;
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
    _ownWeighRequest.dispose();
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
            unawaited(PmHaptics.stable());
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

  Future<bool> _finalise(Map<String, dynamic> session) async {
    final sync = ref.read(offlineCountSyncProvider);
    await sync.sync();
    if (await sync.hasUnsettled(session['id'] as String)) {
      if (mounted) {
        setState(
          () => _error =
              'Lift the last bottle off and reconnect so every reading uploads before finalising.',
        );
      }
      return false;
    }

    final entries = objects(session['entries']);
    final manual = entries.where((e) => e['source'] == 'Manual').length;
    final exceptions = entries.where((e) => e['source'] == 'Exception').length;
    if (!await _confirm(
      'Finalise the ${StatusWords.stage(session['stage'] as String?).toLowerCase()}?',
      '${entries.length} ${entries.length == 1 ? 'line' : 'lines'} counted'
          '${manual > 0 ? ', $manual entered by hand' : ''}'
          '${exceptions > 0 ? ', $exceptions explained' : ''}. '
          'Finalised readings are locked.',
    )) {
      return false;
    }
    if (!mounted) return false;
    return _run(() => _repo.command('sessions/${session['id']}/finalise'));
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
    final detail = _data == null ? null : ShiftDetail.fromJson(_data!);
    final sessionMap = _session;
    final session = sessionMap == null ? null : CountSession.fromJson(sessionMap);
    final status = detail?.status;
    final station = session == null
        ? null
        : _stations.where((d) => d['id'] == session.deviceId).firstOrNull;
    final bluetoothIdentifier = station?['bluetoothIdentifier'] as String?;
    final candidate = session?.candidate;
    final idle = candidate?.isIdle ?? true;

    final menuItems = <PopupMenuEntry<String>>[];
    if (detail != null) {
      if (session != null &&
          bluetoothIdentifier == null &&
          ref.can('counts.override') &&
          idle) {
        menuItems.add(const PopupMenuItem(
            value: 'manual', child: Text('Enter a reading by hand')));
      }
      if (status == 'Trading' && ref.can('stock.move')) {
        menuItems.add(const PopupMenuItem(
            value: 'transfer', child: Text('Transfer to another area')));
      }
      if (['Trading', 'Closing'].contains(status) && ref.can('stock.adjust')) {
        menuItems.add(const PopupMenuItem(
            value: 'adjust', child: Text('Record movement or sales')));
      }
      if (['Trading', 'Closing'].contains(status) && ref.can('sales.import')) {
        menuItems.add(const PopupMenuItem(
            value: 'import', child: Text('Import sales CSV')));
      }
      if (kDebugMode && _data!['simulatorAvailable'] == true && session != null) {
        menuItems.add(const PopupMenuItem(
            value: 'sim_place', child: Text('Place simulated bottle')));
        if (candidate?.placementId != null) {
          menuItems.add(const PopupMenuItem(
              value: 'sim_remove', child: Text('Remove simulated bottle')));
        }
      }
      if (ref.can('counts.approve') && !(detail.isEnded)) {
        menuItems.add(
            const PopupMenuItem(value: 'cancel', child: Text('Cancel shift')));
      }
    }

    final title = session != null
        ? StatusWords.stage(session.stage)
        : (detail?.name ?? 'Count bottles');

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          tooltip: 'Close',
          icon: const Icon(Icons.close),
          onPressed: () => Navigator.of(context).maybePop(),
        ),
        title: Text(title),
        actions: [
          const HelpIconButton(
            title: 'Counting help',
            points: _countingHelpPoints,
          ),
          if (menuItems.isNotEmpty)
            PopupMenuButton<String>(
              tooltip: 'Shift actions',
              enabled: !_busy,
              onSelected: (action) {
                switch (action) {
                  case 'manual':
                    if (sessionMap != null) _manual(sessionMap);
                  case 'transfer':
                    _transfer();
                  case 'adjust':
                    _adjust();
                  case 'import':
                    _importSales();
                  case 'cancel':
                    _cancelShift();
                  case 'sim_place':
                    if (sessionMap != null) _simulate(sessionMap);
                  case 'sim_remove':
                    if (session != null && candidate?.placementId != null) {
                      _run(
                        () => _repo.command(
                          'sessions/${session.id}/simulate',
                          {
                            'placementId': candidate!.placementId,
                            'eventId': newStocktakeId(),
                            'tag': null,
                            'weightG': 0,
                            'measuredAt':
                                DateTime.now().toUtc().toIso8601String(),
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
      body: detail == null
          ? (_error == null
              ? const Center(child: CircularProgressIndicator())
              : ErrorView(
                  message: _error!,
                  onRetry: () => _load(setup: true),
                ))
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (session != null) _countHeader(detail, session),
                if (_busy) const LinearProgressIndicator(minHeight: 2),
                Expanded(
                  child: RefreshIndicator(
                    onRefresh: () => _load(setup: true),
                    child: ListView(
                      padding: const EdgeInsets.fromLTRB(
                          PmSpace.s4, PmSpace.s2, PmSpace.s4, PmSpace.s6),
                      children: [
                        if (_error != null) InlineErrorBanner(message: _error!),
                        if (_pendingAdjustment != null) ...[
                          const PmBanner(
                            tone: PmTone.attention,
                            title: 'A movement did not finish saving',
                            message:
                                'Nothing was lost. Retry and it will not be recorded twice.',
                          ),
                          OutlinedButton(
                            onPressed: _busy ? null : _retryAdjustment,
                            child: const Text('Retry pending movement'),
                          ),
                          const SizedBox(height: PmSpace.s3),
                        ],
                        if (session != null)
                          ..._countList(session, sessionMap!)
                        else if (detail.isTrading)
                          ..._tradingInfo(detail)
                        else if (detail.report != null)
                          ..._report(detail.report!)
                        else
                          PmBanner(
                            tone: StatusWords.shift(status).tone == PmTone.neutral
                                ? PmTone.neutral
                                : PmTone.info,
                            title: StatusWords.shift(status).label,
                          ),
                        const SizedBox(height: PmSpace.s4),
                        _history(detail),
                      ],
                    ),
                  ),
                ),
              ],
            ),
      bottomNavigationBar: detail == null
          ? null
          : _dock(detail, session, sessionMap, bluetoothIdentifier),
    );
  }

  Widget _countHeader(ShiftDetail detail, CountSession session) {
    final entries = session.entries;
    final counted = entries.where((e) => e.isCounted).length;
    final check = entries.where((e) => e.needsCheck).length;
    return Padding(
      padding: const EdgeInsets.only(top: PmSpace.s1, bottom: PmSpace.s2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: PmSpace.s4),
            child: PmProgressHeader(
              done: counted,
              total: entries.length,
              label: [
                'counted',
                if (detail.areaName != null) detail.areaName!,
                if (entries.any((e) => e.isOnPhone))
                  '${entries.where((e) => e.isOnPhone).length} on phone',
              ].join(' · '),
            ),
          ),
          const SizedBox(height: PmSpace.s2),
          PmFilterBar<_CountFilter>(
            value: _filter,
            onChanged: (f) => setState(() => _filter = f),
            options: [
              PmFilterOption(_CountFilter.toCount, 'To count',
                  count: entries.length - counted),
              PmFilterOption(_CountFilter.counted, 'Counted', count: counted),
              PmFilterOption(_CountFilter.check, 'Check',
                  count: check, alert: true),
            ],
          ),
        ],
      ),
    );
  }

  String? _imageFor(String productId) =>
      _products.where((p) => p['id'] == productId).firstOrNull?['imageUrl']
          as String?;

  List<Widget> _countList(CountSession session, Map<String, dynamic> raw) {
    final entries = session.entries;
    final idle = session.candidate.isIdle;
    final perform = ref.can('counts.perform');
    final override = ref.can('counts.override');
    final canAct = perform && idle && !_busy;
    final shown = switch (_filter) {
      _CountFilter.toCount => entries.where((e) => !e.isCounted).toList(),
      _CountFilter.counted => entries.where((e) => e.isCounted).toList(),
      _CountFilter.check => entries.where((e) => e.needsCheck).toList(),
    };
    final allCounted = session.allCounted;
    final canApprove = ref.can('counts.approve');
    final unsettledCandidate = !idle;
    String? finaliseReason;
    if (entries.isEmpty) {
      finaliseReason = 'Nothing has been counted yet.';
    } else if (!allCounted) {
      final left = entries.length - session.countedCount;
      finaliseReason = '$left ${left == 1 ? 'line' : 'lines'} still to count.';
    } else if (unsettledCandidate) {
      finaliseReason = 'Lift the bottle off the scale first.';
    } else if (!canApprove) {
      finaliseReason = 'Everything is counted. Ask a manager to finalise.';
    }

    return [
      if (shown.isEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: PmSpace.s6),
          child: Text(
            switch (_filter) {
              _CountFilter.toCount => entries.isEmpty
                  ? 'Nothing to count in this area yet. Scan a bottle or count sealed stock to start.'
                  : 'All counted.',
              _CountFilter.counted => 'Nothing counted yet.',
              _CountFilter.check => 'Nothing to check. Counted lines match what was expected.',
            },
            textAlign: TextAlign.center,
            style: PmText.body.copyWith(color: context.pm.inkMuted),
          ),
        )
      else
        PmListGroup(children: [
          for (final e in shown)
            CountRow(
              key: ValueKey('count-${e.id}'),
              entry: e,
              imageUrl: _imageFor(e.productId),
              onConfirmSealed: canAct && (e.expectedSealed ?? 0) > 0
                  ? () => _quickConfirmSealed(raw, e.raw, e.expectedSealed!)
                  : null,
              onDifferent: canAct && (e.expectedSealed ?? 0) > 0
                  ? () => _recordSealed(raw, {'id': e.productId})
                  : null,
              onWeigh: canAct &&
                      !_qrTracking &&
                      (e.expectedOpen ?? 0) > 0 &&
                      _hasBluetoothScale(session)
                  ? () => _weighRequest.value = e.productId
                  : null,
              onNoneLeft: canAct &&
                      !_qrTracking &&
                      (e.expectedSealed ?? 0) == 0
                  ? () => _run(() =>
                      _repo.confirmProductEmpty(session.id, e.productId))
                  : null,
              onOpen: () => _entryActions(session, raw, e,
                  perform: perform, override: override, idle: idle),
            ),
        ]),
      const SizedBox(height: PmSpace.s4),
      if (allCounted && entries.isNotEmpty)
        const PmBanner(
          tone: PmTone.success,
          title: 'Everything is counted',
          message: 'Review the differences, then finalise.',
        ),
      if (finaliseReason != null && allCounted)
        Padding(
          padding: const EdgeInsets.only(bottom: PmSpace.s2),
          child: Text(finaliseReason,
              textAlign: TextAlign.center,
              style: PmText.bodySm.copyWith(color: context.pm.inkMuted)),
        ),
      FilledButton(
        onPressed: finaliseReason == null && !_busy
            ? () => _openReview(session, raw)
            : null,
        child: const Text('Review and finalise'),
      ),
      if (finaliseReason != null && !allCounted)
        Padding(
          padding: const EdgeInsets.only(top: PmSpace.s2),
          child: Text(finaliseReason,
              textAlign: TextAlign.center,
              style: PmText.bodySm.copyWith(color: context.pm.inkMuted)),
        ),
      if (entries.isEmpty &&
          session.stage == 'Opening' &&
          ref.can('counts.approve')) ...[
        const SizedBox(height: PmSpace.s4),
        const NoticeBanner(
          message:
              'Need to receive stock first, or started this shift by mistake? Cancel the shift to unlock receiving.',
        ),
        OutlinedButton.icon(
          onPressed: _busy ? null : _cancelShift,
          icon: const Icon(Icons.cancel_outlined),
          label: const Text('Cancel shift'),
        ),
      ],
    ];
  }

  bool _hasBluetoothScale(CountSession session) =>
      _stations
          .where((d) => d['id'] == session.deviceId)
          .firstOrNull?['bluetoothIdentifier'] !=
      null;

  Future<void> _openReview(CountSession session, Map<String, dynamic> raw) async {
    final result = await Navigator.of(context).push<Object?>(
      MaterialPageRoute(
        builder: (_) => CountReviewScreen(
          session: session,
          areaName: ShiftDetail.fromJson(_data!).areaName,
          canFinalise: ref.can('counts.approve'),
          cannotFinaliseReason: 'Ask a manager to finalise this count.',
          onFinalise: () => _finalise(raw),
        ),
      ),
    );
    if (!mounted || result is! String) return;
    final entry = session.entries.where((e) => e.id == result).firstOrNull;
    if (entry != null) {
      await _entryActions(session, raw, entry,
          perform: ref.can('counts.perform'),
          override: ref.can('counts.override'),
          idle: session.candidate.isIdle);
    }
  }

  Future<void> _entryActions(
    CountSession session,
    Map<String, dynamic> raw,
    CountEntry e, {
    required bool perform,
    required bool override,
    required bool idle,
  }) async {
    final can = !_busy && idle;
    final qrBottle = _qrTracking && e.kind != CountEntryKind.sealedCount;
    final actions = <(String, IconData, String)>[
      if (can && perform)
        (
          'sealed',
          Icons.inventory_2_outlined,
          e.kind == CountEntryKind.sealedCount && e.isCounted
              ? 'Change sealed count or photo'
              : 'Count sealed bottles'
        ),
      if (can && !qrBottle && !_qrTracking && perform && !e.isCounted)
        ('empty', Icons.block, 'None left (0 ml)'),
      if (can && override)
        ('manual', Icons.edit_outlined, 'Enter a reading by hand'),
      if (can && qrBottle && override)
        ('exception', Icons.report_outlined, 'Missing or broken bottle'),
      if (e.hasPhoto) ('photo', Icons.photo_outlined, 'View shelf photo'),
      if (can && !qrBottle && perform && e.isCounted)
        ('delete', Icons.delete_outline, 'Remove this count'),
      ('details', Icons.info_outline, 'Details'),
    ];
    final choice = await showModalBottomSheet<String>(
      context: context,
      builder: (sheet) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                  PmSpace.s5, 0, PmSpace.s5, PmSpace.s2),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(e.productName, style: PmText.title),
                  Text(e.result,
                      style: PmText.bodySm
                          .copyWith(color: sheet.pm.inkMuted)),
                ],
              ),
            ),
            for (final a in actions)
              ListTile(
                leading: Icon(a.$2),
                title: Text(a.$3),
                onTap: () => Navigator.pop(sheet, a.$1),
              ),
            const SizedBox(height: PmSpace.s2),
          ],
        ),
      ),
    );
    if (choice == null || !mounted) return;
    switch (choice) {
      case 'sealed':
        await _recordSealed(raw, {'id': e.productId});
      case 'empty':
        await _run(() => _repo.confirmProductEmpty(session.id, e.productId));
      case 'manual':
        if (_qrTracking) {
          await _manual(raw, e.tag ?? '');
        } else {
          await _productManualWeight(raw, e.productId);
        }
      case 'exception':
        await _resolve(raw, e.raw);
      case 'photo':
        await _viewEntryPhoto(e.raw);
      case 'delete':
        await _run(() => _repo.deleteProductEntry(session.id, e.id));
      case 'details':
        if (!mounted) return;
        await showDetailsDialog(
          context,
          title: e.productName,
          details: [
            ('Counted', e.result),
            if (e.expectation != null) ('Expected', e.expectation!),
            if (e.differenceLabel != null) ('Difference', e.differenceLabel!),
            if (_qrTracking && e.tag != null) ('Bottle QR', e.tag!),
            if (e.source != null && e.source!.isNotEmpty)
              ('Recorded by', StatusWords.sentence(e.source!)),
            if (e.isOnPhone) ('Upload', 'Saved on this phone'),
            if (e.note != null) ('Note', e.note!),
          ],
        );
    }
  }

  List<Widget> _tradingInfo(ShiftDetail detail) => [
        PmHero(
          overline: 'In service',
          title: detail.name,
          subtitle: 'Opening count done',
          footer: const Text(
              'Record any movements during service. Start the closing count when service ends.'),
        ),
      ];

  List<Widget> _report(List<ShiftReportRow> rows) {
    final c = context.pm;
    final differ = rows.where((r) => r.differs).toList()
      ..sort((a, b) => b.varianceMl.abs().compareTo(a.varianceMl.abs()));
    final match = rows.where((r) => !r.differs).toList();
    final total = rows.fold<double>(0, (s, r) => s + r.varianceMl);
    return [
      PmHero(
        overline: 'Shift closed',
        stats: [
          PmHeroStat('${rows.length}', 'products'),
          PmHeroStat('${match.length}', 'match'),
          PmHeroStat(PmFormat.signedMl(total), 'difference',
              highlight: differ.isNotEmpty),
        ],
        footer: const Text('Quantities are locked.'),
      ),
      const SizedBox(height: PmSpace.s4),
      if (differ.isNotEmpty) ...[
        const PmSectionHeader('Differences'),
        PmListGroup(children: [
          for (final r in differ)
            PmListRow(
              title: r.productName,
              subtitle:
                  'Counted ${PmFormat.ml(r.physicalMl)} · sold ${PmFormat.ml(r.salesMl)}'
                  '${r.nonSaleMl != 0 ? ' · other ${PmFormat.ml(r.nonSaleMl)}' : ''}',
              trailing: PmStatusChip(
                label: PmFormat.signedMl(r.varianceMl),
                tone: r.varianceMl < 0 ? PmTone.danger : PmTone.attention,
                icon: Icons.error_outline,
              ),
            ),
        ]),
        const SizedBox(height: PmSpace.s3),
      ],
      if (match.isNotEmpty)
        PmListGroup(children: [
          PmListRow(
            title:
                '${match.length} ${match.length == 1 ? 'product matches' : 'products match'}',
            leading: Container(
              width: 28,
              height: 28,
              decoration:
                  BoxDecoration(color: c.success, shape: BoxShape.circle),
              child: Icon(Icons.check, size: 18, color: c.onSuccess),
            ),
          ),
        ]),
    ];
  }

  Widget _history(ShiftDetail detail) {
    final adjustments = detail.adjustments;
    final audit = detail.audit;
    return PmCard(
      padding: EdgeInsets.zero,
      child: Column(children: [
        ExpansionTile(
          title: const Text('Movements and sales'),
          children: adjustments.isEmpty
              ? [
                  const Padding(
                    padding: EdgeInsets.all(PmSpace.s3),
                    child: Text('No movements recorded.'),
                  ),
                ]
              : adjustments
                  .map(
                    (a) => ListTile(
                      title: Text(
                          '${StatusWords.sentence('${a['kind']}')} · ${PmFormat.ml((a['quantityMl'] as num?) ?? 0)}'),
                      subtitle: Text('${a['reason']}'),
                      trailing: const Icon(Icons.chevron_right, size: 18),
                      onTap: () => showDetailsDialog(
                        context,
                        title:
                            '${StatusWords.sentence('${a['kind']}')} · ${PmFormat.ml((a['quantityMl'] as num?) ?? 0)}',
                        details: [
                          ('Reason', '${a['reason']}'),
                          ('Reference', '${a['reference']}'),
                        ],
                      ),
                    ),
                  )
                  .toList(),
        ),
        const Divider(height: 1),
        ExpansionTile(
          title: const Text('Audit history'),
          children: audit.isEmpty
              ? [
                  const Padding(
                    padding: EdgeInsets.all(PmSpace.s3),
                    child: Text('No audit entries yet.'),
                  ),
                ]
              : audit
                  .map(
                    (a) => ListTile(
                      title: Text('${a['action']}'),
                      subtitle: Text('${a['detail']}'),
                      onTap: () => showDetailsDialog(
                        context,
                        title: '${a['action']}',
                        details: [
                          ('Time', '${a['at']}'),
                          ('Detail', '${a['detail']}'),
                        ],
                      ),
                    ),
                  )
                  .toList(),
        ),
      ]),
    );
  }

  /// The bottom of the screen: the one next action, pinned.
  Widget? _dock(
    ShiftDetail detail,
    CountSession? session,
    Map<String, dynamic>? sessionMap,
    String? bluetoothIdentifier,
  ) {
    if (session != null && sessionMap != null) {
      if (bluetoothIdentifier != null && ref.can('counts.perform')) {
        return BluetoothCountPanel(
          key: ValueKey('${session.id}-$_qrTracking'),
          session: sessionMap,
          identifier: bluetoothIdentifier,
          paused: _busy,
          qrTracking: _qrTracking,
          productRequest: _weighRequest,
          onRecordSealed: ([product]) => _recordSealed(sessionMap, product),
          onRefresh: () async {
            if (_data != null) {
              final data =
                  await ref.read(offlineCountSyncProvider).overlay(_data!);
              if (mounted) setState(() => _data = data);
            }
            unawaited(_load());
          },
        );
      }
      if (bluetoothIdentifier == null && _qrTracking) {
        return _stationDock(session, sessionMap);
      }
      if (ref.can('counts.perform')) {
        final idle = session.candidate.isIdle;
        return PmActionBar(children: [
          FilledButton.icon(
            style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(PmSize.controlLg)),
            onPressed:
                _busy || !idle ? null : () => _scanSealedBarcode(sessionMap),
            icon: const Icon(Icons.barcode_reader),
            label: const Text('Scan sealed bottle'),
          ),
          const SizedBox(height: PmSpace.s2),
          Row(children: [
            Expanded(
              child: OutlinedButton(
                onPressed:
                    _busy || !idle ? null : () => _recordSealed(sessionMap),
                child: const Text('Count sealed'),
              ),
            ),
            if (!_qrTracking && ref.can('counts.override')) ...[
              const SizedBox(width: PmSpace.s2),
              Expanded(
                child: OutlinedButton(
                  onPressed: _busy
                      ? null
                      : () => _productManualWeight(sessionMap),
                  child: const Text('Weight by hand'),
                ),
              ),
            ],
          ]),
        ]);
      }
      return null;
    }
    if (detail.isTrading) {
      final canMove = ref.can('stock.move');
      final canAdjust = ref.can('stock.adjust');
      return PmActionBar(children: [
        FilledButton(
          style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(PmSize.controlLg)),
          onPressed: _busy || !ref.can('counts.perform') ? null : _closing,
          child: const Text('Start closing count'),
        ),
        if (canAdjust || canMove) ...[
          const SizedBox(height: PmSpace.s2),
          Row(children: [
            if (canAdjust)
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _busy ? null : _adjust,
                  icon: const Icon(Icons.swap_vert, size: 18),
                  label: const Text('Record movement'),
                ),
              ),
            if (canAdjust && canMove) const SizedBox(width: PmSpace.s2),
            if (canMove)
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _busy ? null : _transfer,
                  icon: const Icon(Icons.compare_arrows, size: 18),
                  label: const Text('Transfer stock'),
                ),
              ),
          ]),
        ],
      ]);
    }
    return null;
  }

  /// Coaster or station placements (QR tracking without a phone scale).
  Widget _stationDock(CountSession session, Map<String, dynamic> sessionMap) {
    final pm = context.pm;
    final cand = session.candidate;
    final perform = ref.can('counts.perform');
    final (PmDockState state, String strip) = switch (cand.state) {
      'Idle' => (PmDockState.clear, 'Ready'),
      'ReadyToAccept' => (PmDockState.stable, 'Stable'),
      'AcceptedAwaitingRemoval' => (PmDockState.saved, 'Saved'),
      'UnknownTag' => (PmDockState.notClear, 'Unknown bottle'),
      _ => (PmDockState.settling, 'Hold still'),
    };
    final ml = cand.quantityMl;
    return PmScaleDock(
      state: state,
      stripLabel: strip,
      stripTrailing:
          cand.weightG == null ? null : PmFormat.grams(cand.weightG!),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (cand.state == 'Idle')
            const PmDockStep('Place a bottle',
                hint: 'Stand it on the coaster. The sticker is read for you.')
          else if (cand.state == 'AcceptedAwaitingRemoval')
            PmDockStep('Lift the bottle off',
                hint: cand.productName == null
                    ? null
                    : '${cand.productName} is counted.')
          else ...[
            if (cand.productName != null)
              Text(cand.productName!,
                  style: PmText.subtitle.copyWith(color: pm.onInverse)),
            if (ml != null)
              Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Text(PmFormat.count(ml),
                      style: PmText.metric2xl.copyWith(
                          color: state == PmDockState.stable
                              ? pm.onInverse
                              : pm.onInverseMuted)),
                  const SizedBox(width: PmSpace.s1),
                  Text('ml',
                      style:
                          PmText.metricMd.copyWith(color: pm.onInverseMuted)),
                ],
              ),
          ],
          if (cand.issue != null) InlineErrorBanner(message: cand.issue!),
          if (perform && cand.state == 'ReadyToAccept') ...[
            const SizedBox(height: PmSpace.s3),
            FilledButton.icon(
              style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(PmSize.controlLg)),
              onPressed: _busy
                  ? null
                  : () => _run(
                        () => _repo.command(
                          'sessions/${session.id}/accept',
                          {'placementId': cand.placementId},
                        ),
                      ),
              icon: const Icon(Icons.check),
              label: const Text('Accept and next'),
            ),
          ],
          if (cand.state == 'UnknownTag' && cand.tag != null) ...[
            const SizedBox(height: PmSpace.s3),
            OutlinedButton(
              onPressed: _busy
                  ? null
                  : () => _registerCandidate(sessionMap, cand.raw),
              child: const Text('Receive this bottle'),
            ),
          ],
        ],
      ),
    );
  }
}
