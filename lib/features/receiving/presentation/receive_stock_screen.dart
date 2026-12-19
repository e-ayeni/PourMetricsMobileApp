import 'package:flutter/material.dart';
import '../../../core/ui/ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/widgets/ux_helpers.dart';
import '../../catalogue/presentation/catalogue_image.dart';
import '../../catalogue/presentation/catalogue_screen.dart';
import '../../inventory/presentation/barcode_scanner_screen.dart';
import '../../inventory/providers/inventory_provider.dart';
import '../../stocktaking/data/stocktake_repository.dart';
import '../../stocktaking/providers/monitoring_provider.dart';
import '../data/receiving_repository.dart';

const _receivingHelpPointsQr = [
  'Receive sealed, full bottles only.',
  'Select a manager-approved delivery, or leave unplanned stock to request manager approval.',
  'Scan the bottle barcode to confirm the product and size, then attach and scan one unused PourMetrics QR sticker per bottle.',
  'Use the menu in the top right if the barcode is unreadable or you want to browse the liquor library.',
];

const _receivingHelpPointsBarcode = [
  'Receive sealed, full bottles only.',
  'Select a manager-approved delivery, or leave unplanned stock to request manager approval.',
  'Scan one bottle’s manufacturer barcode from a case, then use +1, +6, or +12 to set the quantity received.',
  'Use the menu in the top right if the barcode is unreadable or you want to browse the liquor library.',
];

final receivingScannerProvider =
    Provider<Future<String?> Function(BuildContext, bool)>(
  (ref) => (context, qr) => Navigator.of(context).push<String>(
        MaterialPageRoute(
          builder: (_) => BarcodeScannerScreen(
            qrOnly: qr,
            title: qr ? 'Scan bottle QR' : 'Scan bottle barcode',
          ),
        ),
      ),
);

class ReceiveStockScreen extends ConsumerStatefulWidget {
  const ReceiveStockScreen({super.key});
  @override
  ConsumerState<ReceiveStockScreen> createState() => _ReceiveStockState();
}

class _ReceiveStockState extends ConsumerState<ReceiveStockScreen> {
  final _reference = TextEditingController();
  List<Map<String, dynamic>> _locations = [], _lines = [];
  Map<String, dynamic>? _product, _pending, _receipt;
  List<Map<String, dynamic>> _deliveries = [];
  String? _delivery;
  String? _venue, _venueName, _user, _location, _barcode, _manualReason, _error;
  bool _loading = true,
      _busy = false,
      _allowed = false,
      _qrTracking = true,
      _isAdmin = false;
  int _quantity = 1;
  ReceivingRepository get _repo => ref.read(receivingRepositoryProvider);

  int get _totalBottles =>
      _lines.fold(0, (sum, l) => sum + ((l['quantity'] as int?) ?? 1));

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _reference.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final access = await ref.read(monitoringAccessProvider.future);
      final userId = await _repo.currentUserId();
      final venue = access?.venueId;
      if (venue == null) throw StateError('Select a venue in Shifts first.');
      final permission = await _repo.access(venue);
      final locations = permission['canReceive'] == true
          ? await _repo.locations(venue)
          : <Map<String, dynamic>>[];
      final deliveries = permission['canReceive'] == true
          ? await _repo.deliveries(venue)
          : <Map<String, dynamic>>[];
      final pending = await _repo.pending(userId, venue);
      if (!mounted) return;
      setState(() {
        _venue = venue;
        _user = userId;
        _allowed = permission['canReceive'] == true;
        _isAdmin = permission['canDelegateManagement'] == true;
        _qrTracking = permission.containsKey('qrTracking')
            ? permission['qrTracking'] == true
            : (access?.qrTracking ?? false);
        _venueName = access!.venues
            .where((v) => v['id'] == venue)
            .firstOrNull?['name'] as String?;
        _deliveries = deliveries;
        _delivery = pending?['deliveryId'] as String?;
        _locations = locations;
        _location = locations.firstOrNull?['id'] as String?;
        _pending = pending;
        if (pending != null) _reference.text = pending['reference'] as String;
      });
    } catch (e) {
      if (mounted) {
        setState(
          () => _error =
              e is StateError ? e.message.toString() : receivingError(e),
        );
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _fail(String message) {
    setState(() => _error = message);
    showPmSnack(context, message, tone: PmTone.danger);
  }

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
    } catch (e) {
      if (mounted) _fail(receivingError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<String?> _scan({bool qr = false}) =>
      ref.read(receivingScannerProvider)(context, qr);

  Future<void> _chooseProduct({bool manual = false}) async {
    final barcode = manual ? null : await _scan();
    if (!manual && barcode == null || !mounted) return;
    await _run(() async {
      var matches = manual
          ? <Map<String, dynamic>>[]
          : await _repo.products(_venue!, barcode: barcode);
      var unknown = matches.isEmpty;
      if (unknown && !manual) {
        if (!mounted) return;
        setState(() => _busy = false);
        final selected = await Navigator.of(context).push<Map<String, dynamic>>(
          MaterialPageRoute(
            builder: (_) => CatalogueScreen(
              initialBarcode: barcode,
              selectForReceiving: true,
            ),
          ),
        );
        if (selected == null || !mounted) return;
        final resolved = await _repo.products(_venue!, barcode: barcode);
        unknown = resolved.isEmpty;
        matches = unknown
            ? (await _repo.products(
                _venue!,
                search: selected['name'] as String,
              ))
                .where((p) => p['id'] == selected['businessProductId'])
                .toList()
            : resolved;
      } else if (unknown) {
        matches = await _repo.products(_venue!);
      }
      if (!mounted) return;
      setState(() => _busy = false);
      final selection = await showDialog<Map<String, dynamic>>(
        context: context,
        builder: (_) => _ProductPicker(
          products: matches,
          unknown: unknown,
          barcode: barcode,
          search: (text) => _repo.products(_venue!, search: text),
        ),
      );
      if (selection == null || !mounted) return;
      setState(() {
        _product = object(selection['product']);
        _barcode = barcode;
        _manualReason = selection['reason'] as String?;
      });
    });
  }

  Future<void> _browseShared() async {
    final selected = await Navigator.of(context).push<Map<String, dynamic>>(
      MaterialPageRoute(
        builder: (_) => const CatalogueScreen(selectForReceiving: true),
      ),
    );
    if (selected == null || !mounted) return;
    await _run(() async {
      final matches = (await _repo.products(
        _venue!,
        search: selected['name'] as String,
      ))
          .where((p) => p['id'] == selected['businessProductId'])
          .toList();
      if (!mounted) return;
      setState(() => _busy = false);
      final selection = await showDialog<Map<String, dynamic>>(
        context: context,
        builder: (_) => _ProductPicker(
          products: matches,
          unknown: true,
          barcode: null,
          search: (text) => _repo.products(_venue!, search: text),
        ),
      );
      if (selection != null && mounted) {
        setState(() {
          _product = object(selection['product']);
          _barcode = null;
          _manualReason = selection['reason'] as String?;
        });
      }
    });
  }

  void _addProductQuantity() {
    if (_product == null || _quantity < 1) return;
    final productId = _product!['id'];
    final existingIdx = _lines.indexWhere(
      (l) => l['productId'] == productId && l['qrCode'] == null,
    );
    setState(() {
      if (existingIdx >= 0) {
        final existing = _lines[existingIdx];
        existing['quantity'] =
            ((existing['quantity'] as int?) ?? 1) + _quantity;
      } else {
        _lines.add({
          'productId': productId,
          'productName': _product!['name'],
          'bottleVolumeMl': _product!['bottleVolumeMl'],
          'qrCode': null,
          'quantity': _quantity,
          'manufacturerBarcode': _barcode,
          'manualSelectionReason': _manualReason,
        });
      }
      _quantity = 1;
      _error = null;
    });
  }

  Future<void> _addSticker() async {
    final scanned = await _scan(qr: true);
    if (scanned == null || !mounted) return;
    final code = scanned.trim().toUpperCase();
    if (_lines.any((l) => l['qrCode'] == code)) {
      _fail(
        'This sticker is already in this receipt. Attach and scan a different unused sticker.',
      );
      return;
    }
    await _run(() async {
      await _repo.label(_venue!, code);
      if (!mounted) return;
      setState(
        () => _lines.add({
          'productId': _product!['id'],
          'productName': _product!['name'],
          'bottleVolumeMl': _product!['bottleVolumeMl'],
          'qrCode': code,
          'manufacturerBarcode': _barcode,
          'manualSelectionReason': _manualReason,
        }),
      );
    });
  }

  bool get _approvedDelivery => _deliveries.any(
        (d) =>
            d['id'] == _delivery &&
            d['status'] == 'Approved' &&
            (_isAdmin || d['approvedBy'] != _user),
      );

  Future<void> _confirm({bool exception = false}) async {
    String? reason;
    if (exception && _pending == null) {
      var explanation = '';
      reason = await showDialog<String>(
        context: context,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, update) => AlertDialog(
            title: const Text('Request manager approval'),
            content: TextField(
              maxLength: 1000,
              onChanged: (v) => update(() => explanation = v),
              decoration: const InputDecoration(
                labelText: 'Why is this stock outside the approved delivery?',
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: explanation.trim().isEmpty
                    ? null
                    : () => Navigator.pop(ctx, explanation.trim()),
                child: const Text('Submit request'),
              ),
            ],
          ),
        ),
      );
      if (reason == null || !mounted) return;
    }

    final request = _pending ??
        {
          'id': newStocktakeId(),
          'deliveryId': _delivery,
          if (exception) '_operation': 'exception',
          if (exception) '_exceptionReason': reason,
          'venueId': _venue,
          'locationId': _location,
          'reference': _reference.text.trim(),
          'lines': _lines
              .map(
                (l) => {
                  'productId': l['productId'],
                  'qrCode': l['qrCode'],
                  if (!_qrTracking) 'quantity': (l['quantity'] as int?) ?? 1,
                  'manufacturerBarcode': l['manufacturerBarcode'],
                  'manualSelectionReason': l['manualSelectionReason'],
                },
              )
              .toList(),
        };
    if (_pending == null) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(
            exception ? 'Submit stock for approval?' : 'Confirm stock receipt?',
          ),
          content: Text(
            exception
                ? (_qrTracking
                    ? 'These $_totalBottles bottles will NOT enter usable stock. Their QR labels will be reserved until your manager approves or rejects this request.'
                    : 'These $_totalBottles bottles will NOT enter usable stock until your manager approves or rejects this request.')
                : (_qrTracking
                    ? '$_totalBottles sealed bottles will be checked against the approved delivery. Confirm the product sizes, stickers, and destination.'
                    : '$_totalBottles sealed bottles will be checked against the approved delivery. Confirm the product sizes, quantities, and destination.'),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Review again'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(exception ? 'Request approval' : 'Confirm receipt'),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
    }
    await _run(() async {
      try {
        final result = await _repo.confirm(_user!, request);
        if (!mounted) return;
        setState(() {
          _receipt = result;
          _pending = null;
        });
        ref.invalidate(bottlesListProvider);
        ref.invalidate(stockOnHandProvider);
      } catch (_) {
        final pending = await _repo.pending(_user!, _venue!);
        if (mounted) setState(() => _pending = pending);
        rethrow;
      }
    });
  }

  bool get _canSubmit =>
      !_busy &&
      _lines.isNotEmpty &&
      _location != null &&
      _reference.text.trim().isNotEmpty;

  @override
  Widget build(BuildContext context) {
    final activeForm =
        !_loading && _allowed && _receipt == null && _pending == null;
    return PopScope(
      canPop: !_busy,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Receive stock'),
          actions: [
            HelpIconButton(
              title: 'Receiving help',
              points: _qrTracking
                  ? _receivingHelpPointsQr
                  : _receivingHelpPointsBarcode,
            ),
            if (activeForm)
              PopupMenuButton<String>(
                tooltip: 'More options',
                enabled: !_busy,
                onSelected: (value) {
                  if (value == 'manual') {
                    _chooseProduct(manual: true);
                  } else if (value == 'library') {
                    _browseShared();
                  } else if (value == 'exception') {
                    _confirm(exception: true);
                  }
                },
                itemBuilder: (_) => [
                  const PopupMenuItem(
                    value: 'manual',
                    child: Text('Select product manually'),
                  ),
                  const PopupMenuItem(
                    value: 'library',
                    child: Text('Find in liquor library'),
                  ),
                  if (_approvedDelivery && _canSubmit)
                    const PopupMenuItem(
                      value: 'exception',
                      child: Text('Request exception approval'),
                    ),
                ],
              ),
          ],
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  if (_venueName != null) ...[
                    Text(
                      _venueName!,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 8),
                  ],
                  if (!_allowed) ...[
                    const NoticeBanner(
                      message:
                          'You do not have receiving permission for this venue. Ask your business admin or venue receiving manager.',
                    ),
                    if (_error != null)
                      InlineErrorBanner(
                        message: _error!,
                        textKey: const Key('receiving-error'),
                      ),
                    const SizedBox(height: 8),
                    OutlinedButton(
                      onPressed: _load,
                      child: const Text('Refresh access'),
                    ),
                  ] else if (_receipt != null) ...[
                    Icon(
                      Icons.check_circle_outline,
                      size: 48,
                      color: context.pm.success,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      _receipt?['pendingApproval'] == true
                          ? 'Awaiting manager approval — these bottles are not usable stock yet.'
                          : 'Stock received',
                      style: Theme.of(context).textTheme.headlineSmall,
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '${(_receipt!['bottles'] as List).length} bottles · ${_receipt!['reference']}',
                    ),
                    if (_receipt!['shiftId'] != null)
                      const Padding(
                        padding: EdgeInsets.only(top: 4),
                        child: Text(
                          'Inbound movements recorded for the active shift.',
                        ),
                      ),
                    const SizedBox(height: 12),
                    ...objects(_receipt!['bottles']).map(
                      (b) => Card(
                        child: ListTile(
                          title: Text(
                            '${b['productName']} · ${b['bottleVolumeMl']} ml',
                          ),
                          trailing: const Icon(Icons.chevron_right, size: 18),
                          onTap: () => showDetailsDialog(
                            context,
                            title: b['productName'] as String,
                            details: [
                              ('Bottle size', '${b['bottleVolumeMl']} ml'),
                              ('Bottle QR', '${b['qrCode']}'),
                            ],
                          ),
                        ),
                      ),
                    ),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton(
                        onPressed: () => showDetailsDialog(
                          context,
                          title: 'Receipt details',
                          details: [
                            ('Reference', '${_receipt!['reference']}'),
                            ('Receipt ID', '${_receipt!['id']}'),
                            if (_receipt?['pendingApproval'] != true)
                              ('Received at', '${_receipt!['receivedAt']}'),
                            if (_receipt?['pendingApproval'] == true)
                              ('Request status', '${_receipt!['status']}'),
                          ],
                        ),
                        child: const Text('View receipt details'),
                      ),
                    ),
                    const SizedBox(height: 8),
                    FilledButton(
                      onPressed: () => setState(() {
                        _receipt = null;
                        _lines = [];
                        _product = null;
                        _reference.clear();
                      }),
                      child: const Text('Receive another delivery'),
                    ),
                  ] else if (_pending != null) ...[
                    const NoticeBanner(
                      message:
                          'Confirmation was interrupted. Retry to confirm this exact receipt safely.',
                    ),
                    if (_error != null)
                      InlineErrorBanner(
                        message: _error!,
                        textKey: const Key('receiving-error'),
                      ),
                    Text(
                      'Reference: ${_pending!['reference']}',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 8),
                    ...objects(_pending!['lines']).map(
                      (l) => ListTile(
                        title: Text(
                          (l['productName'] as String?) ?? 'Pending bottle',
                        ),
                        subtitle: Text('QR ${l['qrCode']}'),
                      ),
                    ),
                    const SizedBox(height: 12),
                    FilledButton(
                      onPressed: _busy ? null : _confirm,
                      child: const Text('Retry receipt confirmation'),
                    ),
                  ] else ...[
                    if (_locations.isEmpty)
                      const InlineErrorBanner(
                        message:
                            'No stock area exists yet. Ask a manager to add a stock area in Stock areas before receiving.',
                      ),
                    DropdownButtonFormField<String>(
                      initialValue: _delivery ?? '',
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Delivery reference',
                      ),
                      items: [
                        const DropdownMenuItem(
                          value: '',
                          child: Text(
                            'Unplanned stock — needs approval',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        ..._deliveries
                            .where((d) => d['status'] != 'Closed')
                            .map(
                              (d) => DropdownMenuItem(
                                value: d['id'] as String,
                                child: Text(
                                  '${d['reference']} · ${d['supplier']} · ${d['status']}${!_isAdmin && d['approvedBy'] == _user ? ' (you approved)' : ''}',
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ),
                      ],
                      onChanged: _busy
                          ? null
                          : (v) => setState(() {
                                _delivery = v == '' ? null : v;
                                final picked = _deliveries
                                    .where((d) => d['id'] == _delivery)
                                    .firstOrNull;
                                if (picked != null &&
                                    _reference.text.trim().isEmpty) {
                                  _reference.text =
                                      (picked['reference'] as String?) ?? '';
                                }
                              }),
                    ),
                    if (_delivery != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: _deliveries
                              .where((d) => d['id'] == _delivery)
                              .expand(
                                (d) => objects(d['lines']).map(
                                  (l) => Text(
                                    '${l['productName'] ?? l['productId']} · ${l['bottleVolumeMl'] ?? ''} ml: ${(d['received'] as Map?)?[l['productId']] ?? 0}/${l['quantity']} received',
                                  ),
                                ),
                              )
                              .toList(),
                        ),
                      ),
                    if (!_approvedDelivery)
                      NoticeBanner(
                        message: _isAdmin
                            ? 'Unplanned stock requires approval. Select an approved delivery, or submit an approval request after scanning.'
                            : 'Requires manager approval. Select a delivery approved by your manager, or submit an approval request after scanning.',
                      ),
                    const SizedBox(height: 12),
                    if (_locations.length > 1) ...[
                      DropdownButtonFormField<String>(
                        initialValue: _location,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Stock area',
                        ),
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
                    ],
                    TextField(
                      controller: _reference,
                      enabled: !_busy,
                      maxLength: 100,
                      decoration: const InputDecoration(
                        labelText: 'Delivery / invoice reference',
                      ),
                      onChanged: (_) => setState(() {}),
                    ),
                    const SizedBox(height: 8),
                    if (_error != null)
                      InlineErrorBanner(
                        message: _error!,
                        textKey: const Key('receiving-error'),
                      ),
                    if (_product == null) ...[
                      const SizedBox(height: 8),
                      FilledButton.icon(
                        onPressed: _busy ? null : () => _chooseProduct(),
                        icon: const Icon(Icons.barcode_reader),
                        label: const Text('Scan bottle barcode'),
                      ),
                    ] else ...[
                      if (_product!['imageUrl'] != null)
                        CatalogueImage(data: _product!),
                      Card(
                        child: ListTile(
                          title: Text(_product!['name'] as String),
                          subtitle: Text('${_product!['bottleVolumeMl']} ml'),
                          trailing: TextButton(
                            onPressed: _busy ? null : () => _chooseProduct(),
                            child: const Text('Change'),
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                      if (_qrTracking) ...[
                        const Text(
                            'Attach and scan one QR sticker per bottle.'),
                        const SizedBox(height: 8),
                        FilledButton.icon(
                          onPressed: _busy || _lines.length >= 200
                              ? null
                              : _addSticker,
                          icon: const Icon(Icons.qr_code_scanner),
                          label: const Text('Scan bottle QR'),
                        ),
                      ] else ...[
                        const Text(
                          'Scan 1 bottle from the case to verify product & size, then enter bottle or case count.',
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          runSpacing: 4,
                          children: [
                            ActionChip(
                              label: const Text('+1 bottle'),
                              onPressed: _busy || _quantity >= 1000
                                  ? null
                                  : () => setState(
                                        () => _quantity = (_quantity + 1).clamp(
                                          1,
                                          1000,
                                        ),
                                      ),
                            ),
                            ActionChip(
                              label: const Text('+6 (case)'),
                              onPressed: _busy || _quantity >= 1000
                                  ? null
                                  : () => setState(
                                        () => _quantity =
                                            (_quantity == 1 ? 6 : _quantity + 6)
                                                .clamp(1, 1000),
                                      ),
                            ),
                            ActionChip(
                              label: const Text('+12 (case)'),
                              onPressed: _busy || _quantity >= 1000
                                  ? null
                                  : () => setState(
                                        () => _quantity = (_quantity == 1
                                                ? 12
                                                : _quantity + 12)
                                            .clamp(1, 1000),
                                      ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            IconButton.outlined(
                              tooltip: 'Decrease quantity',
                              onPressed: _busy || _quantity <= 1
                                  ? null
                                  : () => setState(() => _quantity--),
                              icon: const Icon(Icons.remove),
                            ),
                            Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                              ),
                              child: Text(
                                '$_quantity',
                                style: Theme.of(context).textTheme.titleLarge,
                              ),
                            ),
                            IconButton.outlined(
                              tooltip: 'Increase quantity',
                              onPressed: _busy || _quantity >= 1000
                                  ? null
                                  : () => setState(() => _quantity++),
                              icon: const Icon(Icons.add),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: FilledButton.icon(
                                onPressed: _busy ? null : _addProductQuantity,
                                icon: const Icon(Icons.add_shopping_cart),
                                label: const Text('Add to receipt'),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ],
                    if (_lines.isNotEmpty) ...[
                      const SizedBox(height: 20),
                      Text(
                        _qrTracking
                            ? 'Scanned bottles (${_lines.length}/200)'
                            : 'Bottles to receive ($_totalBottles)',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: 6),
                      ..._lines.map(
                        (l) => Card(
                          child: ListTile(
                            title: Text(
                              '${l['productName']} · ${l['bottleVolumeMl']} ml${!_qrTracking ? ' × ${(l['quantity'] as int?) ?? 1}' : ''}',
                            ),
                            onTap: () => showDetailsDialog(
                              context,
                              title: l['productName'] as String,
                              details: [
                                ('Bottle size', '${l['bottleVolumeMl']} ml'),
                                if (_qrTracking && l['qrCode'] != null)
                                  ('Bottle QR', '${l['qrCode']}'),
                                if (!_qrTracking)
                                  (
                                    'Quantity',
                                    '${(l['quantity'] as int?) ?? 1}'
                                  ),
                                if (l['manufacturerBarcode'] != null)
                                  ('Barcode', '${l['manufacturerBarcode']}'),
                                if (l['manualSelectionReason'] != null)
                                  (
                                    'Manual reason',
                                    '${l['manualSelectionReason']}',
                                  ),
                              ],
                            ),
                            trailing: IconButton(
                              tooltip: 'Remove bottle',
                              icon: const Icon(Icons.close),
                              onPressed: _busy
                                  ? null
                                  : () => setState(() => _lines.remove(l)),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      if (_reference.text.trim().isEmpty)
                        const Padding(
                          padding: EdgeInsets.only(bottom: 8),
                          child: Text(
                            'Enter a delivery or invoice reference to continue.',
                          ),
                        ),
                      FilledButton(
                        onPressed: _canSubmit
                            ? () => _confirm(exception: !_approvedDelivery)
                            : null,
                        child: Text(
                          _approvedDelivery
                              ? 'Confirm receipt'
                              : 'Request exception approval',
                        ),
                      ),
                    ],
                  ],
                  if (_busy) ...[
                    const SizedBox(height: 8),
                    const LinearProgressIndicator(),
                  ],
                ],
              ),
      ),
    );
  }
}

class _ProductPicker extends StatefulWidget {
  const _ProductPicker({
    required this.products,
    required this.unknown,
    required this.barcode,
    required this.search,
  });
  final List<Map<String, dynamic>> products;
  final bool unknown;
  final String? barcode;
  final Future<List<Map<String, dynamic>>> Function(String) search;
  @override
  State<_ProductPicker> createState() => _ProductPickerState();
}

class _ProductPickerState extends State<_ProductPicker> {
  late List<Map<String, dynamic>> _products = widget.products;
  final _reason = TextEditingController(), _search = TextEditingController();
  Map<String, dynamic>? _selected;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _reason.dispose();
    _search.dispose();
    super.dispose();
  }

  Future<void> _find() async {
    setState(() => _busy = true);
    try {
      final products = await widget.search(_search.text);
      if (mounted) {
        setState(() {
          _products = products;
          _selected = null;
          _error = null;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = receivingError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Confirm product and bottle size'),
        content: SizedBox(
          width: 440,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (widget.unknown)
                  Text(
                    widget.barcode == null
                        ? 'Select the exact product and bottle size.'
                        : 'Barcode ${widget.barcode} is not in your products yet. Confirm the label and size before selecting.',
                  ),
                if (widget.unknown) ...[
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _search,
                          decoration: const InputDecoration(
                            labelText: 'Search products',
                          ),
                          onSubmitted: (_) => _find(),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Search',
                        onPressed: _busy ? null : _find,
                        icon: const Icon(Icons.search),
                      ),
                    ],
                  ),
                ],
                if (_error != null) InlineErrorBanner(message: _error!),
                if (_products.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 12),
                    child: Text(
                      'No matching products. Ask a business admin to add and calibrate this product first.',
                    ),
                  ),
                ..._products.map(
                  (p) => ListTile(
                    selected: _selected?['id'] == p['id'],
                    leading: Icon(
                      _selected?['id'] == p['id']
                          ? Icons.radio_button_checked
                          : Icons.radio_button_unchecked,
                    ),
                    title: Text(p['name'] as String),
                    subtitle: Text('${p['bottleVolumeMl']} ml'),
                    onTap: () => setState(() => _selected = p),
                  ),
                ),
                if (widget.unknown) ...[
                  const SizedBox(height: 8),
                  TextField(
                    controller: _reason,
                    maxLength: 500,
                    decoration: const InputDecoration(
                      labelText: 'Reason for manual product selection',
                    ),
                    onChanged: (_) => setState(() {}),
                  ),
                ],
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: _selected == null ||
                    widget.unknown && _reason.text.trim().isEmpty
                ? null
                : () => Navigator.pop(context, {
                      'product': _selected,
                      'reason': widget.unknown ? _reason.text.trim() : null,
                    }),
            child: const Text('Use this product'),
          ),
        ],
      );
}
