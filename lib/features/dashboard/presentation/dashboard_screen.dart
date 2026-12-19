import 'package:flutter/material.dart';
import '../../../core/ui/ui.dart';
import '../../../core/utils/money.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import '../../../core/widgets/error_view.dart';
import '../../devices/providers/devices_provider.dart';
import '../../inventory/providers/inventory_provider.dart';
import '../providers/dashboard_provider.dart';
import '../../../core/widgets/pour_loading_indicator.dart';

class DashboardScreen extends ConsumerWidget {
  const DashboardScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final summaryAsync = ref.watch(dashboardProvider);
    final devicesAsync = ref.watch(devicesListProvider);
    final bottlesAsync = ref.watch(bottlesListProvider);
    // The summary has no currency; use the venue's, from its products.
    final currencyCode = ref
        .watch(productsListProvider)
        .valueOrNull
        ?.cast<Map<String, dynamic>>()
        .map((p) => p['currency'] as String?)
        .whereType<String>()
        .firstOrNull;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Live'),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            icon: const Icon(Icons.refresh),
            onPressed: () {
              ref.invalidate(dashboardProvider);
              ref.invalidate(devicesListProvider);
              ref.invalidate(bottlesListProvider);
            },
          ),
        ],
      ),
      body: summaryAsync.when(
        loading: () => Center(child: PourLoadingIndicator()),
        error: (e, _) => ErrorView(
          message:
              'Could not load live monitoring. Check your connection and try again.',
          onRetry: () => ref.invalidate(dashboardProvider),
        ),
        data: (summary) {
          final devices =
              devicesAsync.valueOrNull?.cast<Map<String, dynamic>>() ??
                  const [];
          final bottles =
              bottlesAsync.valueOrNull?.cast<Map<String, dynamic>>() ??
                  const [];
          final offlineCount =
              devices.where((device) => !_isOnline(device)).length;
          final lowCount = bottles.where(BottleLevelRule.isLowBottle).length;
          final unassignedCount =
              bottles.where((bottle) => bottle['coasterName'] == null).length;
          String plural(int n, String one, String many) =>
              '$n ${n == 1 ? one : many}';
          final attention = <Widget>[
            if (summary.activeAlerts > 0)
              _Attention(
                title: plural(summary.activeAlerts, 'alert', 'alerts'),
                subtitle: 'Unusual pours or device problems.',
                icon: Icons.notifications_active_outlined,
                tone: PmTone.danger,
                onTap: () => context.push('/alerts'),
              ),
            if (offlineCount > 0)
              _Attention(
                title: '${plural(offlineCount, 'coaster', 'coasters')} offline',
                subtitle: 'Check power and Wi-Fi.',
                icon: Icons.sensors_off,
                tone: PmTone.danger,
                onTap: () => context.go('/devices'),
              ),
            if (lowCount > 0)
              _Attention(
                title: '${plural(lowCount, 'bottle', 'bottles')} running low',
                subtitle: 'Replace them before service.',
                icon: Icons.priority_high,
                tone: PmTone.attention,
                onTap: () => context.go('/inventory'),
              ),
            if (unassignedCount > 0)
              _Attention(
                title:
                    '${plural(unassignedCount, 'bottle', 'bottles')} not on a coaster',
                subtitle: 'Put them back on a coaster or retire them.',
                icon: Icons.inventory_2_outlined,
                tone: PmTone.info,
                onTap: () => context.go('/inventory'),
              ),
          ];

          return RefreshIndicator(
            onRefresh: () async {
              ref.invalidate(dashboardProvider);
              ref.invalidate(devicesListProvider);
              ref.invalidate(bottlesListProvider);
            },
            child: ListView(
              padding: const EdgeInsets.fromLTRB(
                  PmSpace.s4, PmSpace.s2, PmSpace.s4, PmSpace.s8),
              children: [
                if (attention.isEmpty)
                  const PmBanner(
                    tone: PmTone.success,
                    title: 'Nothing needs a look',
                    message:
                        'Coasters are online, no bottle is low and there are no alerts.',
                  )
                else ...[
                  const PmSectionHeader('Needs a look'),
                  PmListGroup(children: attention),
                ],
                const SizedBox(height: PmSpace.s4),
                const PmSectionHeader('Today'),
                Row(
                  children: [
                    Expanded(
                      child: PmMetricTile(
                        label: 'Revenue',
                        value: formatMoney(summary.totalRevenue, currencyCode),
                      ),
                    ),
                    const SizedBox(width: PmSpace.s2),
                    Expanded(
                      child: PmMetricTile(
                        label: 'Shots',
                        value: PmFormat.count(summary.activePours),
                      ),
                    ),
                    const SizedBox(width: PmSpace.s2),
                    Expanded(
                      child: PmMetricTile(
                        label: 'Avg pour',
                        value: PmFormat.ml(summary.averageVolumeMl),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: PmSpace.s4),
                PmSectionHeader(
                  'Recent pours',
                  actionLabel: 'See all',
                  onAction: () => context.push('/pours'),
                ),
                if (summary.recentPours.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: PmSpace.s4),
                    child: Text('No pours yet today.',
                        style:
                            PmText.body.copyWith(color: context.pm.inkMuted)),
                  )
                else
                  PmListGroup(children: [
                    for (final pour in summary.recentPours.take(5))
                      _ActivityTile(data: pour),
                  ]),
                if (summary.topProducts.isNotEmpty) ...[
                  const SizedBox(height: PmSpace.s4),
                  const PmSectionHeader('Top products today'),
                  PmListGroup(children: [
                    for (final product in summary.topProducts.take(5))
                      _TopProductTile(product: product, currency: currencyCode),
                  ]),
                ],
                const SizedBox(height: PmSpace.s4),
                Wrap(spacing: PmSpace.s2, runSpacing: PmSpace.s2, children: [
                  ActionChip(
                    avatar: const Icon(Icons.add_box_outlined, size: 18),
                    label: const Text('Receive stock'),
                    onPressed: () => context.push('/inventory/receive-stock'),
                  ),
                  ActionChip(
                    avatar: const Icon(Icons.add_circle_outline, size: 18),
                    label: const Text('Set up a coaster'),
                    onPressed: () => context.push('/devices/setup'),
                  ),
                  ActionChip(
                    avatar: const Icon(Icons.tune, size: 18),
                    label: const Text('Alert settings'),
                    onPressed: () => context.push('/alerts/config'),
                  ),
                ]),
              ],
            ),
          );
        },
      ),
    );
  }

  bool _isOnline(Map<String, dynamic> device) {
    final lastSeen = device['lastSeenAt'] as String?;
    if (lastSeen == null) return false;
    final diff = DateTime.now().difference(DateTime.parse(lastSeen));
    return diff.inMinutes < 10;
  }
}

class _Attention extends StatelessWidget {
  const _Attention({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.tone,
    required this.onTap,
  });

  final String title;
  final String subtitle;
  final IconData icon;
  final PmTone tone;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.pm.tone(tone);
    return PmListRow(
      leading: Container(
        width: 40,
        height: 40,
        decoration: BoxDecoration(color: t.tint, shape: BoxShape.circle),
        child: Icon(icon, color: t.strong, size: PmSize.iconSm),
      ),
      title: title,
      subtitle: subtitle,
      onTap: onTap,
    );
  }
}

class _ActivityTile extends StatelessWidget {
  const _ActivityTile({required this.data});

  final Map<String, dynamic> data;

  @override
  Widget build(BuildContext context) {
    final name = data['productName'] as String? ?? 'Unknown product';
    final volume = (data['volumeMl'] as num?)?.toDouble() ?? 0;
    final venue = data['venueName'] as String? ?? '';
    final time = data['timestamp'] as String?;

    return PmListRow(
      leading: Icon(Icons.local_bar_outlined, color: context.pm.inkMuted),
      title: name,
      subtitle: [if (venue.isNotEmpty) venue, PmFormat.ml(volume)].join(' · '),
      trailing: Text(_relativeTime(time),
          style: PmText.bodySm.copyWith(color: context.pm.inkMuted)),
    );
  }

  String _relativeTime(String? value) {
    if (value == null) return '—';
    final dt = DateTime.parse(value);
    final diff = DateTime.now().difference(dt);
    if (diff.inMinutes < 1) return 'Just now';
    if (diff.inMinutes < 60) return '${diff.inMinutes} min ago';
    if (diff.inHours < 24) return '${diff.inHours} h ago';
    return DateFormat('d MMM').format(dt);
  }
}

class _TopProductTile extends StatelessWidget {
  const _TopProductTile({required this.product, this.currency});

  final TopProduct product;
  final String? currency;

  @override
  Widget build(BuildContext context) => PmListRow(
        title: product.name,
        subtitle:
            '${product.pourCount} ${product.pourCount == 1 ? 'shot' : 'shots'} today',
        trailing: PmRowValue(formatMoney(product.revenue, currency)),
      );
}
