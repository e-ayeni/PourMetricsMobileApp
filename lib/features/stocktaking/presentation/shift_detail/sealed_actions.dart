part of '../shift_detail_screen.dart';

/// Counting sealed bottles: the stepper sheet, scanning and shelf photos.
mixin _SealedActions on _ShiftDetailBase {
  Future<void> _recordSealed(
    Map<String, dynamic> session, [
    Map<String, dynamic>? presetProduct,
  ]) async {
    final presetId = presetProduct?['id'] as String? ??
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
    final vol = (product?['bottleVolumeMl'] as num?)?.toDouble() ??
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
        productName: (product?['name'] as String?) ??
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
                    if (snap.hasError ||
                        snap.data == null ||
                        snap.data!.isEmpty) {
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
}
