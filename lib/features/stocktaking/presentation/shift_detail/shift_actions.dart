part of '../shift_detail_screen.dart';

/// Service: closing count, movements, transfers, sales import, cancelling.
mixin _ShiftActions on _ShiftDetailBase {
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
                  ]
                      .map((v) => DropdownMenuItem(value: v, child: Text(v)))
                      .toList(),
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
                if (_qrTracking &&
                    (kind == 'Inbound' || kind == 'Outbound')) ...[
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
                  set(() =>
                      dialogError = 'Enter a quantity greater than 0 ml.');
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
                  'effectiveAt': _data!['tradingEndedAt'] ??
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
          ))
            .where((b) => b['stockLocationId'] == _shift['locationId'])
            .toList()
        : <Map<String, dynamic>>[];
    if (!mounted) return;
    if (shifts.isEmpty || (_qrTracking ? bottles.isEmpty : _products.isEmpty)) {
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
                  set(() =>
                      dialogError = 'Enter a quantity greater than 0 ml.');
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

  Future<void> _cancelShift() async {
    final v = await _fields('Cancel shift', [('Reason', '', false)]);
    if (v != null && v[0].isNotEmpty && mounted) {
      await _run(
        () => _repo.command('shifts/${widget.shiftId}/cancel', v[0]),
      );
    }
  }
}
