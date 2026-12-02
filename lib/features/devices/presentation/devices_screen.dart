import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/constants/app_text_styles.dart';
import '../../../core/widgets/error_view.dart';
import '../../../core/widgets/pour_loading_indicator.dart';
import '../../../core/widgets/ux_helpers.dart';
import '../../auth/providers/permissions_provider.dart';
import '../../stocktaking/data/stocktake_repository.dart';
import '../providers/devices_provider.dart';

const _devicesHelpPoints = [
  'Bluetooth scales are used for opening and closing shift counts and weighing empty bottles.',
  'PourMetrics coasters stay under bottles on the bar for continuous pour monitoring.',
  'Tap the menu on any device to view firmware details, switch a coaster to a station, or start measuring a product.',
];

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
          const HelpIconButton(
            title: 'Devices help',
            points: _devicesHelpPoints,
          ),
          IconButton(
            tooltip: 'Refresh devices',
            icon: const Icon(Icons.refresh),
            onPressed: () {
              ref.invalidate(staffAccessProvider);
              ref.invalidate(devicesListProvider);
            },
          ),
        ],
      ),
      floatingActionButton: canManage
          ? FloatingActionButton.extended(
              onPressed: () => _addDevice(context),
              backgroundColor: AppColors.primaryDark,
              foregroundColor: Colors.white,
              icon: const Icon(Icons.add),
              label: const Text('Add device'),
            )
          : null,
      body: async.when(
        loading: () => Center(child: PourLoadingIndicator()),
        error: (e, _) => ErrorView(
          message:
              'Could not load devices. Check your connection and try again.',
          onRetry: () => ref.invalidate(devicesListProvider),
        ),
        data: (devices) {
          final list = devices.cast<Map<String, dynamic>>();
          final online = list.where(_isOnline).length;
          final offline = list.length - online;
          return RefreshIndicator(
            onRefresh: () async => ref.invalidate(devicesListProvider),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
              children: [
                if (!canManage)
                  const Padding(
                    padding: EdgeInsets.only(bottom: 12),
                    child: NoticeBanner(
                      message:
                          'Adding a scale or coaster requires Manage devices permission. You can still use scales assigned to your counts.',
                    ),
                  ),
                _DeviceOverview(
                  total: list.length,
                  online: online,
                  offline: offline,
                ),
                const SizedBox(height: 20),
                Text('Your devices', style: AppTextStyles.title),
                const SizedBox(height: 12),
                if (list.isEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 48),
                    child: Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            'No devices added yet.',
                            style: AppTextStyles.body,
                          ),
                          if (canManage) ...[
                            const SizedBox(height: 12),
                            OutlinedButton.icon(
                              onPressed: () => _addDevice(context),
                              icon: const Icon(Icons.add),
                              label: const Text('Connect a scale or coaster'),
                            ),
                          ],
                        ],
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
    );
  }

  Future<void> _addDevice(BuildContext context) async {
    final route = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.only(bottom: 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                child: Text(
                  'Add device',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                ),
              ),
              ListTile(
                leading: const Icon(Icons.scale_outlined),
                title: const Text('Bluetooth scale'),
                subtitle: const Text(
                  'Connect a Bluetooth scale for shift bottle counts.',
                ),
                onTap: () =>
                    Navigator.pop(sheetContext, '/devices/bluetooth-scale'),
              ),
              ListTile(
                leading: const Icon(Icons.sensors),
                title: const Text('PourMetrics coaster'),
                subtitle: const Text(
                  'Scan the coaster QR, then connect it to Wi-Fi.',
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
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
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
          const SizedBox(height: 4),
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
    final pillColor = bluetooth
        ? AppColors.info
        : online
        ? AppColors.success
        : AppColors.error;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                CircleAvatar(
                  radius: 20,
                  backgroundColor: bluetooth || online
                      ? AppColors.primaryLight
                      : AppColors.surfaceMuted,
                  child: Icon(
                    bluetooth
                        ? Icons.scale_outlined
                        : online
                        ? Icons.sensors
                        : Icons.sensors_off,
                    color: bluetooth || online
                        ? AppColors.primaryDark
                        : AppColors.textMuted,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        name,
                        style: AppTextStyles.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      if ((location != null &&
                              location.isNotEmpty &&
                              location != name) ||
                          (venueName != null && venueName.isNotEmpty))
                        Text(
                          [
                            if (location != null &&
                                location.isNotEmpty &&
                                location != name)
                              location,
                            if (venueName != null && venueName.isNotEmpty)
                              venueName,
                          ].join(' · '),
                          style: AppTextStyles.caption,
                        ),
                      const SizedBox(height: 6),
                      _StatusPill(
                        label: bluetooth
                            ? 'Bluetooth scale'
                            : online
                            ? 'Online'
                            : 'Offline',
                        color: pillColor,
                      ),
                    ],
                  ),
                ),
                PopupMenuButton<String>(
                  tooltip: 'Device actions',
                  onSelected: (action) async {
                    if (action == 'measure') {
                      context.push(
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
                      );
                    } else if (action == 'receive') {
                      context.push('/inventory/receive-stock');
                    } else if (action == 'toggle_kind') {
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
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(content: Text(stocktakeError(e))),
                          );
                        }
                      }
                    } else if (action == 'troubleshoot') {
                      showHelpSheet(
                        context,
                        title: 'Coaster offline',
                        points: const [
                          'Check that the coaster has power and its LED turns on.',
                          'Confirm your venue Wi-Fi is online and in range.',
                          'If your Wi-Fi password changed, hold the BOOT button for 3 seconds while powering on to reconnect.',
                        ],
                      );
                    } else if (action == 'details') {
                      showDetailsDialog(
                        context,
                        title: name,
                        details: [
                          ('Type', '${data['kind'] ?? 'Coaster'}'),
                          ('Firmware', firmware),
                          (bluetooth ? 'Bluetooth ID' : 'MAC address', mac),
                        ],
                      );
                    }
                  },
                  itemBuilder: (_) => [
                    const PopupMenuItem(
                      value: 'measure',
                      child: Text('Measure product'),
                    ),
                    const PopupMenuItem(
                      value: 'receive',
                      child: Text('Receive stock'),
                    ),
                    if (ref.can('devices.manage') && !bluetooth)
                      PopupMenuItem(
                        value: 'toggle_kind',
                        child: Text(
                          'Use as ${data['kind'] == 'Station' ? 'Coaster' : 'Station'}',
                        ),
                      ),
                    if (!online && !bluetooth)
                      const PopupMenuItem(
                        value: 'troubleshoot',
                        child: Text('Troubleshoot'),
                      ),
                    const PopupMenuItem(
                      value: 'details',
                      child: Text('Device details'),
                    ),
                  ],
                ),
              ],
            ),
            if (!bluetooth) ...[
              const SizedBox(height: 12),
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
            ],
            if (currentBottleName != null) ...[
              const SizedBox(height: 12),
              InkWell(
                borderRadius: BorderRadius.circular(14),
                onTap: currentBottle?['id'] == null
                    ? null
                    : () => context.push(
                        '/inventory/bottle/${currentBottle!['id']}',
                      ),
                child: _ContextCard(
                  icon: Icons.local_drink_outlined,
                  title: 'Current bottle',
                  subtitle: currentBottleName,
                ),
              ),
            ],
          ],
        ),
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
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: AppTextStyles.caption),
          const SizedBox(height: 4),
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
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Icon(icon, color: AppColors.primaryDark),
          const SizedBox(width: 10),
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
          const Icon(Icons.chevron_right, color: AppColors.primaryDark),
        ],
      ),
    );
  }
}
