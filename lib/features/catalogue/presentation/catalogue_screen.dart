import 'package:flutter/material.dart';
import '../../../core/ui/ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../core/widgets/ux_helpers.dart';
import '../../inventory/providers/inventory_provider.dart';
import '../../receiving/data/receiving_repository.dart';
import '../../stocktaking/data/stocktake_repository.dart';
import '../data/catalogue_repository.dart';
import 'catalogue_image.dart';

const _catalogueHelpPoints = [
  'Search the shared liquor library to add common bottle brands quickly.',
  'Always verify the exact bottle size and label before selecting.',
  'Your venue pricing and measured bottle weights stay private to your business.',
];

class CatalogueScreen extends ConsumerStatefulWidget {
  const CatalogueScreen({
    super.key,
    this.initialBarcode,
    this.selectForReceiving = false,
  });
  final String? initialBarcode;
  final bool selectForReceiving;
  @override
  ConsumerState<CatalogueScreen> createState() => _CatalogueState();
}

class _CatalogueState extends ConsumerState<CatalogueScreen> {
  final _search = TextEditingController();
  List<Map<String, dynamic>> _items = [];
  bool _loading = true, _more = false, _admin = false;
  int _page = 1;
  String? _error, _notice;

  @override
  void initState() {
    super.initState();
    _load(first: true);
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _load({bool first = false, bool next = false}) async {
    setState(() {
      _loading = true;
      _error = null;
    });
    final repo = ref.read(catalogueRepositoryProvider);
    try {
      if (first) {
        final role = await repo.role();
        _admin = role == 'Admin' || role == 'SuperAdmin';
        if (widget.initialBarcode != null) {
          final match = await repo.barcode(widget.initialBarcode!);
          if (match != null) {
            if (mounted) {
              setState(() {
                _items = [match];
                _more = false;
              });
            }
            return;
          }
          _notice =
              'No exact barcode match. Search the library by product name and check the bottle size.';
        }
      }
      final page = next ? _page + 1 : 1;
      final result = await repo.search(_search.text.trim(), page: page);
      if (mounted) {
        setState(() {
          _items = next
              ? [..._items, ...objects(result['items'])]
              : objects(result['items']);
          _page = page;
          _more = result['hasMore'] == true;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = receivingError(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _configure(Map<String, dynamic> item) async {
    final product = await context.push<Map<String, dynamic>>(
      Uri(
        path: '/inventory/add-product',
        queryParameters: {
          'catalogueId': item['id'] as String,
          'mode': 'manual'
        },
      ).toString(),
    );
    if (!mounted || product == null) return;
    ref.invalidate(productsListProvider);
    final selected = {...item, 'businessProductId': product['id']};
    if (widget.selectForReceiving) {
      Navigator.pop(context, selected);
      return;
    }
    setState(
      () => _items =
          _items.map((p) => p['id'] == item['id'] ? selected : p).toList(),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          title: const Text('Liquor library'),
          actions: [
            const HelpIconButton(
              title: 'Liquor library help',
              points: _catalogueHelpPoints,
            ),
            if (_admin)
              PopupMenuButton<String>(
                tooltip: 'More options',
                enabled: !_loading,
                onSelected: (_) =>
                    context.push('/inventory/add-product?mode=manual'),
                itemBuilder: (_) => const [
                  PopupMenuItem(
                      value: 'manual', child: Text('Add product manually')),
                ],
              ),
          ],
        ),
        body: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextField(
                    controller: _search,
                    decoration: InputDecoration(
                      labelText: 'Search brand or product',
                      suffixIcon: IconButton(
                        tooltip: 'Search library',
                        onPressed: _loading ? null : () => _load(),
                        icon: const Icon(Icons.search),
                      ),
                    ),
                    onSubmitted: (_) => _load(),
                  ),
                  if (_notice != null) NoticeBanner(message: _notice!),
                  if (_error != null)
                    InlineErrorBanner(
                      message: _error!,
                      textKey: const Key('catalogue-error'),
                    ),
                ],
              ),
            ),
            if (_loading) const LinearProgressIndicator(),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  if (!_loading && _items.isEmpty)
                    const PmEmptyState(
                      title: 'Not in the catalogue',
                      message:
                          'Try the brand name, or ask a business admin to add the product by hand.',
                      icon: Icons.search_off,
                    ),
                  ..._items.map((p) {
                    final barcodes = objects(
                      p['barcodes'],
                    ).map((b) => '${b['code']}').join(', ');
                    return Padding(
                      padding: const EdgeInsets.only(bottom: PmSpace.s3),
                      child: PmCard(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                SizedBox(
                                  width: 88,
                                  child: CatalogueImage(data: p, height: 88),
                                ),
                                const SizedBox(width: PmSpace.s3),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(p['name'] as String,
                                          style: PmText.subtitle),
                                      const SizedBox(height: PmSpace.s1),
                                      Text(
                                        [
                                          '${p['brand'] ?? ''}',
                                          if (p['bottleVolumeMl'] != null)
                                            PmFormat.ml(
                                                p['bottleVolumeMl'] as num),
                                          '${p['category'] ?? ''}',
                                        ]
                                            .where((v) => v.isNotEmpty)
                                            .join(' · '),
                                        style: PmText.bodySm.copyWith(
                                            color: context.pm.inkMuted),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                            if (p['isCurated'] != true)
                              const NoticeBanner(
                                message:
                                    'Community record — verify the bottle label and size.',
                              ),
                            const SizedBox(height: 10),
                            Row(
                              children: [
                                Expanded(
                                  child: p['businessProductId'] != null &&
                                          widget.selectForReceiving
                                      ? FilledButton(
                                          onPressed: _loading
                                              ? null
                                              : () {
                                                  if (widget
                                                      .selectForReceiving) {
                                                    Navigator.pop(context, p);
                                                  } else {
                                                    context.push(
                                                      '/inventory/product/${p['businessProductId']}',
                                                    );
                                                  }
                                                },
                                          child: const Text('Use this product'),
                                        )
                                      : p['businessProductId'] != null
                                          ? OutlinedButton(
                                              onPressed: () => context.push(
                                                '/inventory/product/${p['businessProductId']}',
                                              ),
                                              child:
                                                  const Text('Open in Stock'),
                                            )
                                          : _admin
                                              ? OutlinedButton(
                                                  onPressed: _loading
                                                      ? null
                                                      : () => _configure(p),
                                                  child: const Text(
                                                    'Set up for this business',
                                                  ),
                                                )
                                              : const Text(
                                                  'A business admin needs to set up pricing and weights before receiving.',
                                                ),
                                ),
                                IconButton(
                                  tooltip: 'Product details',
                                  icon: const Icon(Icons.info_outline),
                                  onPressed: () => showDetailsDialog(
                                    context,
                                    title: p['name'] as String,
                                    details: [
                                      ('Brand', '${p['brand']}'),
                                      (
                                        'Bottle size',
                                        '${p['bottleVolumeMl']} ml'
                                      ),
                                      if (barcodes.isNotEmpty)
                                        ('Barcodes', barcodes),
                                      (
                                        'Source',
                                        '${p['dataSource']} · ${p['dataLicence']}',
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    );
                  }),
                  if (_more)
                    OutlinedButton(
                      onPressed: _loading ? null : () => _load(next: true),
                      child: const Text('Load more'),
                    ),
                ],
              ),
            ),
          ],
        ),
      );
}
