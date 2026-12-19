import 'package:flutter/material.dart';
import '../../../core/ui/ui.dart';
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
    final currency = NumberFormat.currency(symbol: '\$', decimalDigits: 2);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Home'),
        actions: [
          IconButton(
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
          message: 'Failed to load home screen',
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
          final lowCount = bottles.where(_isLowBottle).length;
          final unassignedCount =
              bottles.where((bottle) => bottle['coasterName'] == null).length;

          return RefreshIndicator(
            onRefresh: () async {
              ref.invalidate(dashboardProvider);
              ref.invalidate(devicesListProvider);
              ref.invalidate(bottlesListProvider);
            },
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
              children: [
                Text('What needs attention?', style: PmText.headline),
                SizedBox(height: 8),
                Text(
                  'Start with the tasks that need action now, then review today\'s numbers below.',
                  style: PmText.bodySm.copyWith(color: context.pm.inkMuted),
                ),
                const SizedBox(height: 16),
                _AttentionCard(
                  title: '$offlineCount coasters offline',
                  subtitle: offlineCount == 0
                      ? 'All your coasters are online.'
                      : 'Check device power, Wi-Fi, and placement.',
                  icon: Icons.sensors_off,
                  color:
                      offlineCount == 0 ? context.pm.success : context.pm.danger,
                  onTap: () => context.go('/devices'),
                ),
                const SizedBox(height: 10),
                _AttentionCard(
                  title: '$lowCount bottles running low',
                  subtitle: lowCount == 0
                      ? 'No bottles are close to empty right now.'
                      : 'Review low-stock bottles and replace them before service slips.',
                  icon: Icons.warning_amber_rounded,
                  color: lowCount == 0 ? context.pm.success : context.pm.actionStrong,
                  onTap: () => context.go('/inventory'),
                ),
                const SizedBox(height: 10),
                _AttentionCard(
                  title: '$unassignedCount bottles not on a coaster',
                  subtitle: unassignedCount == 0
                      ? 'Every tracked bottle is currently assigned.'
                      : 'Bring these back into live tracking or retire them.',
                  icon: Icons.inventory_2_outlined,
                  color:
                      unassignedCount == 0 ? context.pm.success : context.pm.info,
                  onTap: () => context.go('/inventory'),
                ),
                const SizedBox(height: 10),
                _AttentionCard(
                  title: '${summary.activeAlerts} active alerts',
                  subtitle: summary.activeAlerts == 0
                      ? 'No active alerts at the moment.'
                      : 'Open alerts to review unusual pours and device issues.',
                  icon: Icons.notifications_active_outlined,
                  color: summary.activeAlerts == 0
                      ? context.pm.success
                      : context.pm.danger,
                  onTap: () => context.push('/alerts'),
                ),
                SizedBox(height: 24),
                Text('Quick actions', style: PmText.subtitle),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: _QuickAction(
                        label: 'Add product',
                        icon: Icons.inventory_2_outlined,
                        onTap: () => context.push('/inventory/add-product'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _QuickAction(
                        label: 'Receive stock',
                        icon: Icons.add_box_outlined,
                        onTap: () =>
                            context.push('/inventory/receive-stock'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: _QuickAction(
                        label: 'Set up coaster',
                        icon: Icons.add_circle_outline,
                        onTap: () => context.push('/devices/setup'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _QuickAction(
                        label: 'View alerts',
                        icon: Icons.notifications_none_outlined,
                        onTap: () => context.push('/alerts'),
                      ),
                    ),
                  ],
                ),
                SizedBox(height: 24),
                Text('Today\'s performance', style: PmText.subtitle),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: _MetricTile(
                        label: 'Revenue',
                        value: currency.format(summary.totalRevenue),
                        color: context.pm.success,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _MetricTile(
                        label: 'Shots',
                        value: summary.activePours.toString(),
                        color: context.pm.actionStrong,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _MetricTile(
                        label: 'Avg pour',
                        value:
                            '${summary.averageVolumeMl.toStringAsFixed(0)} ml',
                        color: context.pm.info,
                      ),
                    ),
                  ],
                ),
                SizedBox(height: 24),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text('Recent activity', style: PmText.subtitle),
                    TextButton(
                      onPressed: () => context.push('/pours'),
                      child: const Text('See all'),
                    ),
                  ],
                ),
                SizedBox(height: 8),
                if (summary.recentPours.isEmpty)
                  Center(
                    child: Padding(
                      padding: EdgeInsets.all(24),
                      child: Text('No pours yet today',
                          style: PmText.bodySm.copyWith(color: context.pm.inkMuted)),
                    ),
                  )
                else
                  ...summary.recentPours.take(4).map(
                        (pour) => _ActivityTile(data: pour),
                      ),
                if (summary.topProducts.isNotEmpty) ...[
                  SizedBox(height: 24),
                  Text('Top products today', style: PmText.subtitle),
                  const SizedBox(height: 12),
                  ...summary.topProducts.take(4).map(
                        (product) => _TopProductTile(product: product),
                      ),
                ],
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

  bool _isLowBottle(Map<String, dynamic> bottle) {
    final weight = (bottle['currentWeightG'] as num?)?.toDouble() ?? 0;
    final full = (bottle['fullWeightG'] as num?)?.toDouble() ?? 1;
    final empty = (bottle['emptyWeightG'] as num?)?.toDouble() ?? 0;
    if (full <= empty) return false;
    return ((weight - empty) / (full - empty)) <= 0.2;
  }
}

class _AttentionCard extends StatelessWidget {
  const _AttentionCard({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.color,
    required this.onTap,
  });

  final String title;
  final String subtitle;
  final IconData icon;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Ink(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: context.pm.surface,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Row(
          children: [
            CircleAvatar(
              backgroundColor: color.withAlpha(20),
              child: Icon(icon, color: color),
            ),
            SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title,
                      style: PmText.body
                          .copyWith(fontWeight: FontWeight.w700)),
                  SizedBox(height: 4),
                  Text(subtitle, style: PmText.bodySm.copyWith(color: context.pm.inkMuted)),
                ],
              ),
            ),
            Icon(Icons.chevron_right, color: context.pm.inkMuted),
          ],
        ),
      ),
    );
  }
}

class _QuickAction extends StatelessWidget {
  const _QuickAction({
    required this.label,
    required this.icon,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 84,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Ink(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: context.pm.surface,
            borderRadius: BorderRadius.circular(16),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, color: context.pm.actionStrong),
              SizedBox(height: 10),
              Text(label, style: PmText.body, maxLines: 2),
            ],
          ),
        ),
      ),
    );
  }
}

class _MetricTile extends StatelessWidget {
  const _MetricTile(
      {required this.label, required this.value, required this.color});

  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: context.pm.surface,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
                fontSize: 16, fontWeight: FontWeight.w700, color: color),
          ),
          SizedBox(height: 4),
          Text(label, style: PmText.bodySm.copyWith(color: context.pm.inkMuted)),
        ],
      ),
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

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: context.pm.surface,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          CircleAvatar(
            backgroundColor: context.pm.actionTint,
            child:
                Icon(Icons.local_drink_outlined, color: context.pm.actionStrong),
          ),
          SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(name,
                    style: PmText.body
                        .copyWith(fontWeight: FontWeight.w700)),
                Text('$venue · ${volume.toStringAsFixed(0)} ml',
                    style: PmText.bodySm.copyWith(color: context.pm.inkMuted)),
              ],
            ),
          ),
          Text(_relativeTime(time), style: PmText.bodySm.copyWith(color: context.pm.inkMuted)),
        ],
      ),
    );
  }

  String _relativeTime(String? value) {
    if (value == null) return '—';
    final dt = DateTime.parse(value);
    final diff = DateTime.now().difference(dt);
    if (diff.inMinutes < 1) return 'Now';
    if (diff.inMinutes < 60) return '${diff.inMinutes}m';
    if (diff.inHours < 24) return '${diff.inHours}h';
    return DateFormat('d MMM').format(dt);
  }
}

class _TopProductTile extends StatelessWidget {
  const _TopProductTile({required this.product});

  final TopProduct product;

  @override
  Widget build(BuildContext context) {
    final revenue = NumberFormat.currency(symbol: '\$', decimalDigits: 2);

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: context.pm.surface,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(product.name,
                    style: PmText.body
                        .copyWith(fontWeight: FontWeight.w700)),
                Text('${product.pourCount} shots today',
                    style: PmText.bodySm.copyWith(color: context.pm.inkMuted)),
              ],
            ),
          ),
          Text(revenue.format(product.revenue), style: PmText.metricSm),
        ],
      ),
    );
  }
}
