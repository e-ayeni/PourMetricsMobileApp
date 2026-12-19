import 'package:flutter/material.dart';
import '../../../core/ui/ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../core/widgets/error_view.dart';
import '../../../core/widgets/pour_loading_indicator.dart';
import '../../../core/widgets/ux_helpers.dart';
import '../../auth/providers/permissions_provider.dart';
import '../../stocktaking/data/stocktake_repository.dart';
import '../providers/devices_provider.dart';

const _devicesHelpPoints = [
  'Bluetooth scales are used for opening and closing shift counts and weighing empty bottles.',
  'PourMetrics coasters stay under bottles on the bar for continuous pour monitoring.',
  'Tap a device for help getting it online, its details, or to measure a product with it.',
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
              padding: const EdgeInsets.fromLTRB(
                  PmSpace.s4, PmSpace.s2, PmSpace.s4, 96),
              children: [
                if (!canManage)
                  const Padding(
                    padding: EdgeInsets.only(bottom: 12),
                    child: NoticeBanner(
                      message:
                          'Only staff who can manage devices can add a scale or coaster. You can still use the scales assigned to your counts.',
                    ),
                  ),
                if (offline > 0)
                  PmBanner(
                    tone: PmTone.danger,
                    title: offline == 1
                        ? '1 device offline'
                        : '$offline devices offline',
                    message:
                        'Check power and Wi-Fi. Tap a device for help getting it back online.',
                  ),
                Row(children: [
                  Expanded(
                      child: PmMetricTile(
                          label: 'Devices', value: '${list.length}')),
                  const SizedBox(width: PmSpace.s2),
                  Expanded(
                    child: PmMetricTile(
                      label: 'Online',
                      value: '$online',
                      delta: online == list.length && list.isNotEmpty
                          ? 'All working'
                          : null,
                      deltaTone: PmTone.success,
                      deltaIcon: Icons.check,
                    ),
                  ),
                  const SizedBox(width: PmSpace.s2),
                  Expanded(
                    child: PmMetricTile(
                      label: 'Offline',
                      value: '$offline',
                      delta: offline > 0 ? 'Needs a look' : null,
                      deltaTone: PmTone.danger,
                      deltaIcon: Icons.error_outline,
                    ),
                  ),
                ]),
                const SizedBox(height: PmSpace.s4),
                const PmSectionHeader('Your devices'),
                if (list.isEmpty)
                  PmEmptyState(
                    title: 'No devices yet',
                    message: canManage
                        ? 'Connect a Bluetooth scale for shift counts, or a coaster for live pours.'
                        : 'Ask a manager to connect a scale or coaster.',
                    icon: Icons.sensors,
                    actionLabel:
                        canManage ? 'Connect a scale or coaster' : null,
                    onAction: canManage ? () => _addDevice(context) : null,
                  )
                else
                  PmListGroup(children: [
                    for (final device in list) _DeviceRow(data: device),
                  ]),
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
              Padding(
                padding: const EdgeInsets.fromLTRB(
                    PmSpace.s5, 0, PmSpace.s5, PmSpace.s2),
                child: Text('What are you connecting?', style: PmText.title),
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

class _DeviceRow extends ConsumerWidget {
  const _DeviceRow({required this.data});

  final Map<String, dynamic> data;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.pm;
    final bluetooth = data['bluetoothIdentifier'] != null;
    final name = data['coasterName'] as String? ??
        data['barLocation'] as String? ??
        'Coaster';
    final venueName = data['venueName'] as String?;
    final location = data['barLocation'] as String?;
    final online = DevicesScreen._isOnline(data);
    final batteryV = (data['batteryVoltage'] as num?)?.toDouble() ?? 0;
    final batteryPct = ((batteryV - 3.0) / 0.7).clamp(0.0, 1.0);
    final lastSeen = data['lastSeenAt'] as String?;
    final bottle = (data['currentBottle'] as Map?)?['productName'] as String?;
    final facts = <String>[
      if (location != null && location.isNotEmpty && location != name) location,
      if (venueName != null && venueName.isNotEmpty) venueName,
      if (!bluetooth) 'Battery ${PmFormat.percent(batteryPct)}',
      if (!bluetooth)
        lastSeen == null
            ? 'Never seen'
            : 'Seen ${PmFormat.relative(DateTime.parse(lastSeen))}',
      if (bottle != null) bottle,
    ];
    final (String label, PmTone tone, IconData icon) = bluetooth
        ? ('Scale', PmTone.neutral, Icons.scale_outlined)
        : online
            ? (
                batteryPct <= 0.15 ? 'Low battery' : 'Online',
                batteryPct <= 0.15 ? PmTone.attention : PmTone.success,
                batteryPct <= 0.15
                    ? Icons.battery_alert
                    : Icons.check_circle_outline,
              )
            : ('Offline', PmTone.danger, Icons.sensors_off);
    return PmListRow(
      leading: Container(
        width: 40,
        height: 40,
        decoration: BoxDecoration(
          color: c.surfaceSunken,
          borderRadius: PmRadius.smAll,
        ),
        child: Icon(
          bluetooth ? Icons.scale_outlined : Icons.sensors,
          color: online || bluetooth ? c.ink : c.inkMuted,
        ),
      ),
      title: name,
      subtitle: facts.join(' · '),
      trailing: PmStatusChip(label: label, tone: tone, icon: icon),
      onTap: () => _actions(context, ref,
          name: name, bluetooth: bluetooth, online: online),
    );
  }

  Future<void> _actions(
    BuildContext context,
    WidgetRef ref, {
    required String name,
    required bool bluetooth,
    required bool online,
  }) async {
    final id = data['id']?.toString() ?? '';
    final venueId = data['venueId']?.toString();
    final venueName = data['venueName'] as String?;
    final currentBottle = data['currentBottle'] as Map<String, dynamic>?;
    final firmware = data['firmwareVersion'] as String? ?? '—';
    final mac = data['bluetoothIdentifier'] as String? ??
        data['macAddress'] as String? ??
        '—';
    final actions = <(String, IconData, String)>[
      if (!online && !bluetooth)
        ('troubleshoot', Icons.build_outlined, 'Get it back online'),
      if (currentBottle?['id'] != null)
        (
          'bottle',
          Icons.local_drink_outlined,
          'Current bottle: ${currentBottle!['productName'] ?? 'Bottle'}'
        ),
      ('measure', Icons.straighten, 'Measure a product'),
      ('receive', Icons.add_box_outlined, 'Receive stock'),
      if (ref.can('devices.manage') && !bluetooth)
        (
          'toggle_kind',
          Icons.swap_horiz,
          'Use as ${data['kind'] == 'Station' ? 'coaster' : 'station'}'
        ),
      ('details', Icons.info_outline, 'Device details'),
    ];
    final action = await showModalBottomSheet<String>(
      context: context,
      builder: (sheet) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                  PmSpace.s5, 0, PmSpace.s5, PmSpace.s2),
              child: Text(name, style: PmText.title),
            ),
            for (final a in actions)
              ListTile(
                leading: Icon(a.$2),
                title: Text(a.$3),
                onTap: () => Navigator.pop(sheet, a.$1),
              ),
            const SizedBox(height: PmSpace.s2),
          ],
        ),
      ),
    );
    if (action == null || !context.mounted) return;
    switch (action) {
      case 'measure':
        context.push(Uri(
          path: '/inventory/add-product',
          queryParameters: {
            'mode': 'guided',
            'deviceId': id,
            'deviceName': name,
            if (venueId != null) 'venueId': venueId,
            if (venueName != null) 'venueName': venueName,
          },
        ).toString());
      case 'receive':
        context.push('/inventory/receive-stock');
      case 'bottle':
        context.push('/inventory/bottle/${currentBottle!['id']}');
      case 'toggle_kind':
        try {
          await ref.read(stocktakeRepositoryProvider).deviceKind(
                id,
                data['kind'] == 'Station' ? 'Coaster' : 'Station',
              );
          ref.invalidate(devicesListProvider);
        } catch (e) {
          if (context.mounted) {
            showPmSnack(context, stocktakeError(e), tone: PmTone.danger);
          }
        }
      case 'troubleshoot':
        await showHelpSheet(
          context,
          title: 'Get the coaster back online',
          points: const [
            'Check the coaster has power and its light is on.',
            'Check the venue Wi-Fi is working and in range.',
            'If the Wi-Fi password changed, hold the BOOT button for 3 seconds while powering on to reconnect.',
          ],
        );
      case 'details':
        await showDetailsDialog(
          context,
          title: name,
          details: [
            ('Type', '${data['kind'] ?? 'Coaster'}'),
            ('Firmware', firmware),
            (bluetooth ? 'Bluetooth ID' : 'MAC address', mac),
          ],
        );
    }
  }
}
