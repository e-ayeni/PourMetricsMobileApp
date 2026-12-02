import '../../catalogue/presentation/catalogue_screen.dart';
import '../../catalogue/presentation/catalogue_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../inventory/presentation/barcode_scanner_screen.dart';
import '../../inventory/providers/inventory_provider.dart';
import '../../stocktaking/data/stocktake_repository.dart';
import '../../stocktaking/providers/monitoring_provider.dart';
import '../data/receiving_repository.dart';

final receivingScannerProvider =
    Provider<Future<String?> Function(BuildContext, bool)>(
      (ref) =>
          (context, qr) => Navigator.of(context).push<String>(
            MaterialPageRoute(
              builder: (_) => BarcodeScannerScreen(
                qrOnly: qr,
                title: qr
                    ? 'Scan PourMetrics QR sticker'
                    : 'Scan manufacturer barcode',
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
  bool _loading = true, _busy = false, _allowed = false;
  ReceivingRepository get _repo => ref.read(receivingRepositoryProvider);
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
        _venueName =
            access!.venues.where((v) => v['id'] == venue).firstOrNull?['name']
                as String?;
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
          () => _error = e is StateError
              ? e.message.toString()
              : receivingError(e),
        );
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _fail(String message) {
    setState(() => _error = message);
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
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
              )).where((p) => p['id'] == selected['businessProductId']).toList()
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
      )).where((p) => p['id'] == selected['businessProductId']).toList();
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

  Future<void> _addSticker() async {
    final scanned = await _scan(qr: true);
    if (scanned == null || !mounted) return;
    final code = scanned.trim().toUpperCase();
    if (_lines.any((l) => l['qrCode'] == code)) {
      _fail(
        'This sticker is already in this receipt. Each bottle needs its own sticker.',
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
        d['approvedBy'] != _user,
  );
  Future<void> _confirm({bool exception = false}) async {
    String? reason;
    if (exception && _pending == null) {
      var explanation = '';
      reason = await showDialog<String>(
        context: context,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, update) => AlertDialog(
            title: const Text('Request independent approval'),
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

    final request =
        _pending ??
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
                ? 'These ${_lines.length} bottles will NOT enter usable stock. Their QR labels will be reserved until another authorised person approves or rejects this request.'
                : '${_lines.length} sealed bottles will be checked against the approved delivery. Confirm the product sizes, stickers and destination.',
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
      } catch (_) {
        final pending = await _repo.pending(_user!, _venue!);
        if (mounted) setState(() => _pending = pending);
        rethrow;
      }
    });
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_busy,
    child: Scaffold(
      appBar: AppBar(title: const Text('Receive stock')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                if (_venueName != null)
                  Text(
                    _venueName!,
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                if (_error != null)
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Text(_error!, key: const Key('receiving-error')),
                    ),
                  ),
                if (!_allowed) ...[
                  const Text(
                    'You do not have receiving permission for this venue. Ask your business admin or venue receiving manager.',
                  ),
                  TextButton(
                    onPressed: _load,
                    child: const Text('Refresh access'),
                  ),
                ] else if (_receipt != null) ...[
                  const Icon(Icons.check_circle_outline, size: 48),
                  Text(
                    _receipt?['pendingApproval'] == true
                        ? 'Awaiting independent approval — these bottles are not usable stock.'
                        : 'Stock received',
                    style: TextStyle(fontSize: 24),
                  ),
                  Text(
                    'Receipt ${_receipt!['reference']} · ${(_receipt!['bottles'] as List).length} bottles',
                  ),
                  Text('Receipt ID: ${_receipt!['id']}'),
                  if (_receipt?['pendingApproval'] != true)
                    Text('Received at: ${_receipt!['receivedAt']}'),
                  if (_receipt?['pendingApproval'] == true)
                    Text('Request status: ${_receipt!['status']}'),
                  if (_receipt!['shiftId'] != null)
                    const Text(
                      'Inbound movements recorded for the trading shift.',
                    ),
                  ...objects(_receipt!['bottles']).map(
                    (b) => ListTile(
                      title: Text(
                        '${b['productName']} · ${b['bottleVolumeMl']} ml',
                      ),
                      subtitle: Text(b['qrCode'] as String),
                    ),
                  ),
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
                  const Text('Finish receipt confirmation'),
                  Text('Reference: ${_pending!['reference']}'),
                  ...objects(_pending!['lines']).map(
                    (l) => ListTile(
                      title: Text(l['qrCode'] as String),
                      subtitle: Text('Product ${l['productId']}'),
                    ),
                  ),
                  FilledButton(
                    onPressed: _busy ? null : _confirm,
                    child: const Text('Retry receipt confirmation'),
                  ),
                ] else ...[
                  const Text(
                    'Receive sealed, full bottles. Scan the barcode printed on the individual bottle, then check its name and size. Each bottle needs a different PourMetrics QR sticker.',
                  ),
                  const SizedBox(height: 16),
                  if (_locations.isEmpty)
                    const Text(
                      'A business admin or manager must create a stock location in Stock setup before receiving.',
                    ),
                  DropdownButtonFormField<String>(
                    initialValue: _delivery ?? '',
                    decoration: const InputDecoration(
                      labelText: 'Approved delivery',
                    ),
                    items: [
                      const DropdownMenuItem(
                        value: '',
                        child: Text('Unplanned stock — needs approval'),
                      ),
                      ..._deliveries
                          .where((d) => d['status'] != 'Closed')
                          .map(
                            (d) => DropdownMenuItem(
                              value: d['id'] as String,
                              child: Text(
                                '${d['reference']} · ${d['supplier']} · ${d['status']}${d['approvedBy'] == _user ? ' (you approved)' : ''}',
                              ),
                            ),
                          ),
                    ],
                    onChanged: _busy
                        ? null
                        : (v) => setState(() {
                            _delivery = v == '' ? null : v;
                          }),
                  ),
                  if (_delivery != null)
                    ..._deliveries
                        .where((d) => d['id'] == _delivery)
                        .expand(
                          (d) => objects(d['lines']).map(
                            (l) => Text(
                              '${l['productName'] ?? l['productId']} · ${l['bottleVolumeMl'] ?? ''} ml: approved ${l['quantity']}, received ${(d['received'] as Map?)?[l['productId']] ?? 0}',
                            ),
                          ),
                        ),
                  if (!_approvedDelivery)
                    const Text(
                      'Select a delivery approved by another person, or request an independent receiving exception below.',
                    ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    initialValue: _location,
                    decoration: const InputDecoration(
                      labelText: 'Destination stock location',
                    ),
                    items: _locations
                        .map(
                          (l) => DropdownMenuItem(
                            value: l['id'] as String,
                            child: Text(l['name'] as String),
                          ),
                        )
                        .toList(),
                    onChanged: _busy
                        ? null
                        : (v) => setState(() => _location = v),
                  ),
                  TextField(
                    controller: _reference,
                    enabled: !_busy,
                    maxLength: 100,
                    decoration: const InputDecoration(
                      labelText: 'Delivery / invoice reference',
                    ),
                    onChanged: (_) => setState(() {}),
                  ),
                  FilledButton.icon(
                    onPressed: _busy ? null : () => _chooseProduct(),
                    icon: const Icon(Icons.barcode_reader),
                    label: const Text('Scan manufacturer barcode'),
                  ),
                  TextButton(
                    onPressed: _busy
                        ? null
                        : () => _chooseProduct(manual: true),
                    child: const Text(
                      'Barcode missing or unreadable? Select product',
                    ),
                  ),
                  TextButton.icon(
                    onPressed: _busy ? null : _browseShared,
                    icon: const Icon(Icons.menu_book_outlined),
                    label: const Text('Find in PourMetrics liquor library'),
                  ),
                  if (_product != null) ...[
                    if (_product!['imageUrl'] != null)
                      CatalogueImage(data: _product!),
                    Card(
                      child: ListTile(
                        title: Text(_product!['name'] as String),
                        subtitle: Text(
                          '${_product!['bottleVolumeMl']} ml · ${_barcode ?? 'Manual selection'}',
                        ),
                      ),
                    ),
                    OutlinedButton.icon(
                      onPressed: _busy || _lines.length >= 200
                          ? null
                          : _addSticker,
                      icon: const Icon(Icons.qr_code_scanner),
                      label: const Text('Scan QR sticker for this bottle'),
                    ),
                    const Text(
                      'For more of the same bottle, attach and scan another unused sticker. Scan a new manufacturer barcode when the product or bottle size changes.',
                    ),
                  ],
                  const SizedBox(height: 16),
                  Text(
                    'Review bottles (${_lines.length}/200)',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  ..._lines.map(
                    (l) => ListTile(
                      title: Text(
                        '${l['productName']} · ${l['bottleVolumeMl']} ml',
                      ),
                      subtitle: Text(l['qrCode'] as String),
                      trailing: IconButton(
                        tooltip: 'Remove bottle',
                        icon: const Icon(Icons.close),
                        onPressed: _busy
                            ? null
                            : () => setState(() => _lines.remove(l)),
                      ),
                    ),
                  ),
                  OutlinedButton(
                    onPressed:
                        _busy ||
                            _lines.isEmpty ||
                            _location == null ||
                            _reference.text.trim().isEmpty
                        ? null
                        : () => _confirm(exception: true),
                    child: const Text('Request exception approval'),
                  ),
                  FilledButton(
                    onPressed:
                        _busy ||
                            !_approvedDelivery ||
                            _lines.isEmpty ||
                            _location == null ||
                            _reference.text.trim().isEmpty
                        ? null
                        : _confirm,
                    child: const Text('Review and confirm receipt'),
                  ),
                ],
                if (_busy) const LinearProgressIndicator(),
              ],
            ),
    ),
  );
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
                    : 'Barcode ${widget.barcode} is not in this business catalogue. Select an existing product only after checking its label and size. This does not register the barcode.',
              ),
            if (widget.unknown)
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _search,
                      decoration: const InputDecoration(
                        labelText: 'Search catalogue',
                      ),
                      onSubmitted: (_) => _find(),
                    ),
                  ),
                  IconButton(
                    onPressed: _busy ? null : _find,
                    icon: const Icon(Icons.search),
                  ),
                ],
              ),
            if (_error != null) Text(_error!),
            if (_products.isEmpty)
              const Text(
                'No products found. Ask a business admin to create the product and calibration before receiving.',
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
            if (widget.unknown)
              TextField(
                controller: _reason,
                maxLength: 500,
                decoration: const InputDecoration(
                  labelText: 'Reason for manual product selection',
                ),
                onChanged: (_) => setState(() {}),
              ),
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
        onPressed:
            _selected == null || widget.unknown && _reason.text.trim().isEmpty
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
