import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../inventory/providers/inventory_provider.dart';
import '../../receiving/data/receiving_repository.dart';
import '../../stocktaking/data/stocktake_repository.dart';
import '../data/catalogue_repository.dart';
import 'catalogue_image.dart';

class CatalogueScreen extends ConsumerStatefulWidget {
  const CatalogueScreen(
      {super.key, this.initialBarcode, this.selectForReceiving = false});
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
    final product = await context.push<Map<String, dynamic>>(Uri(
        path: '/inventory/add-product',
        queryParameters: {
          'catalogueId': item['id'] as String,
          'mode': 'manual'
        }).toString());
    if (!mounted || product == null) return;
    ref.invalidate(productsListProvider);
    final selected = {...item, 'businessProductId': product['id']};
    if (widget.selectForReceiving) {
      Navigator.pop(context, selected);
      return;
    }
    setState(() => _items =
        _items.map((p) => p['id'] == item['id'] ? selected : p).toList());
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar:
            AppBar(title: const Text('PourMetrics liquor library'), actions: [
          if (_admin)
            TextButton(
                onPressed: _loading
                    ? null
                    : () => context.push('/inventory/add-product?mode=manual'),
                child: const Text('Add manually'))
        ]),
        body: Column(children: [
          Padding(
              padding: const EdgeInsets.all(16),
              child: Column(children: [
                const Text(
                    'Start with common liquor brands selected for Nigerian venues. Confirm the exact bottle size and label. Your business keeps its own pricing and calibration.'),
                TextField(
                    controller: _search,
                    decoration: InputDecoration(
                        labelText: 'Search brand or product',
                        suffixIcon: IconButton(
                            tooltip: 'Search library',
                            onPressed: _loading ? null : () => _load(),
                            icon: const Icon(Icons.search))),
                    onSubmitted: (_) => _load()),
                if (_notice != null) Text(_notice!),
                if (_error != null)
                  Text(_error!, key: const Key('catalogue-error')),
              ])),
          if (_loading) const LinearProgressIndicator(),
          Expanded(
              child: ListView(padding: const EdgeInsets.all(16), children: [
            if (!_loading && _items.isEmpty)
              const Text(
                  'No matching shared products. A business admin can use manual product setup for a missing item.'),
            ..._items.map((p) => Card(
                child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          CatalogueImage(data: p),
                          Text(p['name'] as String,
                              style: Theme.of(context).textTheme.titleMedium),
                          Text(
                              '${p['brand']} · ${p['bottleVolumeMl']} ml · ${p['category']}'),
                          if (p['isCurated'] != true)
                            const Text(
                                'Community record — verify the bottle label and size.'),
                          Text(
                              'Barcodes: ${objects(p['barcodes']).map((b) => b['code']).join(', ')}'),
                          Text(
                              'Data: ${p['dataSource']} · ${p['dataLicence']}'),
                          if (p['businessProductId'] != null)
                            FilledButton(
                                onPressed: _loading
                                    ? null
                                    : () {
                                        if (widget.selectForReceiving) {
                                          Navigator.pop(context, p);
                                        } else {
                                          context.push(
                                              '/inventory/product/${p['businessProductId']}');
                                        }
                                      },
                                child: Text(widget.selectForReceiving
                                    ? 'Use this product'
                                    : 'View business product'))
                          else if (_admin)
                            FilledButton(
                                onPressed:
                                    _loading ? null : () => _configure(p),
                                child: const Text('Set up for this business'))
                          else
                            const Text(
                                'A business admin needs to set up pricing and calibration before this product can be received.'),
                        ])))),
            if (_more)
              OutlinedButton(
                  onPressed: _loading ? null : () => _load(next: true),
                  child: const Text('Load more')),
          ])),
        ]),
      );
}
