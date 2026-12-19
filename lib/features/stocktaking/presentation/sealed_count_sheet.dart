import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import '../../../core/ui/ui.dart';
import '../../../core/widgets/ux_helpers.dart';
import '../../inventory/presentation/barcode_scanner_screen.dart';

class SealedCountResult {
  const SealedCountResult({
    required this.productId,
    required this.productName,
    required this.bottleVolumeMl,
    required this.quantity,
    this.reason,
    this.photoBase64,
    this.photoContentType,
    this.clearPhoto = false,
  });

  final String productId;
  final String productName;
  final double bottleVolumeMl;
  final int quantity;
  final String? reason;
  final String? photoBase64;
  final String? photoContentType;
  final bool clearPhoto;
}

typedef ShelfPhotoPicker = Future<Uint8List?> Function(ImageSource source);

Future<Uint8List?> _defaultPickShelfPhoto(ImageSource source) async {
  final picker = ImagePicker();
  final file = await picker.pickImage(
    source: source,
    maxWidth: 1280,
    maxHeight: 1280,
    imageQuality: 72,
    preferredCameraDevice: CameraDevice.rear,
  );
  if (file == null) return null;
  return file.readAsBytes();
}

Future<SealedCountResult?> showSealedCountSheet(
  BuildContext context, {
  required List<Map<String, dynamic>> products,
  Map<String, dynamic>? initialProduct,
  int? initialQuantity,
  int? expectedQuantity,
  bool existingHasPhoto = false,
  String? existingNote,
  ShelfPhotoPicker? photoPicker,
  Future<Map<String, dynamic>?> Function(BuildContext)? barcodeScanner,
}) {
  return showModalBottomSheet<SealedCountResult>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (ctx) => _SealedCountSheet(
      products: products,
      initialProduct: initialProduct,
      initialQuantity: initialQuantity,
      expectedQuantity: expectedQuantity,
      existingHasPhoto: existingHasPhoto,
      existingNote: existingNote,
      photoPicker: photoPicker ?? _defaultPickShelfPhoto,
      barcodeScanner: barcodeScanner,
    ),
  );
}

class _SealedCountSheet extends StatefulWidget {
  const _SealedCountSheet({
    required this.products,
    required this.photoPicker,
    this.initialProduct,
    this.initialQuantity,
    this.expectedQuantity,
    this.existingHasPhoto = false,
    this.existingNote,
    this.barcodeScanner,
  });

  final List<Map<String, dynamic>> products;
  final Map<String, dynamic>? initialProduct;
  final int? initialQuantity;
  final int? expectedQuantity;
  final bool existingHasPhoto;
  final String? existingNote;
  final ShelfPhotoPicker photoPicker;
  final Future<Map<String, dynamic>?> Function(BuildContext)? barcodeScanner;

  @override
  State<_SealedCountSheet> createState() => _SealedCountSheetState();
}

class _SealedCountSheetState extends State<_SealedCountSheet> {
  Map<String, dynamic>? _selected;
  late final TextEditingController _qtyCtrl;
  late final TextEditingController _noteCtrl;
  String _search = '';
  bool _pickingProduct = false;
  bool _busyPhoto = false;
  Uint8List? _newPhotoBytes;
  bool _clearExistingPhoto = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _selected = widget.initialProduct;
    _pickingProduct = _selected == null;
    final startQty = widget.initialQuantity ?? widget.expectedQuantity ?? 1;
    _qtyCtrl = TextEditingController(text: '$startQty');
    _noteCtrl = TextEditingController(text: widget.existingNote ?? '');
  }

  @override
  void dispose() {
    _qtyCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  int get _parsedQty => int.tryParse(_qtyCtrl.text.trim()) ?? 0;

  void _setQty(int next) {
    final clamped = next.clamp(0, 10000);
    setState(() {
      _qtyCtrl.text = '$clamped';
      _error = null;
    });
  }

  String _normalizeBarcode(String raw) =>
      raw.trim().replaceFirst(RegExp(r'^0+'), '');

  Map<String, dynamic>? _findProductByBarcode(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;
    final stripped = _normalizeBarcode(trimmed);
    for (final p in widget.products) {
      final code = (p['barcode'] as String? ?? '').trim();
      if (code.isEmpty) continue;
      if (code == trimmed || _normalizeBarcode(code) == stripped) {
        return p;
      }
    }
    return null;
  }

  Future<void> _scanBarcode() async {
    final scan =
        widget.barcodeScanner ??
        (ctx) => Navigator.of(ctx).push<Map<String, dynamic>>(
          MaterialPageRoute(
            builder: (_) => const BarcodeScannerScreen(
              qrOnly: false,
              title: 'Scan sealed bottle barcode',
              returnMethod: true,
            ),
          ),
        );
    final result = await scan(context);
    if (result == null || !mounted) return;
    final value = (result['value'] as String? ?? '').trim();
    final found = _findProductByBarcode(value);
    if (found == null) {
      setState(() {
        _error = 'No active product matched barcode "$value". Pick it below.';
        _pickingProduct = true;
      });
      return;
    }
    setState(() {
      _selected = found;
      _pickingProduct = false;
      _error = null;
    });
  }

  Future<void> _capturePhoto(ImageSource source) async {
    if (_busyPhoto) return;
    setState(() {
      _busyPhoto = true;
      _error = null;
    });
    try {
      final bytes = await widget.photoPicker(source);
      if (bytes == null || !mounted) return;
      if (bytes.length > 590 * 1024) {
        setState(() {
          _error =
              'Photo is too large (${(bytes.length / 1024).round()} KB). Please retake closer or with lower resolution.';
        });
        return;
      }
      setState(() {
        _newPhotoBytes = bytes;
        _clearExistingPhoto = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() => _error = 'Could not capture photo: $e');
      }
    } finally {
      if (mounted) setState(() => _busyPhoto = false);
    }
  }

  void _save() {
    final product = _selected;
    if (product == null) {
      setState(() => _error = 'Select a product first.');
      return;
    }
    final qty = int.tryParse(_qtyCtrl.text.trim());
    if (qty == null || qty < 0 || qty > 10000) {
      setState(() => _error = 'Enter a whole number from 0 to 10,000.');
      return;
    }
    final vol = (product['bottleVolumeMl'] as num?)?.toDouble() ?? 0;
    if (vol <= 0) {
      setState(() => _error = 'This product needs a valid bottle size (ml).');
      return;
    }
    Navigator.of(context).pop(
      SealedCountResult(
        productId: product['id'] as String,
        productName: product['name'] as String,
        bottleVolumeMl: vol,
        quantity: qty,
        reason: _noteCtrl.text.trim().isEmpty ? null : _noteCtrl.text.trim(),
        photoBase64: _newPhotoBytes == null
            ? null
            : base64Encode(_newPhotoBytes!),
        photoContentType: _newPhotoBytes == null ? null : 'image/jpeg',
        clearPhoto: _newPhotoBytes == null && _clearExistingPhoto,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    final product = _selected;
    final vol = (product?['bottleVolumeMl'] as num?)?.toDouble() ?? 0;
    final totalMl = _parsedQty * vol;
    final hasAttachedPhoto =
        _newPhotoBytes != null ||
        (widget.existingHasPhoto && !_clearExistingPhoto);

    final filtered = widget.products.where((p) {
      if (_search.isEmpty) return true;
      final q = _search.toLowerCase();
      final name = (p['name'] as String? ?? '').toLowerCase();
      final barcode = (p['barcode'] as String? ?? '').toLowerCase();
      return name.contains(q) || barcode.contains(q);
    }).toList();

    return Padding(
      padding: EdgeInsets.fromLTRB(16, 0, 16, bottomInset + 16),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Count sealed bottles',
                    style: theme.textTheme.titleLarge,
                  ),
                ),
                TextButton.icon(
                  onPressed: _scanBarcode,
                  icon: const Icon(Icons.barcode_reader, size: 18),
                  label: const Text('Scan'),
                ),
              ],
            ),
            const SizedBox(height: 8),
            if (_error != null) ...[
              InlineErrorBanner(message: _error!),
              const SizedBox(height: 8),
            ],
            if (_pickingProduct || product == null) ...[
              TextField(
                autofocus: widget.initialProduct == null,
                decoration: const InputDecoration(
                  labelText: 'Search product or barcode',
                  prefixIcon: Icon(Icons.search),
                ),
                onChanged: (v) => setState(() => _search = v.trim()),
              ),
              const SizedBox(height: 8),
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 240),
                child: filtered.isEmpty
                    ? const Padding(
                        padding: EdgeInsets.all(16),
                        child: Text('No matching active products.'),
                      )
                    : ListView.separated(
                        shrinkWrap: true,
                        itemCount: filtered.length,
                        separatorBuilder: (_, __) => const Divider(height: 1),
                        itemBuilder: (_, i) {
                          final p = filtered[i];
                          final code = (p['barcode'] as String? ?? '').trim();
                          return ListTile(
                            dense: true,
                            title: Text(p['name'] as String),
                            subtitle: Text(
                              '${p['bottleVolumeMl']} ml${code.isNotEmpty ? ' · $code' : ''}',
                            ),
                            trailing: const Icon(Icons.chevron_right, size: 18),
                            onTap: () => setState(() {
                              _selected = p;
                              _pickingProduct = false;
                              _error = null;
                            }),
                          );
                        },
                      ),
              ),
            ] else ...[
              Row(children: [
                PmProductImage.of(product),
                const SizedBox(width: PmSpace.s3),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(product['name'] as String, style: PmText.title),
                      Text(
                        '${PmFormat.ml(vol)} a bottle'
                        '${widget.expectedQuantity != null && widget.expectedQuantity! > 0 ? ' · expect ${widget.expectedQuantity}' : ''}',
                        style: PmText.bodySm.copyWith(color: context.pm.inkMuted),
                      ),
                    ],
                  ),
                ),
                TextButton(
                  onPressed: () => setState(() => _pickingProduct = true),
                  child: const Text('Change'),
                ),
              ]),
              const SizedBox(height: PmSpace.s5),
              PmStepper(
                value: _parsedQty,
                semanticLabel: 'Sealed bottles',
                onChanged: (v) {
                  _setQty(v);
                  setState(() => _error = null);
                },
              ),
              const SizedBox(height: PmSpace.s2),
              Text(
                _parsedQty == 0
                    ? 'Saving 0 removes the sealed count for this product.'
                    : [
                        '= ${PmFormat.ml(totalMl)}',
                        if (widget.expectedQuantity != null &&
                            widget.expectedQuantity! > 0 &&
                            _parsedQty != widget.expectedQuantity)
                          _parsedQty > widget.expectedQuantity!
                              ? '${_parsedQty - widget.expectedQuantity!} more than expected'
                              : '${widget.expectedQuantity! - _parsedQty} fewer than expected',
                      ].join(' · '),
                textAlign: TextAlign.center,
                style: PmText.metricSm.copyWith(color: context.pm.inkMuted),
              ),
              const SizedBox(height: PmSpace.s3),
              Wrap(
                alignment: WrapAlignment.center,
                spacing: PmSpace.s2,
                runSpacing: PmSpace.s2,
                children: [
                  ActionChip(
                    label: const Text('+6 (half case)'),
                    onPressed: () => _setQty(_parsedQty + 6),
                  ),
                  ActionChip(
                    label: const Text('+12 (case)'),
                    onPressed: () => _setQty(_parsedQty + 12),
                  ),
                  if (widget.expectedQuantity != null &&
                      widget.expectedQuantity! > 0 &&
                      _parsedQty != widget.expectedQuantity)
                    ActionChip(
                      label: Text('Back to ${widget.expectedQuantity}'),
                      onPressed: () => _setQty(widget.expectedQuantity!),
                    ),
                  if (_parsedQty > 0)
                    ActionChip(
                      label: const Text('None (0)'),
                      onPressed: () => _setQty(0),
                    ),
                ],
              ),
              const SizedBox(height: 14),
              Card(
                margin: EdgeInsets.zero,
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Icon(
                            hasAttachedPhoto
                                ? Icons.photo_camera_back
                                : Icons.add_a_photo_outlined,
                            size: 20,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              hasAttachedPhoto
                                  ? 'Shelf photo attached'
                                  : 'Shelf photo (optional)',
                              style: theme.textTheme.titleSmall,
                            ),
                          ),
                          if (hasAttachedPhoto)
                            TextButton(
                              onPressed: _busyPhoto
                                  ? null
                                  : () => setState(() {
                                      _newPhotoBytes = null;
                                      _clearExistingPhoto = true;
                                    }),
                              child: const Text('Remove'),
                            ),
                        ],
                      ),
                      if (_newPhotoBytes != null) ...[
                        const SizedBox(height: 8),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(8),
                          child: Image.memory(
                            _newPhotoBytes!,
                            height: 150,
                            fit: BoxFit.cover,
                          ),
                        ),
                      ] else if (widget.existingHasPhoto &&
                          !_clearExistingPhoto) ...[
                        const SizedBox(height: 4),
                        Text(
                          'Existing shelf photo will be kept unless you retake or remove it.',
                          style: theme.textTheme.bodySmall,
                        ),
                      ] else ...[
                        const SizedBox(height: 4),
                        Text(
                          'Snap the shelf or case as visual proof for manager review.',
                          style: theme.textTheme.bodySmall,
                        ),
                      ],
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: _busyPhoto
                                  ? null
                                  : () => _capturePhoto(ImageSource.camera),
                              icon: const Icon(Icons.camera_alt_outlined,
                                  size: 18),
                              label: Text(
                                hasAttachedPhoto
                                    ? 'Retake photo'
                                    : 'Take photo',
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          OutlinedButton.icon(
                            onPressed: _busyPhoto
                                ? null
                                : () => _capturePhoto(ImageSource.gallery),
                            icon: const Icon(Icons.photo_library_outlined,
                                size: 18),
                            label: const Text('Library'),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _noteCtrl,
                decoration: const InputDecoration(
                  labelText: 'Note (optional)',
                  hintText: 'Back storeroom',
                ),
                maxLength: 200,
              ),
              const SizedBox(height: 8),
              FilledButton.icon(
                style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(PmSize.controlLg)),
                onPressed: _busyPhoto ? null : _save,
                icon: const Icon(Icons.check),
                label: Text(
                  _parsedQty == 0
                      ? 'Clear sealed count'
                      : 'Save $_parsedQty sealed ${_parsedQty == 1 ? 'bottle' : 'bottles'}',
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
