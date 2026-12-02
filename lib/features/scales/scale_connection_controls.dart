import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/constants/app_colors.dart';
import '../../core/widgets/ux_helpers.dart';
import 'lefu_scale_controller.dart';

class ScaleConnectionControls extends ConsumerWidget {
  const ScaleConnectionControls({super.key, this.compact = false});
  final bool compact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scale = ref.watch(lefuScaleProvider);
    if (compact && scale.connected) {
      return Row(
        children: [
          const Icon(
            Icons.bluetooth_connected,
            size: 18,
            color: AppColors.success,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              scale.connectedDevice!.name,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
          IconButton(
            tooltip: 'Disconnect scale',
            onPressed: scale.disconnect,
            icon: const Icon(Icons.link_off, size: 20),
          ),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (scale.error != null) InlineErrorBanner(message: scale.error!),
        if (scale.connected) ...[
          Row(
            children: [
              const Icon(
                Icons.bluetooth_connected,
                size: 20,
                color: AppColors.success,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Connected to ${scale.connectedDevice!.name}',
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
              IconButton(
                tooltip: 'Disconnect scale',
                onPressed: scale.disconnect,
                icon: const Icon(Icons.link_off, size: 20),
              ),
            ],
          ),
          if (scale.lastReading != null) ...[
            const SizedBox(height: 8),
            if (scale.lastReading!.overloaded)
              const InlineErrorBanner(
                message: 'Scale overloaded. Remove the item to continue.',
              )
            else
              Text(
                '${scale.lastReading!.grams.toStringAsFixed(1)} g',
                style: Theme.of(context).textTheme.headlineSmall,
              ),
          ],
        ] else ...[
          FilledButton.icon(
            onPressed: scale.scanning || scale.connecting ? null : scale.scan,
            icon: const Icon(Icons.bluetooth_searching),
            label: Text(
              scale.connecting
                  ? 'Connecting…'
                  : scale.scanning
                  ? scale.scanStatus ?? 'Searching…'
                  : 'Find Bluetooth scale',
            ),
          ),
          if (scale.scanning)
            TextButton(
              onPressed: scale.stopScan,
              child: const Text('Stop search'),
            ),
          ...scale.devices.map(
            (device) => Card(
              margin: const EdgeInsets.only(top: 8),
              child: ListTile(
                leading: const Icon(
                  Icons.bluetooth,
                  color: AppColors.primaryDark,
                ),
                title: Text(device.name),
                subtitle: const Text('Tap to connect'),
                trailing: IconButton(
                  tooltip: 'Scale details',
                  icon: const Icon(Icons.info_outline, size: 20),
                  onPressed: () => showDetailsDialog(
                    context,
                    title: device.name,
                    details: [('Bluetooth ID', device.id)],
                  ),
                ),
                onTap: scale.connecting ? null : () => scale.connect(device.id),
              ),
            ),
          ),
        ],
      ],
    );
  }
}
