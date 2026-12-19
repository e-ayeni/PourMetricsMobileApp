import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../core/ui/ui.dart';
import '../../../core/utils/money.dart';
import '../../../core/widgets/error_view.dart';
import '../../../core/widgets/pour_loading_indicator.dart';
import '../../auth/providers/permissions_provider.dart';
import '../../receiving/data/receiving_repository.dart';
import '../../stocktaking/providers/monitoring_provider.dart';
import '../providers/inventory_provider.dart';

enum _BottleFilter { all, low, bar, stockroom, onCoaster }

enum _ProductFilter { all, inStock, needsSetup }

typedef _Tool = ({String label, String route, IconData icon});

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

    // Tools that used to hide in an overflow menu, now in view.
    final tools = <_Tool>[
      (
        label: 'Liquor catalogue',
        route: '/inventory/catalogue',
        icon: Icons.menu_book_outlined
      ),
      if (canControls)
        (
          label: qrTracking ? 'Deliveries and QR labels' : 'Deliveries',
          route: '/inventory/stock-controls',
          icon: Icons.local_shipping_outlined
        ),
      if (ref.can('tare.measure'))
        (
          label: 'Empty-bottle weight',
          route: '/inventory/empty-bottle-weight',
          icon: Icons.scale_outlined
        ),
      if (ref.can('stock.move') || ref.can('venues.manage'))
        (
          label: 'Stock areas',
          route: '/inventory/stock-areas',
          icon: Icons.place_outlined
        ),
      if ((qrTracking || continuous) && ref.can('labels.manage'))
        (label: 'RFID tags', route: '/inventory/rfid-tags', icon: Icons.nfc),
      if (receiving?['canManagePermissions'] == true)
        (
          label: 'Receiving access',
          route: '/inventory/receiving-permissions',
          icon: Icons.lock_person_outlined
        ),
    ];

    final tracked = qrTracking || continuous;
    final products = _ProductsBody(
      filter: _productFilter,
      tools: tools,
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
          ],
        ),
        floatingActionButton: canReceive
            ? FloatingActionButton.extended(
                onPressed: () => context.push('/inventory/receive-stock'),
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

  static bool _matches(_BottleFilter f, Map<String, dynamic> b) => switch (f) {
        _BottleFilter.all => true,
        _BottleFilter.low =>
          b['isRetired'] != true && BottleLevelRule.isLowBottle(b),
        _BottleFilter.stockroom => b['location'] == 'Stockroom',
        _BottleFilter.bar => b['location'] == 'Bar' || b['location'] == null,
        _BottleFilter.onCoaster =>
          b['location'] == 'OnCoaster' || b['location'] == 'TableService',
      };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(bottlesListProvider);
    return async.when(
      loading: () => Center(child: PourLoadingIndicator()),
      error: (e, _) => ErrorView(
        message: 'Could not load bottles. Check your connection and try again.',
        onRetry: () => ref.read(bottlesListProvider.notifier).refresh(),
      ),
      data: (raw) {
        final bottles = raw.cast<Map<String, dynamic>>();
        final filtered = bottles.where((b) => _matches(filter, b)).toList();
        int count(_BottleFilter f) =>
            bottles.where((b) => _matches(f, b)).length;
        return Column(
          children: [
            const SizedBox(height: PmSpace.s2),
            PmFilterBar<_BottleFilter>(
              value: filter,
              onChanged: onFilterChanged,
              options: [
                PmFilterOption(_BottleFilter.all, 'All',
                    count: count(_BottleFilter.all)),
                PmFilterOption(_BottleFilter.low, 'Low',
                    count: count(_BottleFilter.low), alert: true),
                PmFilterOption(_BottleFilter.bar, 'Bar',
                    count: count(_BottleFilter.bar)),
                PmFilterOption(_BottleFilter.stockroom, 'Stockroom',
                    count: count(_BottleFilter.stockroom)),
                PmFilterOption(_BottleFilter.onCoaster, 'On coaster',
                    count: count(_BottleFilter.onCoaster)),
              ],
            ),
            Expanded(
              child: RefreshIndicator(
                onRefresh: () =>
                    ref.read(bottlesListProvider.notifier).refresh(),
                child: filtered.isEmpty
                    ? ListView(children: [
                        const SizedBox(height: PmSpace.s8),
                        PmEmptyState(
                          title: 'No bottles match this view',
                          message: canReceive
                              ? 'Received bottles appear here.'
                              : null,
                          actionLabel: canReceive ? 'Receive stock' : null,
                          onAction: canReceive
                              ? () => context.push('/inventory/receive-stock')
                              : null,
                        ),
                      ])
                    : ListView(
                        padding: const EdgeInsets.fromLTRB(
                            PmSpace.s4, PmSpace.s2, PmSpace.s4, 96),
                        children: [
                          PmListGroup(children: [
                            for (final b in filtered) _BottleRow(data: b),
                          ]),
                        ],
                      ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _BottleRow extends ConsumerWidget {
  const _BottleRow({required this.data});

  final Map<String, dynamic> data;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.pm;
    final id = data['id'] as String? ?? '';
    final product = data['productName'] as String? ?? 'Unknown';
    final venue = data['venueName'] as String? ?? '';
    final coaster = data['coasterName'] as String?;
    final location = data['location'] as String? ?? 'Bar';
    final isRetired = data['isRetired'] as bool? ?? false;
    final fraction = BottleLevelRule.fractionOf(data);
    final isLow = !isRetired && BottleLevelRule.isLow(fraction);
    final canMove = !isRetired && ref.can('stock.move');
    final where = switch (location) {
      'OnCoaster' => coaster ?? 'On coaster',
      'TableService' => coaster ?? 'Table service',
      _ => StatusWords.location(location),
    };

    return PmListRow(
      leading: BottleLevel(
        fillPercent: fraction,
        width: 24,
        height: 56,
        isRetired: isRetired,
      ),
      title: product,
      subtitle: [where, if (venue.isNotEmpty) venue].join(' · '),
      trailing: Row(mainAxisSize: MainAxisSize.min, children: [
        if (isRetired)
          const PmStatusChip(
              label: 'Retired', tone: PmTone.neutral, icon: Icons.block)
        else if (isLow)
          const PmStatusChip(
              label: 'Low', tone: PmTone.attention, icon: Icons.priority_high)
        else
          PmRowValue(PmFormat.percent(fraction)),
        if (canMove)
          IconButton(
            tooltip: 'Move bottle',
            icon: Icon(Icons.swap_horiz, color: c.inkMuted),
            onPressed: () =>
                _showMovementSheet(context, ref, id, location, coaster),
          ),
      ]),
      showChevron: !canMove,
      onTap: () => context.push('/inventory/bottle/$id'),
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
      showPmSnack(context,
          'This bottle is on a coaster. Lift it off the coaster to move it by hand.',
          tone: PmTone.info);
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
              showPmSnack(context, ok, tone: PmTone.success);
            }
          } catch (_) {
            if (context.mounted) {
              showPmSnack(context,
                  'Could not move the bottle. Check your connection and try again.',
                  tone: PmTone.danger);
            }
          }
        }

        final notifier = ref.read(bottlesListProvider.notifier);
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Padding(
                padding:
                    EdgeInsets.fromLTRB(PmSpace.s5, 0, PmSpace.s5, PmSpace.s2),
                child: Text('Move bottle', style: TextStyle(fontSize: 18)),
              ),
              if (location == 'Stockroom')
                ListTile(
                  leading: const Icon(Icons.local_bar_outlined),
                  title: const Text('Move to bar'),
                  onTap: () => run(
                    () => notifier.moveBottleLocation(id, 'Bar'),
                    'Moved to the bar',
                  ),
                ),
              if (location == 'Bar') ...[
                ListTile(
                  leading: const Icon(Icons.inventory_2_outlined),
                  title: const Text('Move to stockroom'),
                  onTap: () => run(
                    () => notifier.moveBottleLocation(id, 'Stockroom'),
                    'Moved to the stockroom',
                  ),
                ),
                ListTile(
                  leading: const Icon(Icons.sensors),
                  title: const Text('Put on a coaster'),
                  subtitle: const Text(
                    'Stand the bottle on the coaster to start tracking it',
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

class _ProductsBody extends ConsumerWidget {
  const _ProductsBody({
    required this.filter,
    required this.tools,
    required this.onFilterChanged,
  });

  final _ProductFilter filter;
  final List<_Tool> tools;
  final ValueChanged<_ProductFilter> onFilterChanged;

  static bool _isReady(Map<String, dynamic> product) {
    final empty = (product['emptyWeightG'] as num?)?.toDouble() ?? 0;
    final full = (product['fullWeightG'] as num?)?.toDouble() ?? 0;
    final bottleVolume = (product['bottleVolumeMl'] as num?)?.toDouble() ?? 0;
    return empty > 0 && full > empty && bottleVolume > 0;
  }

  static bool _hasStock(Map<String, dynamic>? s) =>
      ((s?['expectedQuantityMl'] as num?)?.toDouble() ?? 0) > 0 ||
      ((s?['expectedSealedQuantity'] as num?)?.toInt() ?? 0) > 0 ||
      ((s?['expectedOpenCount'] as num?)?.toInt() ?? 0) > 0;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(productsListProvider);
    final stockByProduct =
        ref.watch(stockOnHandProvider).valueOrNull ?? const {};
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
      data: (raw) {
        final products = raw.cast<Map<String, dynamic>>();
        bool matches(_ProductFilter f, Map<String, dynamic> p) => switch (f) {
              _ProductFilter.all => true,
              _ProductFilter.inStock =>
                _hasStock(stockByProduct[p['id'] as String? ?? '']),
              _ProductFilter.needsSetup => !_isReady(p),
            };
        final filtered = products.where((p) => matches(filter, p)).toList();
        int count(_ProductFilter f) =>
            products.where((p) => matches(f, p)).length;
        return RefreshIndicator(
          onRefresh: () async {
            ref.invalidate(stockOnHandProvider);
            await ref.read(productsListProvider.notifier).refresh();
          },
          child: ListView(
            padding: const EdgeInsets.only(top: PmSpace.s2, bottom: 96),
            children: [
              if (tools.isNotEmpty)
                SizedBox(
                  height: PmSize.touch,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: PmSpace.s4),
                    itemCount: tools.length,
                    separatorBuilder: (_, __) =>
                        const SizedBox(width: PmSpace.s2),
                    itemBuilder: (_, i) => Center(
                      child: ActionChip(
                        avatar: Icon(tools[i].icon, size: 18),
                        label: Text(tools[i].label),
                        onPressed: () => context.push(tools[i].route),
                      ),
                    ),
                  ),
                ),
              const SizedBox(height: PmSpace.s2),
              PmFilterBar<_ProductFilter>(
                value: filter,
                onChanged: onFilterChanged,
                options: [
                  PmFilterOption(_ProductFilter.all, 'All',
                      count: count(_ProductFilter.all)),
                  PmFilterOption(_ProductFilter.inStock, 'In stock',
                      count: count(_ProductFilter.inStock)),
                  PmFilterOption(_ProductFilter.needsSetup, 'Needs setup',
                      count: count(_ProductFilter.needsSetup), alert: true),
                ],
              ),
              const SizedBox(height: PmSpace.s2),
              if (filtered.isEmpty)
                PmEmptyState(
                  title: 'No products here',
                  message: 'Find a bottle in the liquor catalogue to add it.',
                  actionLabel: 'Browse liquor catalogue',
                  onAction: () => context.push('/inventory/catalogue'),
                )
              else
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: PmSpace.s4),
                  child: PmListGroup(children: [
                    for (final p in filtered)
                      _ProductRow(
                        data: p,
                        stock: stockByProduct[p['id'] as String? ?? ''],
                        ready: _isReady(p),
                      ),
                  ]),
                ),
            ],
          ),
        );
      },
    );
  }
}

class _ProductRow extends StatelessWidget {
  const _ProductRow({required this.data, required this.ready, this.stock});

  final Map<String, dynamic> data;
  final Map<String, dynamic>? stock;
  final bool ready;

  String _stockLabel() {
    final s = stock;
    final sealed = (s?['expectedSealedQuantity'] as num?)?.toInt() ?? 0;
    final open = (s?['expectedOpenCount'] as num?)?.toInt() ?? 0;
    final ml = (s?['expectedQuantityMl'] as num?) ?? 0;
    if (sealed <= 0 && open <= 0 && ml <= 0) return 'None in stock';
    final parts = <String>[
      if (sealed > 0) '$sealed sealed',
      if (open > 0) '$open open',
    ];
    return [...parts, PmFormat.ml(ml)].join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final id = data['id'] as String? ?? '';
    final name = data['name'] as String? ?? 'Unknown';
    final price = (data['sellingPricePerShot'] as num?)?.toDouble() ?? 0;
    return PmListRow(
      leading: PmProductImage(url: data['imageUrl'] as String?, name: name),
      title: name,
      subtitle: _stockLabel(),
      trailing: ready
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              mainAxisSize: MainAxisSize.min,
              children: [
                PmRowValue(formatMoney(price, data['currency'] as String?)),
                Text('a shot',
                    style: PmText.caption.copyWith(color: context.pm.inkMuted)),
              ],
            )
          : const PmStatusChip(
              label: 'Needs setup',
              tone: PmTone.attention,
              icon: Icons.tune,
            ),
      onTap: () => context.push('/inventory/product/$id'),
    );
  }
}
