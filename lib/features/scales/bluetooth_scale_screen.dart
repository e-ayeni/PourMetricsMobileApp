import '../auth/providers/permissions_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../stocktaking/providers/monitoring_provider.dart';
import '../stocktaking/data/stocktake_repository.dart';
import '../devices/providers/devices_provider.dart';
import 'lefu_scale_controller.dart';
import 'scale_connection_controls.dart';

class BluetoothScaleScreen extends ConsumerStatefulWidget {
  const BluetoothScaleScreen({super.key});
  @override
  ConsumerState<BluetoothScaleScreen> createState() => _BluetoothScaleState();
}

class _BluetoothScaleState extends ConsumerState<BluetoothScaleScreen> {
  final _name = TextEditingController(text: 'Bottle count scale');
  String? _venue, _error;
  bool _saving = false;
  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!ref.readCan('devices.manage')) return;
    final scale = ref.read(lefuScaleProvider);
    if (_saving ||
        !scale.connected ||
        _venue == null ||
        _name.text.trim().isEmpty) {
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await ref
          .read(stocktakeRepositoryProvider)
          .registerBluetoothStation(
            _venue!,
            scale.connectedDevice!.id,
            _name.text.trim(),
          );
      ref.invalidate(devicesListProvider);
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) setState(() => _error = stocktakeError(e));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!ref.can('devices.manage'))
      return Scaffold(
        appBar: AppBar(title: const Text('Add scale')),
        body: const Center(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Text(
              'You need Manage devices permission to add or assign a scale. Ask your business administrator.',
            ),
          ),
        ),
      );
    final accessState = ref.watch(monitoringAccessProvider);
    if (accessState.isLoading || accessState.hasError) {
      return Scaffold(
        appBar: AppBar(title: const Text('Add Bluetooth scale')),
        body: Center(
          child: accessState.isLoading
              ? const CircularProgressIndicator()
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text(
                      'Could not load venue access. Check your connection.',
                    ),
                    TextButton(
                      onPressed: () => ref.invalidate(monitoringAccessProvider),
                      child: const Text('Retry'),
                    ),
                  ],
                ),
        ),
      );
    }
    final access = accessState.valueOrNull;
    final scale = ref.watch(lefuScaleProvider);
    _venue ??= access?.venueId;
    return Scaffold(
      appBar: AppBar(title: const Text('Add Bluetooth scale')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text(
            'For opening and closing stock counts. Turn on Bluetooth, wake the scale so its display is lit, and keep it close to your phone. Close any other app connected to the scale.',
          ),
          const SizedBox(height: 16),
          const ScaleConnectionControls(),
          const SizedBox(height: 16),
          if (access != null && access.venues.isNotEmpty)
            DropdownButtonFormField<String>(
              initialValue: _venue,
              decoration: const InputDecoration(labelText: 'Venue'),
              items: access.venues
                  .map(
                    (v) => DropdownMenuItem(
                      value: v['id'] as String,
                      child: Text(v['name'] as String),
                    ),
                  )
                  .toList(),
              onChanged: _saving
                  ? null
                  : (v) {
                      setState(() => _venue = v);
                      ref.read(selectedVenueProvider.notifier).state = v;
                    },
            ),
          TextField(
            controller: _name,
            maxLength: 200,
            decoration: const InputDecoration(labelText: 'Station name'),
          ),
          if (_error != null) Text(_error!),
          FilledButton(
            onPressed: _saving || !scale.connected ? null : _save,
            child: Text(_saving ? 'Saving…' : 'Use for bottle counts'),
          ),
        ],
      ),
    );
  }
}
