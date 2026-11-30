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
    final access = ref.watch(monitoringAccessProvider).valueOrNull;
    final scale = ref.watch(lefuScaleProvider);
    _venue ??= access?.venueId;
    return Scaffold(
      appBar: AppBar(title: const Text('Add Bluetooth scale')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text('Wake the scale and keep it close to your phone.'),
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
              onChanged: _saving ? null : (v) => setState(() => _venue = v),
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
