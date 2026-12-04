import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/constants/app_text_styles.dart';
import '../../../core/utils/money.dart';
import '../../../core/widgets/error_view.dart';
import '../../../core/widgets/bottle_fill_widget.dart';
import '../../../core/widgets/pour_loading_indicator.dart';
import '../../auth/providers/permissions_provider.dart';
import '../../receiving/data/receiving_repository.dart';
import '../../stocktaking/providers/monitoring_provider.dart';
import '../providers/inventory_provider.dart';

enum _BottleFilter { all, stockroom, bar, onCoaster, low }

enum _ProductFilter { all, ready, needsSetup }

class InventoryScreen extends ConsumerStatefulWidget {
  const InventoryScreen({super.key});

  @override
  ConsumerState<InventoryScreen> createState() => _InventoryScreenState();
}

class _InventoryScreenState extends ConsumerState<InventoryScreen> {
  _BottleFilter _bottleFilter = _BottleFilter.all;
  _ProductFilter _productFilter = _ProductFilter.all;

  @override
  Widget build(BuildContext context) {
    final receiving = ref.watch(receivingAccessProvider).valueOrNull;
    final access = ref.watch(monitoringAccessProvider).valueOrNull;
    final qrTracking = access?.qrTracking == true;
    final continuous = access?.continuous == true;
    final canReceive =
        receiving?['canReceive'] == true && ref.can('stock.receive');
    final canControls = [
      'stock.receive',
      'deliveries.view',
      'deliveries.manage',
      'deliveries.approve',
      'receiving.exceptions.approve',
      if (qrTracking) ...['qr.view', 'qr.issue', 'qr.print'],
    ].any(ref.can);

    final tracked = qrTracking || continuous;
    final products = _ProductsBody(
      filter: _productFilter,
      onFilterChanged: (filter) => setState(() => _productFilter = filter),
    );
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Stock'),
          bottom: tracked
              ? const TabBar(
                  tabs: [
                    Tab(text: 'Products'),
                    Tab(text: 'Bottles'),
                  ],
                )
              : null,
          actions: [
            if (ref.can('inventory.configure'))
              TextButton.icon(
                onPressed: () => context.push('/inventory/catalogue'),
                icon: const Icon(Icons.add, size: 18),
                label: const Text('Add product'),
              ),
            IconButton(
              icon: const Icon(Icons.refresh),
              tooltip: 'Refresh stock',
              onPressed: () {
                ref.invalidate(receivingAccessProvider);
                ref.invalidate(stockOnHandProvider);
                if (tracked) ref.read(bottlesListProvider.notifier).refresh();
                ref.read(productsListProvider.notifier).refresh();
              },
            ),
            PopupMenuButton<String>(
              tooltip: 'Stock tools',
              onSelected: (route) => context.push(route),
              itemBuilder: (_) => [
                const PopupMenuItem(
                  value: '/inventory/catalogue',
                  child: Text('Liquor catalogue'),
                ),
                if (canControls)
                  PopupMenuItem(
                    value: '/inventory/stock-controls',
                    child: Text(
                      qrTracking ? 'Deliveries & QR labels' : 'Deliveries',
                    ),
                  ),
                if (ref.can('tare.measure'))
                  const PopupMenuItem(
                    value: '/inventory/empty-bottle-weight',
                    child: Text('Empty bottle weight'),
                  ),
                if (ref.can('stock.move') || ref.can('venues.manage'))
                  const PopupMenuItem(
                    value: '/inventory/stock-areas',
                    child: Text('Stock areas'),
                  ),
                if ((qrTracking || continuous) && ref.can('labels.manage'))
                  const PopupMenuItem(
                    value: '/inventory/rfid-tags',
                    child: Text('RFID tags'),
                  ),
                if (receiving?['canManagePermissions'] == true)
                  const PopupMenuItem(
                    value: '/inventory/receiving-permissions',
                    child: Text('Receiving access'),
                  ),
              ],
            ),
          ],
        ),
        floatingActionButton: canReceive
            ? FloatingActionButton.extended(
                onPressed: () => context.push('/inventory/receive-stock'),
                backgroundColor: AppColors.primaryDark,
                foregroundColor: Colors.white,
                icon: const Icon(Icons.add_box_outlined),
                label: const Text('Receive stock'),
              )
            : null,
        body: tracked
            ? TabBarView(
                children: [
                  products,
                  _BottlesTab(
                    filter: _bottleFilter,
                    onFilterChanged: (filter) =>
                        setState(() => _bottleFilter = filter),
                    canReceive: canReceive,
                  ),
                ],
              )
            : products,
      ),
    );
  }
}

class _BottlesTab extends ConsumerWidget {
  const _BottlesTab({
    required this.filter,
    required this.canReceive,
    required this.onFilterChanged,
  });

  final _BottleFilter filter;
  final bool canReceive;
  final ValueChanged<_BottleFilter> onFilterChanged;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(bottlesListProvider);
    return async.when(
      loading: () => Center(child: PourLoadingIndicator()),
      error: (e, _) => ErrorView(
        message: 'Could not load bottles. Check your connection and try again.',
        onRetry: () => ref.read(bottlesListProvider.notifier).refresh(),
      ),
      data: (bottles) {
        final filtered = _filterBottles(bottles.cast<Map<String, dynamic>>());
        return Column(
          children: [
            _FilterBar<_BottleFilter>(
              value: filter,
              options: const [
                (_BottleFilter.all, 'All'),
                (_BottleFilter.stockroom, 'Stockroom'),
                (_BottleFilter.bar, 'Bar'),
                (_BottleFilter.onCoaster, 'On Coaster'),
                (_BottleFilter.low, 'Low'),
              ],
              onChanged: onFilterChanged,
            ),
            Expanded(
              child: RefreshIndicator(
                onRefresh: () =>
                    ref.read(bottlesListProvider.notifier).refresh(),
                child: filtered.isEmpty
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                'No bottles match this view',
                                style: AppTextStyles.body,
                              ),
                              if (canReceive) ...[
                                const SizedBox(height: 12),
                                OutlinedButton(
                                  onPressed: () =>
                                      context.push('/inventory/receive-stock'),
                                  child: const Text('Receive stock'),
                                ),
                              ],
                            ],
                          ),
                        ),
                      )
                    : ListView.builder(
                        padding: const EdgeInsets.fromLTRB(12, 12, 12, 88),
                        itemCount: filtered.length,
                        itemBuilder: (_, i) => _BottleTile(data: filtered[i]),
                      ),
              ),
            ),
          ],
        );
      },
    );
  }

  List<Map<String, dynamic>> _filterBottles(
    List<Map<String, dynamic>> bottles,
  ) {
    switch (filter) {
      case _BottleFilter.low:
        return bottles.where((b) {
          final weight = (b['currentWeightG'] as num?)?.toDouble() ?? 0;
          final full = (b['fullWeightG'] as num?)?.toDouble() ?? 1;
          final empty = (b['emptyWeightG'] as num?)?.toDouble() ?? 0;
          final pct = full > empty ? (weight - empty) / (full - empty) : 0;
          return pct <= 0.2;
        }).toList();
      case _BottleFilter.stockroom:
        return bottles.where((b) => b['location'] == 'Stockroom').toList();
      case _BottleFilter.bar:
        return bottles.where((b) => b['location'] == 'Bar').toList();
      case _BottleFilter.onCoaster:
        return bottles
            .where(
              (b) =>
                  b['location'] == 'OnCoaster' ||
                  b['location'] == 'TableService',
            )
            .toList();
      case _BottleFilter.all:
        return bottles;
    }
  }
}

class _BottleTile extends ConsumerWidget {
  const _BottleTile({required this.data});

  final Map<String, dynamic> data;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final id = data['id'] as String? ?? '';
    final product = data['productName'] as String? ?? 'Unknown';
    final venue = data['venueName'] as String? ?? '';
    final coaster = data['coasterName'] as String?;
    final location = data['location'] as String? ?? 'Bar';
    final weightG = (data['currentWeightG'] as num?)?.toDouble() ?? 0;
    final fullG = (data['fullWeightG'] as num?)?.toDouble() ?? 1;
    final emptyG = (data['emptyWeightG'] as num?)?.toDouble() ?? 0;
    final isRetired = data['isRetired'] as bool? ?? false;

    final fillPct = fullG > emptyG
        ? ((weightG - emptyG) / (fullG - emptyG)).clamp(0.0, 1.0)
        : 0.0;
    final isLow = fillPct <= 0.2;

    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => context.push('/inventory/bottle/$id'),
        onLongPress: isRetired || !ref.can('stock.move')
            ? null
            : () => _showMovementSheet(context, ref, id, location, coaster),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              BottleFillWidget(
                width: 32,
                height: 72,
                fillPercent: fillPct,
                isRetired: isRetired,
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(product, style: AppTextStyles.title),
                        ),
                        if (isRetired)
                          const _StatusChip(
                            label: 'Retired',
                            color: AppColors.error,
                          )
                        else if (isLow)
                          const _StatusChip(
                            label: 'Low',
                            color: AppColors.warning,
                          ),
                      ],
                    ),
                    if (venue.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(venue, style: AppTextStyles.caption),
                    ],
                    const SizedBox(height: 6),
                    _LocationBadge(location: location, coasterName: coaster),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              const Icon(Icons.chevron_right, color: AppColors.textMuted),
            ],
          ),
        ),
      ),
    );
  }

  void _showMovementSheet(
    BuildContext context,
    WidgetRef ref,
    String id,
    String location,
    String? coasterName,
  ) {
    if (location == 'OnCoaster' || location == 'TableService') {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'This bottle is on a coaster. Lift it off the coaster to move it manually.',
          ),
        ),
      );
      return;
    }

    showModalBottomSheet<void>(
      context: context,
      builder: (sheetContext) {
        Future<void> run(Future<void> Function() action, String ok) async {
          Navigator.pop(sheetContext);
          try {
            await action();
            if (context.mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text(ok), backgroundColor: AppColors.success),
              );
            }
          } catch (_) {
            if (context.mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text(
                    'Could not move bottle. Check your connection and try again.',
                  ),
                  backgroundColor: AppColors.error,
                ),
              );
            }
          }
        }

        final notifier = ref.read(bottlesListProvider.notifier);
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (location == 'Stockroom')
                ListTile(
                  leading: const Icon(Icons.local_bar_outlined),
                  title: const Text('Move to Bar'),
                  onTap: () => run(
                    () => notifier.moveBottleLocation(id, 'Bar'),
                    'Moved to Bar.',
                  ),
                ),
              if (location == 'Bar') ...[
                ListTile(
                  leading: const Icon(Icons.inventory_2_outlined),
                  title: const Text('Move to Stockroom'),
                  onTap: () => run(
                    () => notifier.moveBottleLocation(id, 'Stockroom'),
                    'Moved to Stockroom.',
                  ),
                ),
                ListTile(
                  leading: const Icon(Icons.sensors),
                  title: const Text('Assign to Coaster'),
                  subtitle: const Text(
                    'Place the bottle on the coaster to begin tracking',
                  ),
                  onTap: () {
                    Navigator.pop(sheetContext);
                    context.push('/inventory/bottle/$id');
                  },
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}

class _LocationBadge extends StatelessWidget {
  const _LocationBadge({required this.location, this.coasterName});

  final String location;
  final String? coasterName;

  @override
  Widget build(BuildContext context) {
    final (color, icon, label) = switch (location) {
      'Stockroom' => (
        AppColors.textMuted,
        Icons.inventory_2_outlined,
        'Stockroom',
      ),
      'OnCoaster' => (
        AppColors.success,
        Icons.sensors,
        coasterName ?? 'On coaster',
      ),
      'TableService' => (
        AppColors.warning,
        Icons.table_restaurant_outlined,
        coasterName ?? 'Table service',
      ),
      _ => (AppColors.info, Icons.local_bar_outlined, 'At bar'),
    };

    return Row(
      children: [
        Icon(icon, size: 13, color: color),
        const SizedBox(width: 4),
        Expanded(
          child: Text(
            label,
            style: AppTextStyles.caption.copyWith(color: color),
          ),
        ),
      ],
    );
  }
}

class _ProductsBody extends ConsumerWidget {
  const _ProductsBody({required this.filter, required this.onFilterChanged});

  final _ProductFilter filter;
  final ValueChanged<_ProductFilter> onFilterChanged;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(productsListProvider);
    final stockByProduct = ref.watch(stockOnHandProvider).valueOrNull ?? const {};
    return async.when(
      loading: () => Center(child: PourLoadingIndicator()),
      error: (e, _) => ErrorView(
        message:
            'Could not load products. Check your connection and try again.',
        onRetry: () {
          ref.invalidate(stockOnHandProvider);
          ref.read(productsListProvider.notifier).refresh();
        },
      ),
      data: (products) {
        final filtered = _filterProducts(products.cast<Map<String, dynamic>>());
        return Column(
          children: [
            _FilterBar<_ProductFilter>(
              value: filter,
              options: const [
                (_ProductFilter.all, 'All'),
                (_ProductFilter.ready, 'Ready'),
                (_ProductFilter.needsSetup, 'Needs setup'),
              ],
              onChanged: onFilterChanged,
            ),
            Expanded(
              child: RefreshIndicator(
                onRefresh: () async {
                  ref.invalidate(stockOnHandProvider);
                  await ref.read(productsListProvider.notifier).refresh();
                },
                child: filtered.isEmpty
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                'No products in this view',
                                style: AppTextStyles.body,
                              ),
                              const SizedBox(height: 12),
                              FilledButton.icon(
                                onPressed: () =>
                                    context.push('/inventory/catalogue'),
                                icon: const Icon(Icons.search),
                                label: const Text('Browse liquor catalogue'),
                              ),
                            ],
                          ),
                        ),
                      )
                    : ListView.builder(
                        padding: const EdgeInsets.fromLTRB(12, 12, 12, 88),
                        itemCount: filtered.length,
                        itemBuilder: (_, i) {
                          final product = filtered[i];
                          final productId = product['id'] as String? ?? '';
                          return _ProductTile(
                            data: product,
                            stock: stockByProduct[productId],
                          );
                        },
                      ),
              ),
            ),
          ],
        );
      },
    );
  }

  List<Map<String, dynamic>> _filterProducts(
    List<Map<String, dynamic>> products,
  ) {
    switch (filter) {
      case _ProductFilter.ready:
        return products.where(_isReady).toList();
      case _ProductFilter.needsSetup:
        return products.where((p) => !_isReady(p)).toList();
      case _ProductFilter.all:
        return products;
    }
  }

  bool _isReady(Map<String, dynamic> product) {
    final empty = (product['emptyWeightG'] as num?)?.toDouble() ?? 0;
    final full = (product['fullWeightG'] as num?)?.toDouble() ?? 0;
    final bottleVolume = (product['bottleVolumeMl'] as num?)?.toDouble() ?? 0;
    return empty > 0 && full > empty && bottleVolume > 0;
  }
}

class _ProductTile extends StatelessWidget {
  const _ProductTile({required this.data, this.stock});

  final Map<String, dynamic> data;
  final Map<String, dynamic>? stock;

  String _stockLabel() {
    final s = stock;
    if (s == null) return '0 in stock';
    final sealed = (s['expectedSealedQuantity'] as num?)?.toInt() ?? 0;
    final open = (s['expectedOpenCount'] as num?)?.toInt() ?? 0;
    final ml = (s['expectedQuantityMl'] as num?)?.round() ?? 0;
    if (sealed <= 0 && open <= 0 && ml <= 0) return '0 in stock';
    final parts = <String>[
      if (sealed > 0) '$sealed sealed',
      if (open > 0) '$open open',
    ];
    return parts.isNotEmpty ? '${parts.join(' · ')} ($ml ml)' : '$ml ml';
  }

  bool get _hasStock =>
      ((stock?['expectedQuantityMl'] as num?)?.toDouble() ?? 0) > 0 ||
      ((stock?['expectedSealedQuantity'] as num?)?.toInt() ?? 0) > 0 ||
      ((stock?['expectedOpenCount'] as num?)?.toInt() ?? 0) > 0;

  @override
  Widget build(BuildContext context) {
    final id = data['id'] as String? ?? '';
    final name = data['name'] as String? ?? 'Unknown';
    final category = data['category'] as String? ?? '';
    final bottleVolume = (data['bottleVolumeMl'] as num?)?.toDouble() ?? 0;
    final standardPourMl = (data['standardPourMl'] as num?)?.toDouble() ?? 0;
    final price = (data['sellingPricePerShot'] as num?)?.toDouble() ?? 0;
    final ready =
        (data['emptyWeightG'] as num?) != null &&
        (data['fullWeightG'] as num?) != null &&
        ((data['fullWeightG'] as num?)?.toDouble() ?? 0) >
            ((data['emptyWeightG'] as num?)?.toDouble() ?? 0);

    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => context.push('/inventory/product/$id'),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(
            children: [
              _ProductThumbnail(
                imageUrl: data['imageUrl'] as String?,
                name: name,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(child: Text(name, style: AppTextStyles.body)),
                        _StatusChip(
                          label: ready ? 'Ready' : 'Needs setup',
                          color: ready ? AppColors.success : AppColors.warning,
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '$category · ${bottleVolume.toStringAsFixed(0)} ml · ${standardPourMl.toStringAsFixed(0)} ml shot',
                      style: AppTextStyles.caption,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Stock on hand: ${_stockLabel()}',
                      style: AppTextStyles.caption.copyWith(
                        color: _hasStock
                            ? AppColors.primaryDark
                            : AppColors.textMuted,
                        fontWeight:
                            _hasStock ? FontWeight.w600 : FontWeight.w400,
                      ),
                    ),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    formatMoney(price, data['currency'] as String?),
                    style: AppTextStyles.amount,
                  ),
                  Text('/ shot', style: AppTextStyles.caption),
                ],
              ),
              const SizedBox(width: 4),
              const Icon(Icons.chevron_right, color: AppColors.textMuted),
            ],
          ),
        ),
      ),
    );
  }
}

class _FilterBar<T> extends StatelessWidget {
  const _FilterBar({
    required this.value,
    required this.options,
    required this.onChanged,
  });

  final T value;
  final List<(T, String)> options;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
      child: Row(
        children: options.map((option) {
          final selected = option.$1 == value;
          return Padding(
            padding: const EdgeInsets.only(right: 8),
            child: ChoiceChip(
              label: Text(option.$2),
              selected: selected,
              onSelected: (_) => onChanged(option.$1),
              selectedColor: AppColors.primaryLight,
              labelStyle: AppTextStyles.body.copyWith(
                fontSize: 13,
                color: selected ? AppColors.primaryDark : AppColors.textMuted,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
          );
        }).toList(),
      ),
    );
  }
}

class _ProductThumbnail extends StatelessWidget {
  const _ProductThumbnail({required this.imageUrl, required this.name});

  final String? imageUrl;
  final String name;

  @override
  Widget build(BuildContext context) {
    final url = imageUrl?.trim();
    final hasImage =
        url != null &&
        url.isNotEmpty &&
        url.toLowerCase().startsWith('https://');
    if (hasImage) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(10),
        child: Container(
          width: 44,
          height: 44,
          color: AppColors.primaryLight,
          child: Image.network(
            url,
            fit: BoxFit.contain,
            errorBuilder: (_, __, ___) => _fallback(),
          ),
        ),
      );
    }
    return _fallback();
  }

  Widget _fallback() => CircleAvatar(
    backgroundColor: AppColors.primaryLight,
    child: Text(
      name.isNotEmpty ? name[0].toUpperCase() : '?',
      style: const TextStyle(
        color: AppColors.primaryDark,
        fontWeight: FontWeight.w700,
      ),
    ),
  );
}

class _StatusChip extends StatelessWidget {
  const _StatusChip({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: color.withAlpha(24),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(label, style: AppTextStyles.tag.copyWith(color: color)),
    );
  }
}
