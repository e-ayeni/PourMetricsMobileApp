import '../../scales/lefu_scale_controller.dart';
import '../../scales/product_calibration_capture.dart';
import '../../scales/product_calibration_panel.dart';
import '../../../core/utils/bottle_calibration.dart';
import '../../catalogue/data/catalogue_repository.dart';
import '../../catalogue/presentation/catalogue_image.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import '../../../core/ui/ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../core/providers/dio_provider.dart';
import '../../../core/widgets/ux_helpers.dart';
import '../providers/inventory_provider.dart';
import 'barcode_scanner_screen.dart';

const _calibrationHelpPoints = [
  'Empty + Full: weigh one empty, dry bottle and one full bottle of the same product and size.',
  'Full + pour out: no empty bottle needed — weigh a full bottle, pour out 50 ml (or 100 ml), and weigh again.',
  'Use the same cap or pourer setup for both weights. PourMetrics calculates liquid density and empty weight automatically.',
  'If you do not have a Bluetooth scale connected, you can enter measured weights manually on the final step.',
];

class AddProductScreen extends ConsumerStatefulWidget {
  const AddProductScreen({
    super.key,
    this.prefillBarcode,
    this.catalogueProductId,
    this.initialMode,
    this.preselectedDeviceId,
    this.preselectedDeviceName,
    this.preselectedVenueId,
    this.preselectedVenueName,
  });

  final String? prefillBarcode;
  final String? catalogueProductId;
  final String? initialMode;
  final String? preselectedDeviceId;
  final String? preselectedDeviceName;
  final String? preselectedVenueId;
  final String? preselectedVenueName;

  @override
  ConsumerState<AddProductScreen> createState() => _AddProductScreenState();
}

class _AddProductScreenState extends ConsumerState<AddProductScreen> {
  int _step = 0;
  bool _submitting = false;
  bool _catalogueLoading = false;
  Map<String, dynamic>? _catalogueItem;
  String? _catalogueError;
  bool _barcodeChecked = false;
  late final ProductCalibrationCapture _capture;
  bool _manualFallback = false;
  bool _usingCatalogueReference = false;

  late final TextEditingController _name;
  late final TextEditingController _category;
  late final TextEditingController _barcode;
  late final TextEditingController _imageUrl;
  late final TextEditingController _emptyWeight;
  late final TextEditingController _fullWeight;
  late final TextEditingController _bottleVolume;
  late final TextEditingController _referenceTemperature;
  late final TextEditingController _standardPour;
  late final TextEditingController _toleranceMl;
  late final TextEditingController _tolerancePercent;
  late final TextEditingController _sellingPrice;
  late final TextEditingController _costPrice;
  String _currency = 'NGN';
  String _toleranceMode = 'Hybrid';
  String? _selectedDeviceId;
  String? _selectedDeviceName;
  String? _selectedVenueId;
  String? _selectedVenueName;

  @override
  void initState() {
    super.initState();
    _selectedDeviceId = widget.preselectedDeviceId;
    _selectedDeviceName = widget.preselectedDeviceName;
    _selectedVenueId = widget.preselectedVenueId;
    _selectedVenueName = widget.preselectedVenueName;

    _name = TextEditingController();
    _category = TextEditingController();
    _barcode = TextEditingController(text: widget.prefillBarcode ?? '');
    _imageUrl = TextEditingController();
    _emptyWeight = TextEditingController();
    _fullWeight = TextEditingController();
    _bottleVolume = TextEditingController();
    _referenceTemperature = TextEditingController();
    _standardPour = TextEditingController(text: '25');
    _toleranceMl = TextEditingController(text: '3');
    _tolerancePercent = TextEditingController(text: '10');
    _sellingPrice = TextEditingController();
    _costPrice = TextEditingController();

    for (final controller in [
      _emptyWeight,
      _fullWeight,
      _bottleVolume,
      _sellingPrice,
      _name,
    ]) {
      controller.addListener(_refreshForm);
    }

    _capture = ProductCalibrationCapture(
      ref.read(lefuScaleProvider),
      bottleVolumeMl: double.tryParse(_bottleVolume.text),
    );
    _capture.addListener(_captured);
    _bottleVolume.addListener(_volumeChanged);

    if (widget.prefillBarcode != null) _barcodeChecked = true;
    if (widget.initialMode != null) _step = 1;
    if (widget.catalogueProductId != null) _loadCatalogue();
  }

  void _captured() {
    if (_manualFallback) return;
    final empty = _capture.emptyWeight?.toString() ?? '';
    final full = _capture.fullWeight?.toString() ?? '';
    if (_emptyWeight.text != empty) _emptyWeight.text = empty;
    if (_fullWeight.text != full) _fullWeight.text = full;
  }

  void _volumeChanged() {
    _capture.setBottleVolumeMl(double.tryParse(_bottleVolume.text));
    _capture.reset();
    _emptyWeight.clear();
    _fullWeight.clear();
  }

  void _useManual(bool value) {
    _capture.reset();
    setState(() {
      _manualFallback = value;
      _usingCatalogueReference = false;
      _emptyWeight.clear();
      _fullWeight.clear();
    });
  }

  void _refreshForm() {
    if (mounted) setState(() {});
  }

  bool get _manualReady =>
      bottleDensity(
            '',
            _emptyWeight.text,
            _fullWeight.text,
            _bottleVolume.text,
          ) !=
          null &&
      (double.tryParse(_emptyWeight.text) ?? -1) >= 0 &&
      (double.tryParse(_fullWeight.text) ?? 0) >
          (double.tryParse(_emptyWeight.text) ?? 0);

  Future<void> _loadCatalogue() async {
    setState(() {
      _catalogueLoading = true;
      _catalogueError = null;
    });
    try {
      final product = await ref
          .read(catalogueRepositoryProvider)
          .get(widget.catalogueProductId!);
      if (!mounted) return;
      _name.text = product['name'] as String;
      _category.text = product['category'] as String;
      _bottleVolume.text = product['bottleVolumeMl'].toString();
      _imageUrl.text = product['imageUrl'] as String? ?? '';
      _barcode.text = (product['barcodes'] as List).first['code'] as String;
      _barcodeChecked = true;
      final refEmpty = (product['referenceEmptyWeightG'] as num?)?.toDouble();
      final refDensity = (product['referenceLiquidDensityGPerMl'] as num?)
          ?.toDouble();
      final vol = (product['bottleVolumeMl'] as num?)?.toDouble() ?? 0;
      if (refEmpty != null &&
          refEmpty > 0 &&
          refDensity != null &&
          refDensity > 0 &&
          vol > 0) {
        _manualFallback = true;
        _usingCatalogueReference = true;
        _emptyWeight.text = refEmpty.toStringAsFixed(1);
        _fullWeight.text = (refEmpty + vol * refDensity).toStringAsFixed(1);
      }
      setState(() => _catalogueItem = product);
    } catch (_) {
      if (mounted) {
        setState(
          () => _catalogueError =
              'Unable to load the shared product. Retry before configuring it.',
        );
      }
    } finally {
      if (mounted) setState(() => _catalogueLoading = false);
    }
  }

  @override
  void dispose() {
    _capture.removeListener(_captured);
    _capture.dispose();
    for (final controller in [
      _name,
      _category,
      _barcode,
      _imageUrl,
      _emptyWeight,
      _fullWeight,
      _bottleVolume,
      _referenceTemperature,
      _standardPour,
      _toleranceMl,
      _tolerancePercent,
      _sellingPrice,
      _costPrice,
    ]) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _scanBarcode() async {
    final result = await Navigator.of(context).push<String>(
      MaterialPageRoute(builder: (_) => const BarcodeScannerScreen()),
    );
    if (result == null || !mounted) return;
    _barcode.text = result;
    await _checkBarcode(result);
  }

  Future<void> _checkBarcode(String barcode) async {
    final dio = ref.read(dioProvider);
    setState(() => _submitting = true);
    try {
      final existing = await lookupBarcode(dio, barcode);
      if (!mounted) return;
      if (existing != null) {
        final go = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('Product Found'),
            content: Text(
              '"${existing['name']}" already exists in the catalogue.\n\nDo you want to register a bottle for it instead?',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Keep editing'),
              ),
              ElevatedButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Register bottle'),
              ),
            ],
          ),
        );
        if (go == true && mounted) {
          context.pushReplacement(
            '/inventory/register-bottle?productId=${existing['id']}&productName=${Uri.encodeComponent(existing['name'] as String)}',
          );
          return;
        }
        _populateFromProduct(existing);
      }
      setState(() => _barcodeChecked = true);
    } catch (_) {
      setState(() => _barcodeChecked = true);
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  void _populateFromProduct(Map<String, dynamic> existing) {
    _name.text = existing['name'] as String? ?? '';
    _category.text = existing['category'] as String? ?? '';
    _imageUrl.text = existing['imageUrl'] as String? ?? '';
    _bottleVolume.text =
        (existing['bottleVolumeMl'] as num?)?.toString() ?? _bottleVolume.text;
    _referenceTemperature.text =
        (existing['referenceTemperatureC'] as num?)?.toString() ?? '';
    _standardPour.text =
        (existing['standardPourMl'] as num?)?.toString() ?? _standardPour.text;
    _toleranceMl.text =
        (existing['pourToleranceMl'] as num?)?.toString() ?? _toleranceMl.text;
    _tolerancePercent.text = existing['pourTolerancePercent'] is num
        ? ((existing['pourTolerancePercent'] as num) * 100).toString()
        : _tolerancePercent.text;
    _toleranceMode = normalizePourToleranceMode(existing['pourToleranceMode']);
    _emptyWeight.text = existing['emptyWeightG']?.toString() ?? '';
    _fullWeight.text = existing['fullWeightG']?.toString() ?? '';
    _sellingPrice.text = existing['sellingPricePerShot']?.toString() ?? '';
    _costPrice.text = existing['costPricePerBottle']?.toString() ?? '';
    _currency = existing['currency'] as String? ?? 'NGN';
  }

  bool _validateCurrentStep() {
    switch (_step) {
      case 0:
        return true;
      case 1:
        if (_name.text.trim().isEmpty || _category.text.trim().isEmpty) {
          _showError('Enter the product name and category first.');
          return false;
        }
        final bottleVolume = double.tryParse(_bottleVolume.text);
        if (bottleVolume == null || bottleVolume <= 0) {
          _showError('Enter a valid bottle size.');
          return false;
        }
        return true;
      case 2:
        if (!_positive(_standardPour.text) || !_positive(_sellingPrice.text)) {
          _showError('Enter the shot size and selling price.');
          return false;
        }
        final tolerancePercent = double.tryParse(_tolerancePercent.text);
        if (!_nonNegative(_toleranceMl.text) ||
            tolerancePercent == null ||
            tolerancePercent < 0 ||
            tolerancePercent > 100) {
          _showError('Enter a percentage between 0 and 100.');
          return false;
        }
        return true;
      case 3:
        if (!_manualReady || (!_manualFallback && !_capture.complete)) {
          _showError(
            'Measure and accept the empty and full bottle weights first.',
          );
          return false;
        }
        final density = bottleDensity(
          '',
          _emptyWeight.text,
          _fullWeight.text,
          _bottleVolume.text,
        );
        if (density == null || density < 0.70 || density > 1.40) {
          _showError(
            'Full bottle weight looks out of range. Include both the empty bottle and the liquid (for example, ~1,170 g for a 700 ml bottle with a 510 g empty bottle).',
          );
          return false;
        }
        return true;
      default:
        return true;
    }
  }

  Map<String, dynamic> _buildBasePayload() {
    return {
      if (widget.catalogueProductId != null)
        'catalogueProductId': widget.catalogueProductId,
      'name': _name.text.trim(),
      'category': _category.text.trim(),
      'barcode': _barcode.text.trim().isEmpty ? null : _barcode.text.trim(),
      'imageUrl': _imageUrl.text.trim().isEmpty ? null : _imageUrl.text.trim(),
      'bottleVolumeMl': double.parse(_bottleVolume.text),
      'liquidDensityGPerMl': bottleDensity(
        '',
        _emptyWeight.text,
        _fullWeight.text,
        _bottleVolume.text,
      )!,
      'referenceTemperatureC': _referenceTemperature.text.trim().isEmpty
          ? null
          : double.parse(_referenceTemperature.text),
      'standardPourMl': double.parse(_standardPour.text),
      'pourToleranceMode': pourToleranceModeToApiValue(_toleranceMode),
      'pourToleranceMl': double.parse(_toleranceMl.text),
      'pourTolerancePercent': double.parse(_tolerancePercent.text) / 100,
      'sellingPricePerShot': double.parse(_sellingPrice.text),
      'costPricePerBottle': _costPrice.text.trim().isEmpty
          ? null
          : double.parse(_costPrice.text),
      'currency': _currency,
    };
  }

  Future<void> _save() async {
    if (!_validateCurrentStep()) return;
    setState(() => _submitting = true);
    try {
      final dio = ref.read(dioProvider);
      final product = await createProduct(dio, {
        ..._buildBasePayload(),
        'emptyWeightG': double.parse(_emptyWeight.text),
        'fullWeightG': double.parse(_fullWeight.text),
      });
      if (!mounted) return;
      if (widget.catalogueProductId != null) {
        context.pop(product);
      } else {
        await _offerRegisterBottle(product);
      }
    } on DioException catch (e) {
      _showError(_extractErrorMessage(e));
    } catch (e) {
      _showError(e.toString());
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  Future<void> _offerRegisterBottle(Map<String, dynamic> product) async {
    final register = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Product Created'),
        content: Text(
          '"${product['name']}" is ready. Would you like to register a bottle for it now?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Not now'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Register bottle'),
          ),
        ],
      ),
    );

    if (!mounted) return;
    if (register == true) {
      final query = {
        'productId': product['id']?.toString(),
        'productName': product['name']?.toString(),
        'venueId': _selectedVenueId,
        'venueName': _selectedVenueName,
        'deviceId': _selectedDeviceId,
        'deviceName': _selectedDeviceName,
      }..removeWhere((key, value) => value == null || value.isEmpty);
      context.pushReplacement(
        Uri(
          path: '/inventory/register-bottle',
          queryParameters: query,
        ).toString(),
      );
    } else {
      context.pop();
    }
  }

  void _nextStep() {
    if (!_validateCurrentStep()) return;
    setState(() => _step = (_step + 1).clamp(0, 3));
  }

  void _previousStep() {
    setState(() => _step = (_step - 1).clamp(0, 3));
  }

  void _showError(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), backgroundColor: context.pm.danger),
    );
  }

  bool _positive(String value) => (double.tryParse(value) ?? 0) > 0;
  bool _nonNegative(String value) => (double.tryParse(value) ?? -1) >= 0;

  String _extractErrorMessage(DioException error) {
    final data = error.response?.data;
    if (data is Map && (data['detail'] ?? data['title']) is String) {
      return (data['detail'] ?? data['title']) as String;
    }
    if (data is Map<String, dynamic> && data['message'] is String) {
      return data['message'] as String;
    }
    return error.message ?? 'Request failed';
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(lefuScaleProvider);
    if (_catalogueLoading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (_catalogueError != null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Set up library product')),
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(_catalogueError!),
              TextButton(onPressed: _loadCatalogue, child: const Text('Retry')),
            ],
          ),
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('Add product'),
        actions: const [
          HelpIconButton(
            title: 'Calibration help',
            points: _calibrationHelpPoints,
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            _StepHeader(step: _step),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.all(20),
                children: [
                  if (_catalogueItem != null)
                    CatalogueImage(data: _catalogueItem!),
                  switch (_step) {
                    0 => _buildSetupChoice(),
                    1 => _buildDetailsStep(),
                    2 => _buildShotAndPriceStep(),
                    _ => _buildBottleStep(),
                  },
                ],
              ),
            ),
            _FooterActions(
              step: _step,
              isSaving: _submitting,
              canGoBack: _step > 0,
              isFinalStep: _step == 3,
              onBack: _previousStep,
              onNext: _nextStep,
              canSave: _manualReady && (_manualFallback || _capture.complete),
              onSave: _save,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSetupChoice() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text('Before you start', style: PmText.headline),
      const SizedBox(height: 12),
      const Text(
        'Have an empty, dry bottle and a full bottle of the same size ready, with the same cap or pourer.',
      ),
    ],
  );

  Widget _buildDetailsStep() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Product details', style: PmText.headline),
        const SizedBox(height: 20),
        Row(
          children: [
            Expanded(
              child: TextFormField(
                controller: _barcode,
                readOnly: widget.catalogueProductId != null,
                decoration: const InputDecoration(
                  labelText: 'Barcode (optional)',
                  hintText: 'Scan or enter manually',
                  prefixIcon: Icon(Icons.qr_code),
                ),
                keyboardType: TextInputType.number,
                onChanged: (value) {
                  if (value.isNotEmpty) {
                    setState(() => _barcodeChecked = false);
                  }
                },
              ),
            ),
            const SizedBox(width: 8),
            IconButton.filled(
              style: IconButton.styleFrom(
                backgroundColor: context.pm.action,
                foregroundColor: context.pm.onAction,
              ),
              icon: const Icon(Icons.barcode_reader),
              onPressed: _submitting || widget.catalogueProductId != null
                  ? null
                  : _scanBarcode,
              tooltip: 'Scan barcode',
            ),
            if (!_barcodeChecked && _barcode.text.isNotEmpty)
              IconButton(
                tooltip: 'Check barcode',
                icon: const Icon(Icons.search),
                onPressed: _submitting
                    ? null
                    : () => _checkBarcode(_barcode.text),
              ),
          ],
        ),
        const SizedBox(height: 16),
        _Field(
          label: 'Product name',
          controller: _name,
          readOnly: widget.catalogueProductId != null,
          hint: 'e.g. Jack Daniel\'s',
        ),
        _Field(
          label: 'Category',
          controller: _category,
          readOnly: widget.catalogueProductId != null,
          hint: 'e.g. Whiskey',
        ),
        _Field(
          label: 'Bottle size (ml)',
          controller: _bottleVolume,
          readOnly: widget.catalogueProductId != null,
          hint: 'Size printed on label',
          numeric: true,
        ),
        if (widget.catalogueProductId == null)
          ExpansionTile(
            tilePadding: EdgeInsets.zero,
            title: const Text('Optional image link'),
            children: [
              TextFormField(
                controller: _imageUrl,
                decoration: const InputDecoration(
                  labelText: 'Product image URL',
                  hintText: 'https://.../bottle.jpg',
                  prefixIcon: Icon(Icons.image_outlined),
                ),
                keyboardType: TextInputType.url,
              ),
            ],
          ),
      ],
    );
  }

  Widget _buildShotAndPriceStep() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Pricing and serving size', style: PmText.headline),
        const SizedBox(height: 16),
        _Field(
          label: 'Standard shot (ml)',
          controller: _standardPour,
          hint: 'e.g. 25',
          numeric: true,
        ),
        DropdownButtonFormField<String>(
          initialValue: _currency,
          decoration: const InputDecoration(labelText: 'Currency'),
          items: const [
            'NGN',
            'USD',
            'GBP',
            'EUR',
            'ZAR',
          ].map((c) => DropdownMenuItem(value: c, child: Text(c))).toList(),
          onChanged: (value) => setState(() => _currency = value!),
        ),
        const SizedBox(height: 14),
        _Field(
          label: 'Selling price / shot',
          controller: _sellingPrice,
          hint: 'Enter your selling price',
          numeric: true,
        ),
        _Field(
          label: 'Cost / bottle (optional)',
          controller: _costPrice,
          hint: 'Enter your purchase cost',
          numeric: true,
        ),
        ExpansionTile(
          tilePadding: EdgeInsets.zero,
          title: const Text('Advanced pour settings'),
          children: [
            const SizedBox(height: 8),
            DropdownButtonFormField<String>(
              initialValue: _toleranceMode,
              decoration: const InputDecoration(
                labelText: 'Allowed pour range uses',
              ),
              items: const [
                DropdownMenuItem(value: 'Hybrid', child: Text('Both ml and %')),
                DropdownMenuItem(value: 'FixedMl', child: Text('Only ml')),
                DropdownMenuItem(value: 'Percentage', child: Text('Only %')),
              ],
              onChanged: (v) => setState(() => _toleranceMode = v!),
            ),
            const SizedBox(height: 12),
            _Field(
              label: 'Allowed pour range (ml)',
              controller: _toleranceMl,
              hint: 'Enter ml',
              numeric: true,
            ),
            _Field(
              label: 'Allowed pour range (%)',
              controller: _tolerancePercent,
              hint: 'Enter percent',
              numeric: true,
            ),
            _Field(
              label: 'Reference temperature (C, optional)',
              controller: _referenceTemperature,
              hint: 'Measured temperature',
              numeric: true,
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildBottleStep() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text('Calibrate bottle on scale', style: PmText.headline),
      const SizedBox(height: 12),
      if (!_manualFallback) ...[
        ProductCalibrationPanel(capture: _capture, locked: _submitting),
        TextButton(
          onPressed: _submitting ? null : () => _useManual(true),
          child: const Text('Enter measured weights manually instead'),
        ),
      ] else ...[
        Text(
          _usingCatalogueReference
              ? 'Catalogue reference weights. Full weight is calculated; use the scale to verify.'
              : 'Enter the actual empty and full bottle weights in grams.',
        ),
        const SizedBox(height: 12),
        _Field(
          label: 'Empty bottle weight (g)',
          controller: _emptyWeight,
          hint: 'Measured grams',
          numeric: true,
        ),
        _Field(
          label: 'Full bottle weight (g)',
          controller: _fullWeight,
          hint: 'Measured grams',
          numeric: true,
        ),
        TextButton(
          onPressed: _submitting ? null : () => _useManual(false),
          child: const Text('Use Bluetooth scale instead'),
        ),
      ],
      const SizedBox(height: 16),
      _SummaryCard(
        title: _manualReady ? 'Ready to save' : 'Weights needed',
        lines: [
          '${_name.text} · ${_bottleVolume.text} ml bottle',
          '${_standardPour.text} ml shot · $_currency ${_sellingPrice.text} / shot',
        ],
      ),
    ],
  );
}

class _StepHeader extends StatelessWidget {
  const _StepHeader({required this.step});

  final int step;

  @override
  Widget build(BuildContext context) {
    const labels = [
      "Setup method",
      "Product details",
      "Shot and price",
      "Bottle setup",
    ];

    return Container(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
      decoration: BoxDecoration(
        color: context.pm.surface,
        border: Border(bottom: BorderSide(color: context.pm.border)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            "Step ${step + 1} of ${labels.length}",
            style: PmText.bodySm.copyWith(color: context.pm.inkMuted),
          ),
          const SizedBox(height: 4),
          Text(labels[step], style: PmText.subtitle),
          const SizedBox(height: 12),
          ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: LinearProgressIndicator(
              value: (step + 1) / labels.length,
              minHeight: 8,
              backgroundColor: context.pm.border,
              valueColor: AlwaysStoppedAnimation<Color>(
                context.pm.action,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _FooterActions extends StatelessWidget {
  const _FooterActions({
    required this.step,
    required this.isSaving,
    required this.canGoBack,
    required this.isFinalStep,
    required this.onBack,
    required this.onNext,
    required this.onSave,
    required this.canSave,
  });

  final int step;
  final bool isSaving;
  final bool canGoBack;
  final bool isFinalStep;
  final VoidCallback onBack;
  final VoidCallback onNext;
  final VoidCallback onSave;
  final bool canSave;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
      decoration: BoxDecoration(
        color: context.pm.surface,
        border: Border(top: BorderSide(color: context.pm.border)),
      ),
      child: Row(
        children: [
          if (canGoBack)
            Expanded(
              child: OutlinedButton(
                onPressed: isSaving ? null : onBack,
                child: const Text('Back'),
              ),
            ),
          if (canGoBack) const SizedBox(width: 12),
          Expanded(
            child: ElevatedButton(
              onPressed: isSaving || (isFinalStep && !canSave)
                  ? null
                  : (isFinalStep ? onSave : onNext),
              child: isSaving
                  ? SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: context.pm.onAction,
                      ),
                    )
                  : Text(isFinalStep ? 'Save product' : 'Continue'),
            ),
          ),
        ],
      ),
    );
  }
}

class _SummaryCard extends StatelessWidget {
  const _SummaryCard({required this.title, required this.lines});

  final String title;
  final List<String> lines;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: context.pm.surfaceSunken,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: PmText.subtitle),
          const SizedBox(height: 10),
          for (final line in lines) ...[
            Text(line, style: PmText.bodySm.copyWith(color: context.pm.inkMuted)),
            const SizedBox(height: 4),
          ],
        ],
      ),
    );
  }
}

class _Field extends StatelessWidget {
  const _Field({
    required this.label,
    required this.controller,
    this.hint,
    this.numeric = false,
    this.readOnly = false,
  });

  final String label;
  final TextEditingController controller;
  final String? hint;
  final bool numeric;
  final bool readOnly;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: PmText.bodySm.copyWith(color: context.pm.inkMuted)),
          const SizedBox(height: 6),
          TextFormField(
            key: ValueKey(label),
            controller: controller,
            readOnly: readOnly,
            decoration: InputDecoration(hintText: hint),
            keyboardType: numeric
                ? const TextInputType.numberWithOptions(decimal: true)
                : TextInputType.text,
          ),
        ],
      ),
    );
  }
}
