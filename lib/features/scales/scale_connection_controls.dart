import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'lefu_scale_controller.dart';

class ScaleConnectionControls extends ConsumerWidget {
  const ScaleConnectionControls({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scale = ref.watch(lefuScaleProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (scale.error != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Text(
              scale.error!,
              semanticsLabel: scale.error,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
        if (scale.connected) ...[
          Text('Connected to ${scale.connectedDevice!.name}'),
          if (scale.usesBroadcast)
            const Text(
              'Select g (grams) and zero the empty platform using the scale buttons. Keep the scale awake while counting.',
            ),
          if (scale.lastReading != null)
            Text(
              scale.lastReading!.overloaded
                  ? 'Scale overloaded — remove the load'
                  : '${scale.lastReading!.grams.toStringAsFixed(1)} g',
              style: Theme.of(context).textTheme.headlineSmall,
            ),
          TextButton(
            onPressed: scale.disconnect,
            child: const Text('Disconnect scale'),
          ),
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
            (device) => ListTile(
              title: Text(device.name),
              subtitle: Text(device.id),
              trailing: const Icon(Icons.bluetooth),
              onTap: scale.connecting ? null : () => scale.connect(device.id),
            ),
          ),
        ],
      ],
    );
  }
}
