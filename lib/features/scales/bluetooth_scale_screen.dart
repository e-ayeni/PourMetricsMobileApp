import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/widgets/error_view.dart';
import '../../core/widgets/ux_helpers.dart';
import '../auth/providers/permissions_provider.dart';
import '../devices/providers/devices_provider.dart';
import '../stocktaking/data/stocktake_repository.dart';
import '../stocktaking/providers/monitoring_provider.dart';
import 'lefu_scale_controller.dart';
import 'scale_connection_controls.dart';

const _scaleHelpPoints = [
  'Turn on Bluetooth and wake the scale so its display is lit.',
  'Keep the phone close to the scale and close other apps connected to it.',
  'Set the scale to grams (g) and zero the empty scale using its physical button before weighing.',
  'Once connected, name the scale so staff know which bar area it belongs to.',
];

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
    if (_saving || !scale.connected) return;
    if (_venue == null) {
      setState(() => _error = 'Select a venue before saving this scale.');
      return;
    }
    if (_name.text.trim().isEmpty) {
      setState(() => _error = 'Enter a scale name so staff can identify it.');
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
    if (!ref.can('devices.manage')) {
      return Scaffold(
        appBar: AppBar(title: const Text('Connect scale')),
        body: const Padding(
          padding: EdgeInsets.all(20),
          child: NoticeBanner(
            message:
                'You need Manage devices permission to add a scale. Ask your business administrator.',
          ),
        ),
      );
    }
    final accessState = ref.watch(monitoringAccessProvider);
    if (accessState.isLoading || accessState.hasError) {
      return Scaffold(
        appBar: AppBar(title: const Text('Connect scale')),
        body: accessState.isLoading
            ? const Center(child: CircularProgressIndicator())
            : ErrorView(
                message:
                    'Could not load your venues. Check your connection and try again.',
                onRetry: () => ref.invalidate(monitoringAccessProvider),
              ),
      );
    }
    final access = accessState.valueOrNull;
    final scale = ref.watch(lefuScaleProvider);
    _venue ??= access?.venueId;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Connect scale'),
        actions: const [
          HelpIconButton(title: 'Scale help', points: _scaleHelpPoints),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (!scale.connected) ...[
            Text(
              'Wake the scale, then tap Find Bluetooth scale.',
              style: Theme.of(context).textTheme.bodyLarge,
            ),
            const SizedBox(height: 16),
          ],
          const ScaleConnectionControls(),
          if (scale.connected) ...[
            const SizedBox(height: 20),
            if (access != null && access.venues.length > 1) ...[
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
              const SizedBox(height: 12),
            ],
            TextField(
              controller: _name,
              maxLength: 200,
              decoration: const InputDecoration(labelText: 'Scale name'),
              onChanged: (_) => setState(() {}),
            ),
            if (_error != null) InlineErrorBanner(message: _error!),
            const SizedBox(height: 8),
            FilledButton(
              onPressed: _saving || _name.text.trim().isEmpty ? null : _save,
              child: Text(_saving ? 'Saving…' : 'Use for bottle counts'),
            ),
          ],
        ],
      ),
    );
  }
}
