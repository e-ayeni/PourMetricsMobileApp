import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/providers/dio_provider.dart';
import '../../auth/providers/auth_provider.dart';
import '../../stocktaking/providers/monitoring_provider.dart';
import '../../stocktaking/data/stocktake_repository.dart';
import '../data/receiving_repository.dart';
import 'receive_stock_screen.dart';

class RfidTagsScreen extends ConsumerStatefulWidget {
  const RfidTagsScreen({super.key});
  @override
  ConsumerState<RfidTagsScreen> createState() => _RfidTagsState();
}

class _RfidTagsState extends ConsumerState<RfidTagsScreen> {
  final _reference = TextEditingController(), _ids = TextEditingController();
  String? _venue, _uid, _bottle, _error;
  bool _loading = true, _busy = false;
  List<Map<String, dynamic>> _tags = [], _bottles = [];
  @override
  void initState() {
    super.initState();
    Future.microtask(_load);
  }

  @override
  void dispose() {
    _reference.dispose();
    _ids.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      await ref.read(authProvider.future);
      final access = await ref.read(monitoringAccessProvider.future);
      final venue = access?.venueId;
      if (venue == null) throw StateError('Select a venue in Shifts first.');
      final dio = ref.read(dioProvider);
      final tags = objects(
        (await dio.get('/rfid-tags', queryParameters: {'venueId': venue})).data,
      );
      final bottles = objects(
        (await dio.get(
          '/rfid-tags/bottles',
          queryParameters: {'venueId': venue},
        )).data,
      );
      if (mounted)
        setState(() {
          _venue = venue;
          _tags = tags;
          _bottles = bottles;
          _loading = false;
          _error = null;
        });
    } catch (e) {
      if (mounted)
        setState(() {
          _error = receivingError(e);
          _loading = false;
        });
    }
  }

  Future<void> _run(Future<void> Function() action) async {
    setState(() => _busy = true);
    try {
      await action();
      await _load();
    } catch (e) {
      if (mounted) setState(() => _error = receivingError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _scanBottle() async {
    final qr = await ref.read(receivingScannerProvider)(context, true);
    if (qr == null || !mounted) return;
    final matches = _bottles
        .where(
          (b) =>
              b['qrCode'].toString().toUpperCase() == qr.trim().toUpperCase(),
        )
        .toList();
    if (matches.length != 1 || matches.single['rfidUid'] != null) {
      setState(
        () => _error =
            'Receive this bottle first, or check whether it already has an RFID tag.',
      );
      return;
    }
    setState(() {
      _bottle = matches.single['id'] as String;
      _error = null;
    });
  }

  Future<void> _link() async {
    final uid = _uid, bottle = _bottle;
    if (uid == null || bottle == null) return;
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Confirm RFID link'),
        content: Text(
          'Check that physical RFID $uid is attached to the selected bottle. Its QR identity will remain available for stock counts.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Confirm link'),
          ),
        ],
      ),
    );
    if (confirm != true || !mounted) return;
    await _run(() async {
      await ref
          .read(dioProvider)
          .post(
            '/rfid-tags/${Uri.encodeComponent(uid)}/link',
            data: {'bottleId': bottle},
          );
      if (mounted)
        setState(() {
          _uid = null;
          _bottle = null;
        });
    });
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('RFID tags')),
    body: _loading
        ? const Center(child: CircularProgressIndicator())
        : ListView(
            padding: const EdgeInsets.all(16),
            children: [
              const Text(
                'Register actual IDs from purchased RFID tags, using the supplier list or an RFID reader. The camera scans the bottle QR, not the RFID chip. Registering an RFID creates no stock. Linking requires continuous monitoring.',
              ),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Text(
                    _error!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
              const SizedBox(height: 16),
              Text(
                'Register purchased tags',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              TextField(
                controller: _reference,
                maxLength: 100,
                decoration: const InputDecoration(
                  labelText: 'Supplier / batch reference',
                ),
                onChanged: (_) => setState(() {}),
              ),
              TextField(
                controller: _ids,
                minLines: 3,
                maxLines: 6,
                decoration: const InputDecoration(
                  labelText: 'Actual RFID IDs (one per line)',
                ),
                onChanged: (_) => setState(() {}),
              ),
              FilledButton(
                onPressed:
                    _busy ||
                        _venue == null ||
                        _reference.text.trim().isEmpty ||
                        _ids.text.trim().isEmpty
                    ? null
                    : () => _run(() async {
                        await ref
                            .read(dioProvider)
                            .post(
                              '/rfid-tags/batches',
                              data: {
                                'venueId': _venue,
                                'batchReference': _reference.text.trim(),
                                'uids': _ids.text
                                    .split(RegExp(r'\r?\n'))
                                    .map((s) => s.trim())
                                    .where((s) => s.isNotEmpty)
                                    .toList(),
                              },
                            );
                        _reference.clear();
                        _ids.clear();
                      }),
                child: const Text('Register actual IDs'),
              ),
              const SizedBox(height: 24),
              Text(
                'Link to a received bottle',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              DropdownButtonFormField<String>(
                key: ValueKey('uid-$_uid-${_tags.length}'),
                initialValue: _uid,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Unused RFID ID'),
                items: _tags
                    .where(
                      (t) => t['status'] == 'Issued' && t['bottleId'] == null,
                    )
                    .map(
                      (t) => DropdownMenuItem(
                        value: t['uid'] as String,
                        child: Text(t['uid'] as String),
                      ),
                    )
                    .toList(),
                onChanged: _busy ? null : (v) => setState(() => _uid = v),
              ),
              OutlinedButton.icon(
                onPressed: _busy ? null : _scanBottle,
                icon: const Icon(Icons.qr_code_scanner),
                label: const Text('Scan received bottle QR'),
              ),
              DropdownButtonFormField<String>(
                key: ValueKey('bottle-$_bottle-${_bottles.length}'),
                initialValue: _bottle,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Received bottle'),
                items: _bottles
                    .where((b) => b['rfidUid'] == null)
                    .map(
                      (b) => DropdownMenuItem(
                        value: b['id'] as String,
                        child: Text(
                          '${b['productName']} · ${b['qrCode']}',
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    )
                    .toList(),
                onChanged: _busy ? null : (v) => setState(() => _bottle = v),
              ),
              FilledButton(
                onPressed: _busy || _uid == null || _bottle == null
                    ? null
                    : _link,
                child: const Text('Link physical RFID'),
              ),
              const SizedBox(height: 24),
              Text(
                'Registered RFID IDs',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              if (_tags.isEmpty)
                const Text('No purchased RFID tags registered.'),
              ..._tags.map(
                (t) => ListTile(
                  title: Text(t['uid'] as String),
                  subtitle: Text(
                    '${t['status']} · ${t['bottleId'] ?? 'Not linked'}',
                  ),
                ),
              ),
            ],
          ),
  );
}
