import '../../../core/utils/money.dart';
import '../../auth/providers/permissions_provider.dart';
import '../../catalogue/presentation/catalogue_image.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import '../../../core/ui/ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/constants/api_constants.dart';
import '../../../core/providers/dio_provider.dart';
import '../../../core/widgets/error_view.dart';
import '../../scales/lefu_scale_controller.dart';
import '../../scales/product_calibration_capture.dart';
import '../../scales/product_calibration_panel.dart';
import '../providers/inventory_provider.dart';
import 'detail_widgets.dart';
import '../../../core/widgets/pour_loading_indicator.dart';

class ProductDetailScreen extends ConsumerStatefulWidget {
  const ProductDetailScreen({super.key, required this.productId});
  final String productId;

  @override
  ConsumerState<ProductDetailScreen> createState() =>
      _ProductDetailScreenState();
}

class _ProductDetailScreenState extends ConsumerState<ProductDetailScreen> {
  bool _editing = false;
  bool _saving = false;
  Map<String, dynamic>? _data;
  late Future<Response<dynamic>> _loadFuture;

  late final TextEditingController _nameCtrl;
  late final TextEditingController _categoryCtrl;
  late final TextEditingController _barcodeCtrl;
  late final TextEditingController _emptyWeightCtrl;
  late final TextEditingController _fullWeightCtrl;
  late final TextEditingController _bottleVolumeCtrl;
  late final TextEditingController _densityCtrl;
  late final TextEditingController _referenceTemperatureCtrl;
  late final TextEditingController _standardPourCtrl;
  late final TextEditingController _toleranceMlCtrl;
  late final TextEditingController _tolerancePercentCtrl;
  late final TextEditingController _sellingPriceCtrl;
  late final TextEditingController _costPriceCtrl;
  String _currency = 'NGN';
  String _toleranceMode = 'Hybrid';

  @override
  void initState() {
    super.initState();
    _nameCtrl = TextEditingController();
    _categoryCtrl = TextEditingController();
    _barcodeCtrl = TextEditingController();
    _emptyWeightCtrl = TextEditingController();
    _fullWeightCtrl = TextEditingController();
    _bottleVolumeCtrl = TextEditingController();
    _densityCtrl = TextEditingController();
    _referenceTemperatureCtrl = TextEditingController();
    _standardPourCtrl = TextEditingController();
    _toleranceMlCtrl = TextEditingController();
    _tolerancePercentCtrl = TextEditingController();
    _sellingPriceCtrl = TextEditingController();
    _costPriceCtrl = TextEditingController();
    _loadFuture = _fetchProduct();
  }

  Future<Response<dynamic>> _fetchProduct() =>
      ref.read(dioProvider).get('${ApiConstants.products}/${widget.productId}');

  @override
  void dispose() {
    for (final c in [
      _nameCtrl,
      _categoryCtrl,
      _barcodeCtrl,
      _emptyWeightCtrl,
      _fullWeightCtrl,
      _bottleVolumeCtrl,
      _densityCtrl,
      _referenceTemperatureCtrl,
      _standardPourCtrl,
      _toleranceMlCtrl,
      _tolerancePercentCtrl,
      _sellingPriceCtrl,
      _costPriceCtrl,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  void _populate(Map<String, dynamic> d) {
    _data = d;
    _nameCtrl.text = d['name'] as String? ?? '';
    _categoryCtrl.text = d['category'] as String? ?? '';
    _barcodeCtrl.text = d['barcode'] as String? ?? '';
    _emptyWeightCtrl.text = (d['emptyWeightG'] as num?)?.toString() ?? '';
    _fullWeightCtrl.text = (d['fullWeightG'] as num?)?.toString() ?? '';
    _bottleVolumeCtrl.text = (d['bottleVolumeMl'] as num?)?.toString() ?? '700';
    _densityCtrl.text =
        (d['liquidDensityGPerMl'] as num?)?.toString() ?? '0.789';
    _referenceTemperatureCtrl.text =
        (d['referenceTemperatureC'] as num?)?.toString() ?? '';
    _standardPourCtrl.text = (d['standardPourMl'] as num?)?.toString() ?? '';
    _toleranceMlCtrl.text = (d['pourToleranceMl'] as num?)?.toString() ?? '3';
    _tolerancePercentCtrl.text =
        (((d['pourTolerancePercent'] as num?)?.toDouble() ?? 0.1) * 100)
            .toString();
    _sellingPriceCtrl.text =
        (d['sellingPricePerShot'] as num?)?.toString() ?? '';
    _costPriceCtrl.text = d['costPricePerBottle']?.toString() ?? '';
    _currency = d['currency'] as String? ?? 'NGN';
    _toleranceMode = normalizePourToleranceMode(d['pourToleranceMode']);
  }

  Future<void> _save() async {
    final empty = double.tryParse(_emptyWeightCtrl.text);
    final full = double.tryParse(_fullWeightCtrl.text);
    if (empty == null || full == null || full <= empty) {
      showPmSnack(context, 'Full weight must be greater than empty weight.',
          tone: PmTone.danger);
      return;
    }

    setState(() => _saving = true);
    try {
      final changes = {
        'name': _nameCtrl.text.trim(),
        'category': _categoryCtrl.text.trim(),
        'barcode':
            _barcodeCtrl.text.trim().isEmpty ? null : _barcodeCtrl.text.trim(),
        'emptyWeightG': empty,
        'fullWeightG': full,
        'bottleVolumeMl': double.tryParse(_bottleVolumeCtrl.text) ?? 700.0,
        'liquidDensityGPerMl': double.tryParse(_densityCtrl.text) ?? 0.789,
        'referenceTemperatureC': _referenceTemperatureCtrl.text.trim().isEmpty
            ? null
            : double.tryParse(_referenceTemperatureCtrl.text),
        'standardPourMl': double.tryParse(_standardPourCtrl.text) ?? 25.0,
        'pourToleranceMode': pourToleranceModeToApiValue(_toleranceMode),
        'pourToleranceMl': double.tryParse(_toleranceMlCtrl.text) ?? 3.0,
        'pourTolerancePercent':
            (double.tryParse(_tolerancePercentCtrl.text) ?? 10) / 100,
        'sellingPricePerShot': double.tryParse(_sellingPriceCtrl.text) ?? 0.0,
        'costPricePerBottle': double.tryParse(_costPriceCtrl.text),
        'currency': _currency,
      };
      await ref
          .read(productsListProvider.notifier)
          .updateProduct(widget.productId, changes);
      if (!mounted) return;
      setState(() {
        _editing = false;
        _data = null;
        _loadFuture = _fetchProduct();
      });
      showPmSnack(context, 'Product updated', tone: PmTone.success);
    } catch (_) {
      if (!mounted) return;
      showPmSnack(
          context, 'Could not save. Check your connection and try again.',
          tone: PmTone.danger);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _calibrateOnScale(Map<String, dynamic> d) async {
    final volume = (d['bottleVolumeMl'] as num?)?.toDouble() ?? 700.0;
    final capture = ProductCalibrationCapture(
      ref.read(lefuScaleProvider),
      initialMode: CalibrationMode.fullAndPourOut,
      bottleVolumeMl: volume,
    );
    var saving = false;
    String? sheetError;
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) => Padding(
          padding: EdgeInsets.fromLTRB(
            20,
            20,
            20,
            MediaQuery.of(ctx).viewInsets.bottom + 24,
          ),
          child: SingleChildScrollView(
            child: ListenableBuilder(
              listenable: capture,
              builder: (_, __) => Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Calibrate ${d['name'] ?? 'product'}',
                          style: Theme.of(ctx).textTheme.titleLarge,
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.close),
                        onPressed: saving ? null : () => Navigator.pop(ctx),
                      ),
                    ],
                  ),
                  Text(
                    'Bottle size: ${volume.toStringAsFixed(0)} ml',
                    style: PmText.bodySm.copyWith(color: context.pm.inkMuted),
                  ),
                  const SizedBox(height: 12),
                  ProductCalibrationPanel(
                    capture: capture,
                    locked: saving,
                    completionMessage:
                        'Calibration ready. Tap Save calibration to update this product.',
                  ),
                  if (sheetError != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      sheetError!,
                      style: TextStyle(color: context.pm.danger),
                    ),
                  ],
                  const SizedBox(height: 12),
                  FilledButton(
                    onPressed: saving || !capture.complete
                        ? null
                        : () async {
                            setSheet(() {
                              saving = true;
                              sheetError = null;
                            });
                            try {
                              final empty = capture.emptyWeight!;
                              final full = capture.fullWeight!;
                              final density = capture.calculatedDensity ??
                                  double.parse(
                                    ((full - empty) / volume).toStringAsFixed(
                                      4,
                                    ),
                                  );
                              final changes = {
                                'name': d['name'] ?? '',
                                'category': d['category'] ?? '',
                                'barcode': d['barcode'],
                                'emptyWeightG': empty,
                                'fullWeightG': full,
                                'bottleVolumeMl': volume,
                                'liquidDensityGPerMl': density,
                                'referenceTemperatureC':
                                    d['referenceTemperatureC'],
                                'standardPourMl':
                                    (d['standardPourMl'] as num?)?.toDouble() ??
                                        25.0,
                                'pourToleranceMode':
                                    pourToleranceModeToApiValue(
                                  normalizePourToleranceMode(
                                    d['pourToleranceMode'],
                                  ),
                                ),
                                'pourToleranceMl':
                                    (d['pourToleranceMl'] as num?)
                                            ?.toDouble() ??
                                        3.0,
                                'pourTolerancePercent':
                                    (d['pourTolerancePercent'] as num?)
                                            ?.toDouble() ??
                                        0.1,
                                'sellingPricePerShot':
                                    (d['sellingPricePerShot'] as num?)
                                            ?.toDouble() ??
                                        0.0,
                                'costPricePerBottle': d['costPricePerBottle'],
                                'currency': d['currency'] as String? ?? 'NGN',
                              };
                              await ref
                                  .read(productsListProvider.notifier)
                                  .updateProduct(widget.productId, changes);
                              if (ctx.mounted) Navigator.pop(ctx, true);
                            } catch (e) {
                              setSheet(() {
                                saving = false;
                                sheetError = 'Could not save calibration: $e';
                              });
                            }
                          },
                    child: Text(saving ? 'Saving…' : 'Save calibration'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    capture.dispose();
    if (saved == true && mounted) {
      setState(() {
        _data = null;
        _loadFuture = _fetchProduct();
      });
      showPmSnack(context, 'Calibration saved', tone: PmTone.success);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isAdmin = ref.can('inventory.configure');

    return FutureBuilder<Response<dynamic>>(
      future: _loadFuture,
      builder: (context, snap) {
        if (snap.connectionState == ConnectionState.waiting) {
          return const Scaffold(body: Center(child: PourLoadingIndicator()));
        }
        if (snap.hasError || snap.data == null) {
          return Scaffold(
            appBar: AppBar(title: const Text('Product')),
            body: ErrorView(
              message:
                  'Could not load product details. Check your connection and try again.',
              onRetry: () => setState(() => _loadFuture = _fetchProduct()),
            ),
          );
        }

        final d = snap.data!.data as Map<String, dynamic>;
        if (_data == null) _populate(d);

        final name = d['name'] as String? ?? 'Unknown';
        final category = d['category'] as String? ?? '';
        final barcode = d['barcode'] as String? ?? '—';
        final emptyG = (d['emptyWeightG'] as num?)?.toDouble() ?? 0;
        final fullG = (d['fullWeightG'] as num?)?.toDouble() ?? 0;
        final bottleVolume = (d['bottleVolumeMl'] as num?)?.toDouble() ?? 700;
        final density = (d['liquidDensityGPerMl'] as num?)?.toDouble() ?? 0.789;
        final referenceTemp = (d['referenceTemperatureC'] as num?)?.toDouble();
        final pourMl = (d['standardPourMl'] as num?)?.toDouble() ?? 0;
        final toleranceMode = normalizePourToleranceMode(
          d['pourToleranceMode'],
        );
        final toleranceMl = (d['pourToleranceMl'] as num?)?.toDouble() ?? 0;
        final tolerancePercent =
            (d['pourTolerancePercent'] as num?)?.toDouble() ?? 0;
        final price = (d['sellingPricePerShot'] as num?)?.toDouble() ?? 0;
        final currency = d['currency'] as String? ?? 'NGN';
        final costRaw = d['costPricePerBottle'];
        final cost =
            costRaw != null ? formatMoney(costRaw as num, currency) : '—';

        return Scaffold(
          appBar: AppBar(
            title: Text(name),
            actions: [
              if (isAdmin && !_editing)
                IconButton(
                  tooltip: 'Edit product',
                  icon: const Icon(Icons.edit_outlined),
                  onPressed: () => setState(() => _editing = true),
                ),
            ],
          ),
          bottomNavigationBar: _editing
              ? PmActionBar(children: [
                  FilledButton(
                    style: FilledButton.styleFrom(
                        minimumSize: const Size.fromHeight(PmSize.control)),
                    onPressed: _saving ? null : _save,
                    child: Text(_saving ? 'Saving…' : 'Save changes'),
                  ),
                  TextButton(
                    onPressed: _saving
                        ? null
                        : () => setState(() {
                              _editing = false;
                              _populate(d);
                            }),
                    child: const Text('Cancel'),
                  ),
                ])
              : null,
          body: ListView(
            padding: const EdgeInsets.fromLTRB(
                PmSpace.s4, PmSpace.s2, PmSpace.s4, PmSpace.s8),
            children: [
              PmCard(
                child: Row(children: [
                  PmProductImage.of(d, size: 72),
                  const SizedBox(width: PmSpace.s4),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(name, style: PmText.title),
                        Text(
                          [
                            if (category.isNotEmpty) category,
                            PmFormat.ml(bottleVolume),
                          ].join(' · '),
                          style: PmText.bodySm
                              .copyWith(color: context.pm.inkMuted),
                        ),
                        const SizedBox(height: PmSpace.s2),
                        Text('${formatMoney(price, currency)} a shot',
                            style: PmText.metricMd),
                      ],
                    ),
                  ),
                ]),
              ),
              if (d['imageUrl'] != null) ...[
                const SizedBox(height: PmSpace.s2),
                CatalogueImage(data: d),
              ],
              const SizedBox(height: PmSpace.s2),
              InfoSection(
                title: 'Product info',
                rows: [
                  if (_editing) ...[
                    EditRow(
                      label: 'Name',
                      child: TextFormField(
                        controller: _nameCtrl,
                        decoration: const InputDecoration(),
                      ),
                    ),
                    EditRow(
                      label: 'Category',
                      child: TextFormField(
                        controller: _categoryCtrl,
                        decoration: const InputDecoration(),
                      ),
                    ),
                    EditRow(
                      label: 'Barcode',
                      child: TextFormField(
                        controller: _barcodeCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(),
                      ),
                    ),
                  ] else ...[
                    InfoRow(label: 'Name', value: name),
                    InfoRow(label: 'Category', value: category),
                    InfoRow(label: 'Barcode', value: barcode, mono: true),
                  ],
                ],
              ),
              const SizedBox(height: PmSpace.s4),
              InfoSection(
                title: 'Weights',
                rows: [
                  if (_editing) ...[
                    EditRow(
                      label: 'Empty (g)',
                      child: TextFormField(
                        controller: _emptyWeightCtrl,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        decoration: const InputDecoration(),
                      ),
                    ),
                    EditRow(
                      label: 'Full (g)',
                      child: TextFormField(
                        controller: _fullWeightCtrl,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        decoration: const InputDecoration(),
                      ),
                    ),
                  ] else ...[
                    InfoRow(
                      label: 'Empty bottle weight',
                      value: PmFormat.grams(emptyG),
                      mono: true,
                    ),
                    InfoRow(
                      label: 'Full weight',
                      value: PmFormat.grams(fullG),
                      mono: true,
                    ),
                    if (isAdmin)
                      Padding(
                        padding: const EdgeInsets.all(PmSpace.s3),
                        child: OutlinedButton.icon(
                          onPressed: () => _calibrateOnScale(d),
                          icon: const Icon(Icons.scale_outlined, size: 18),
                          label: const Text('Set up on the scale'),
                        ),
                      ),
                  ],
                ],
              ),
              const SizedBox(height: PmSpace.s4),
              InfoSection(
                title: 'Calibration model',
                rows: [
                  if (_editing) ...[
                    EditRow(
                      label: 'Bottle size (ml)',
                      child: TextFormField(
                        controller: _bottleVolumeCtrl,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        decoration: const InputDecoration(),
                      ),
                    ),
                    EditRow(
                      label: 'Density (g/ml)',
                      child: TextFormField(
                        controller: _densityCtrl,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        decoration: const InputDecoration(),
                      ),
                    ),
                    EditRow(
                      label: 'Reference temperature (°C)',
                      child: TextFormField(
                        controller: _referenceTemperatureCtrl,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        decoration: const InputDecoration(),
                      ),
                    ),
                  ] else ...[
                    InfoRow(
                      label: 'Bottle volume',
                      value: PmFormat.ml(bottleVolume),
                      mono: true,
                    ),
                    InfoRow(
                      label: 'Density',
                      value: density.toStringAsFixed(3),
                      mono: true,
                    ),
                    InfoRow(
                      label: 'Reference temperature',
                      value: referenceTemp == null
                          ? '—'
                          : '${referenceTemp.toStringAsFixed(1)} °C',
                    ),
                  ],
                ],
              ),
              const SizedBox(height: PmSpace.s4),
              InfoSection(
                title: 'Pour and tolerance',
                rows: [
                  if (_editing) ...[
                    EditRow(
                      label: 'Standard pour (ml)',
                      child: TextFormField(
                        controller: _standardPourCtrl,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        decoration: const InputDecoration(),
                      ),
                    ),
                    EditRow(
                      label: 'Tolerance mode',
                      child: DropdownButtonFormField<String>(
                        initialValue: _toleranceMode,
                        decoration: const InputDecoration(),
                        items: pourToleranceModeOptions
                            .map(
                              (mode) => DropdownMenuItem(
                                value: mode,
                                child: Text(mode),
                              ),
                            )
                            .toList(),
                        onChanged: (value) =>
                            setState(() => _toleranceMode = value!),
                      ),
                    ),
                    EditRow(
                      label: 'Tolerance (ml)',
                      child: TextFormField(
                        controller: _toleranceMlCtrl,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        decoration: const InputDecoration(),
                      ),
                    ),
                    EditRow(
                      label: 'Tolerance (%)',
                      child: TextFormField(
                        controller: _tolerancePercentCtrl,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        decoration: const InputDecoration(),
                      ),
                    ),
                  ] else ...[
                    InfoRow(
                      label: 'Standard pour',
                      value: PmFormat.ml(pourMl),
                      mono: true,
                    ),
                    InfoRow(label: 'Tolerance mode', value: toleranceMode),
                    InfoRow(
                      label: 'Tolerance (ml)',
                      value: toleranceMl.toStringAsFixed(1),
                    ),
                    InfoRow(
                      label: 'Tolerance (%)',
                      value: '${(tolerancePercent * 100).toStringAsFixed(0)}%',
                    ),
                  ],
                ],
              ),
              const SizedBox(height: PmSpace.s4),
              InfoSection(
                title: 'Pricing',
                rows: [
                  if (_editing) ...[
                    EditRow(
                      label: 'Selling price a shot',
                      child: TextFormField(
                        controller: _sellingPriceCtrl,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        decoration: const InputDecoration(),
                      ),
                    ),
                    EditRow(
                      label: 'Cost a bottle (optional)',
                      child: TextFormField(
                        controller: _costPriceCtrl,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        decoration: const InputDecoration(),
                      ),
                    ),
                    EditRow(
                      label: 'Currency',
                      child: DropdownButtonFormField<String>(
                        initialValue: _currency,
                        decoration: const InputDecoration(),
                        items: const ['NGN', 'USD', 'GBP', 'EUR', 'ZAR']
                            .map(
                              (c) => DropdownMenuItem(value: c, child: Text(c)),
                            )
                            .toList(),
                        onChanged: (v) => setState(() => _currency = v!),
                      ),
                    ),
                  ] else ...[
                    InfoRow(
                      label: 'Selling price',
                      value: '${formatMoney(price, currency)} a shot',
                      mono: true,
                    ),
                    InfoRow(label: 'Cost a bottle', value: cost, mono: true),
                    InfoRow(label: 'Currency', value: currency),
                  ],
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}
