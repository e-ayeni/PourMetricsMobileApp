import '../../auth/providers/permissions_provider.dart';
import '../../stocktaking/data/stocktake_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/constants/app_text_styles.dart';
import '../../../core/widgets/error_view.dart';
import '../providers/devices_provider.dart';
import '../../../core/widgets/pour_loading_indicator.dart';

class DevicesScreen extends ConsumerWidget {
  const DevicesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(devicesListProvider);
    final canManage = ref.can('devices.manage');

    return Scaffold(
      appBar: AppBar(
        title: const Text('Devices'),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            onPressed: () {
              ref.invalidate(staffAccessProvider);
              ref.invalidate(devicesListProvider);
            },
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('Scales & coasters', style: AppTextStyles.title),
                const SizedBox(height: 8),
                const Text(
                  'Add a scale for opening and closing stock counts, or a coaster for continuous monitoring.',
                ),
                const SizedBox(height: 12),
                if (canManage)
                  FilledButton.icon(
                    onPressed: () => _addDevice(context),
                    icon: const Icon(Icons.add),
                    label: const Text('Add device'),
                  )
                else
                  const Card(
                    child: Padding(
                      padding: EdgeInsets.all(16),
                      child: Text(
                        'Adding a scale or coaster requires Manage devices permission. Ask your business administrator. You can still use scales assigned to your counts.',
                      ),
                    ),
                  ),
              ],
            ),
          ),
          Expanded(
            child: async.when(
              loading: () => Center(child: PourLoadingIndicator()),
              error: (e, _) => ErrorView(
                message: 'Failed to load devices',
                onRetry: () => ref.invalidate(devicesListProvider),
              ),
              data: (devices) {
                final list = devices.cast<Map<String, dynamic>>();
                final online = list.where(_isOnline).length;
                final offline = list.length - online;
                return RefreshIndicator(
                  onRefresh: () async => ref.invalidate(devicesListProvider),
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
                    children: [
                      const SizedBox(height: 16),
                      _DeviceOverview(
                        total: list.length,
                        online: online,
                        offline: offline,
                      ),
                      SizedBox(height: 20),
                      Text('Your devices', style: AppTextStyles.title),
                      SizedBox(height: 12),
                      if (list.isEmpty)
                        Padding(
                          padding: EdgeInsets.only(top: 80),
                          child: Center(
                            child: Text(
                              'No devices registered. Add a Bluetooth scale for shift counts or a PourMetrics coaster for continuous monitoring.',
                              style: AppTextStyles.caption,
                            ),
                          ),
                        )
                      else
                        ...list.map(
                          (device) => Padding(
                            padding: const EdgeInsets.only(bottom: 12),
                            child: _DeviceCard(data: device),
                          ),
                        ),
                    ],
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _addDevice(BuildContext context) async {
    final route = await showModalBottomSheet<String>(
      context: context,
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 16),
                child: Text(
                  'Add device',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                ),
              ),
              ListTile(
                leading: const Icon(Icons.scale_outlined),
                title: const Text('Bluetooth scale'),
                subtitle: const Text(
                  'Connect a LeFu scale for opening and closing stock counts.',
                ),
                onTap: () =>
                    Navigator.pop(sheetContext, '/devices/bluetooth-scale'),
              ),
              ListTile(
                leading: const Icon(Icons.sensors),
                title: const Text('PourMetrics coaster'),
                subtitle: const Text(
                  'Scan the coaster QR, then connect it to Wi-Fi for continuous monitoring.',
                ),
                onTap: () => Navigator.pop(sheetContext, '/devices/claim'),
              ),
            ],
          ),
        ),
      ),
    );
    if (context.mounted && route != null) context.push(route);
  }

  static bool _isOnline(Map<String, dynamic> device) {
    final lastSeen = device['lastSeenAt'] as String?;
    if (lastSeen == null) return false;
    final diff = DateTime.now().difference(DateTime.parse(lastSeen));
    return diff.inMinutes < 10;
  }
}

class _DeviceOverview extends StatelessWidget {
  const _DeviceOverview({
    required this.total,
    required this.online,
    required this.offline,
  });

  final int total;
  final int online;
  final int offline;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: _MetricTile(
            label: 'Total',
            value: '$total',
            color: AppColors.info,
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: _MetricTile(
            label: 'Online',
            value: '$online',
            color: AppColors.success,
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: _MetricTile(
            label: 'Offline',
            value: '$offline',
            color: offline > 0 ? AppColors.error : AppColors.textMuted,
          ),
        ),
      ],
    );
  }
}

class _MetricTile extends StatelessWidget {
  const _MetricTile({
    required this.label,
    required this.value,
    required this.color,
  });

  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            value,
            style: TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w700,
              color: color,
            ),
          ),
          SizedBox(height: 4),
          Text(label, style: AppTextStyles.caption),
        ],
      ),
    );
  }
}

class _DeviceCard extends ConsumerWidget {
  const _DeviceCard({required this.data});

  final Map<String, dynamic> data;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final id = data['id']?.toString() ?? '';
    final bluetooth = data['bluetoothIdentifier'] != null;
    final name =
        data['coasterName'] as String? ??
        data['barLocation'] as String? ??
        'Smart Coaster';
    final venueName = data['venueName'] as String?;
    final venueId = data['venueId']?.toString();
    final location = data['barLocation'] as String?;
    final currentBottle = data['currentBottle'] as Map<String, dynamic>?;
    final currentBottleName = currentBottle?['productName'] as String?;
    final firmware = data['firmwareVersion'] as String? ?? '—';
    final mac =
        data['bluetoothIdentifier'] as String? ??
        data['macAddress'] as String? ??
        '—';
    final batteryV = (data['batteryVoltage'] as num?)?.toDouble() ?? 0;
    final online = DevicesScreen._isOnline(data);
    final batteryPct = ((batteryV - 3.0) / 0.7).clamp(0.0, 1.0);
    final batteryColor = batteryPct > 0.4
        ? AppColors.success
        : batteryPct > 0.15
        ? AppColors.warning
        : AppColors.error;
    final lastSeenLabel = _relativeTime(data['lastSeenAt'] as String?);

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Type: ${data['kind'] ?? 'Coaster'}'),
          if (ref.can('devices.manage') && data['bluetoothIdentifier'] == null)
            TextButton.icon(
              icon: const Icon(Icons.settings_input_component),
              label: Text(
                'Use as ${data['kind'] == 'Station' ? 'Coaster' : 'Station'}',
              ),
              onPressed: () async {
                try {
                  await ref
                      .read(stocktakeRepositoryProvider)
                      .deviceKind(
                        id,
                        data['kind'] == 'Station' ? 'Coaster' : 'Station',
                      );
                  ref.invalidate(devicesListProvider);
                } catch (e) {
                  if (context.mounted) {
                    ScaffoldMessenger.of(
                      context,
                    ).showSnackBar(SnackBar(content: Text(stocktakeError(e))));
                  }
                }
              },
            ),
          Row(
            children: [
              CircleAvatar(
                radius: 20,
                backgroundColor: online
                    ? AppColors.primaryLight
                    : AppColors.surfaceMuted,
                child: Icon(
                  online ? Icons.sensors : Icons.sensors_off,
                  color: online ? AppColors.primaryDark : AppColors.textMuted,
                ),
              ),
              SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(name, style: AppTextStyles.title),
                    Text(
                      [
                        if (location != null && location.isNotEmpty) location,
                        if (venueName != null && venueName.isNotEmpty)
                          venueName,
                      ].join(' · '),
                      style: AppTextStyles.caption,
                    ),
                  ],
                ),
              ),
              _StatusPill(
                label: bluetooth
                    ? 'Bluetooth scale'
                    : online
                    ? 'Online'
                    : 'Offline',
                color: online ? AppColors.success : AppColors.error,
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: _InfoTile(
                  label: 'Battery',
                  value: '${(batteryPct * 100).toStringAsFixed(0)}%',
                  color: batteryColor,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _InfoTile(
                  label: 'Last seen',
                  value: lastSeenLabel,
                  color: online ? AppColors.success : AppColors.textMuted,
                ),
              ),
            ],
          ),
          if (currentBottleName != null) ...[
            const SizedBox(height: 12),
            _ContextCard(
              icon: Icons.local_drink_outlined,
              title: 'Current bottle',
              subtitle: currentBottleName,
            ),
          ],
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              ElevatedButton.icon(
                onPressed: () => context.push(
                  Uri(
                    path: '/inventory/add-product',
                    queryParameters: {
                      'mode': 'guided',
                      'deviceId': id,
                      'deviceName': name,
                      if (venueId != null) 'venueId': venueId,
                      if (venueName != null) 'venueName': venueName,
                    },
                  ).toString(),
                ),
                icon: const Icon(Icons.scale_outlined),
                label: const Text('Measure product'),
              ),
              OutlinedButton.icon(
                onPressed: () => context.push(
                  Uri(
                    path: '/inventory/register-bottle',
                    queryParameters: {
                      'deviceId': id,
                      'deviceName': name,
                      if (venueId != null) 'venueId': venueId,
                      if (venueName != null) 'venueName': venueName,
                    },
                  ).toString(),
                ),
                icon: const Icon(Icons.nfc_rounded),
                label: const Text('Register bottle'),
              ),
              if (currentBottle?['id'] != null)
                TextButton.icon(
                  onPressed: () =>
                      context.push('/inventory/bottle/${currentBottle!['id']}'),
                  icon: const Icon(Icons.visibility_outlined),
                  label: const Text('View bottle'),
                ),
              if (!online && !bluetooth)
                TextButton.icon(
                  onPressed: () {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text(
                          'Check power, Wi-Fi, and device placement for this coaster.',
                        ),
                      ),
                    );
                  },
                  icon: const Icon(Icons.build_circle_outlined),
                  label: const Text('Troubleshoot'),
                ),
            ],
          ),
          SizedBox(height: 12),
          Text('Firmware $firmware · $mac', style: AppTextStyles.caption),
        ],
      ),
    );
  }

  String _relativeTime(String? value) {
    if (value == null) return 'Never';
    final dt = DateTime.parse(value);
    final diff = DateTime.now().difference(dt);
    if (diff.inSeconds < 60) return 'Just now';
    if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
    if (diff.inHours < 24) return '${diff.inHours}h ago';
    return DateFormat('d MMM HH:mm').format(dt);
  }
}

class _StatusPill extends StatelessWidget {
  const _StatusPill({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: color.withAlpha(22),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(label, style: AppTextStyles.tag.copyWith(color: color)),
    );
  }
}

class _InfoTile extends StatelessWidget {
  const _InfoTile({
    required this.label,
    required this.value,
    required this.color,
  });

  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.surfaceMuted,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: AppTextStyles.caption),
          SizedBox(height: 4),
          Text(
            value,
            style: AppTextStyles.body.copyWith(
              fontWeight: FontWeight.w700,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}

class _ContextCard extends StatelessWidget {
  const _ContextCard({
    required this.icon,
    required this.title,
    required this.subtitle,
  });

  final IconData icon;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.primaryLight,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          Icon(icon, color: AppColors.primaryDark),
          SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: AppTextStyles.body.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(subtitle, style: AppTextStyles.caption),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
