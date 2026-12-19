part of '../shift_detail_screen.dart';

/// Readings by hand, exceptions, finalising, and coaster placements.
mixin _CountActions on _ShiftDetailBase {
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
                if (dialogError != null)
                  InlineErrorBanner(message: dialogError!),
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
      final bottle =
          bottles.where((b) => b['rfidTag'] == candidate['tag']).firstOrNull;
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
}
