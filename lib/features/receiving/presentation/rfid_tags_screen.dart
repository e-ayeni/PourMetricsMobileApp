import 'package:flutter/material.dart';
import '../../../core/ui/ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/providers/dio_provider.dart';
import '../../../core/widgets/ux_helpers.dart';
import '../../auth/providers/auth_provider.dart';
import '../../stocktaking/data/stocktake_repository.dart';
import '../../stocktaking/providers/monitoring_provider.dart';
import '../data/receiving_repository.dart';
import 'receive_stock_screen.dart';

const _rfidHelpPoints = [
  'RFID tags let smart coasters identify bottles automatically during continuous monitoring.',
  'First register the actual tag IDs from your supplier list or RFID reader. Registering tags does not add stock.',
  'To link a tag to a received bottle, scan the bottle’s QR sticker (your phone camera reads the QR sticker, not the RFID chip), then select the RFID tag attached to it.',
  'Linking physical RFID tags requires a continuous monitoring plan.',
];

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
        ))
            .data,
      );
      if (mounted) {
        setState(() {
          _venue = venue;
          _tags = tags;
          _bottles = bottles;
          _loading = false;
          _error = null;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = receivingError(e);
          _loading = false;
        });
      }
    }
  }

  Future<void> _run(Future<void> Function() action) async {
    setState(() {
      _busy = true;
      _error = null;
    });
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
            'Bottle not available for linking. Receive this bottle first, or check if it already has an RFID tag.',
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
          'Confirm RFID tag $uid is attached to the selected bottle. Its QR sticker will still work for shift counts.',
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
      await ref.read(dioProvider).post(
        '/rfid-tags/${Uri.encodeComponent(uid)}/link',
        data: {'bottleId': bottle},
      );
      if (mounted) {
        setState(() {
          _uid = null;
          _bottle = null;
        });
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final unusedTags = _tags
        .where((t) => t['status'] == 'Issued' && t['bottleId'] == null)
        .toList();
    final unlinkedBottles =
        _bottles.where((b) => b['rfidUid'] == null).toList();

    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('RFID tags'),
          actions: const [
            HelpIconButton(title: 'RFID help', points: _rfidHelpPoints),
          ],
          bottom: const TabBar(
            tabs: [
              Tab(text: 'Link bottle'),
              Tab(text: 'Register tags'),
            ],
          ),
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : Column(
                children: [
                  if (_error != null)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                      child: InlineErrorBanner(message: _error!),
                    ),
                  if (_busy) const LinearProgressIndicator(),
                  Expanded(
                    child: TabBarView(
                      children: [
                        ListView(
                          padding: const EdgeInsets.all(16),
                          children: [
                            if (unusedTags.isEmpty)
                              const NoticeBanner(
                                message:
                                    'No unused RFID tags available. Open the Register tags tab to add purchased tag IDs first.',
                              ),
                            DropdownButtonFormField<String>(
                              key: ValueKey('uid-$_uid-${_tags.length}'),
                              initialValue: _uid,
                              isExpanded: true,
                              decoration: const InputDecoration(
                                labelText: 'Unused RFID ID',
                              ),
                              items: unusedTags
                                  .map(
                                    (t) => DropdownMenuItem(
                                      value: t['uid'] as String,
                                      child: Text(t['uid'] as String),
                                    ),
                                  )
                                  .toList(),
                              onChanged: _busy
                                  ? null
                                  : (v) => setState(() => _uid = v),
                            ),
                            const SizedBox(height: 12),
                            OutlinedButton.icon(
                              onPressed: _busy ? null : _scanBottle,
                              icon: const Icon(Icons.qr_code_scanner),
                              label: const Text('Scan bottle QR'),
                            ),
                            const SizedBox(height: 12),
                            DropdownButtonFormField<String>(
                              key: ValueKey(
                                'bottle-$_bottle-${_bottles.length}',
                              ),
                              initialValue: _bottle,
                              isExpanded: true,
                              decoration: const InputDecoration(
                                labelText: 'Received bottle',
                              ),
                              items: unlinkedBottles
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
                              onChanged: _busy
                                  ? null
                                  : (v) => setState(() => _bottle = v),
                            ),
                            const SizedBox(height: 16),
                            FilledButton(
                              onPressed:
                                  _busy || _uid == null || _bottle == null
                                      ? null
                                      : _link,
                              child: const Text('Link RFID tag'),
                            ),
                          ],
                        ),
                        ListView(
                          padding: const EdgeInsets.all(16),
                          children: [
                            TextField(
                              controller: _reference,
                              maxLength: 100,
                              decoration: const InputDecoration(
                                labelText: 'Supplier / batch reference',
                              ),
                              onChanged: (_) => setState(() {}),
                            ),
                            const SizedBox(height: 8),
                            TextField(
                              controller: _ids,
                              minLines: 3,
                              maxLines: 6,
                              decoration: const InputDecoration(
                                labelText: 'Actual RFID IDs (one per line)',
                              ),
                              onChanged: (_) => setState(() {}),
                            ),
                            const SizedBox(height: 12),
                            FilledButton(
                              onPressed: _busy ||
                                      _venue == null ||
                                      _reference.text.trim().isEmpty ||
                                      _ids.text.trim().isEmpty
                                  ? null
                                  : () => _run(() async {
                                        await ref.read(dioProvider).post(
                                          '/rfid-tags/batches',
                                          data: {
                                            'venueId': _venue,
                                            'batchReference':
                                                _reference.text.trim(),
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
                              child: const Text('Register tag IDs'),
                            ),
                            const SizedBox(height: 24),
                            PmSectionHeader(
                                'Registered tags · ${_tags.length}'),
                            if (_tags.isEmpty)
                              const Text('No RFID tags registered yet.'),
                            if (_tags.isNotEmpty)
                              PmListGroup(children: [
                                for (final t in _tags)
                                  PmListRow(
                                    title: t['uid'] as String,
                                    subtitle:
                                        StatusWords.sentence('${t['status']}'),
                                    trailing: PmStatusChip(
                                      label: t['bottleId'] == null
                                          ? 'Not linked'
                                          : 'Linked',
                                      tone: t['bottleId'] == null
                                          ? PmTone.neutral
                                          : PmTone.success,
                                      icon: t['bottleId'] == null
                                          ? Icons.link_off
                                          : Icons.link,
                                    ),
                                    onTap: () => showDetailsDialog(
                                      context,
                                      title: 'RFID tag details',
                                      details: [
                                        ('RFID ID', '${t['uid']}'),
                                        ('Status', '${t['status']}'),
                                        (
                                          'Bottle ID',
                                          '${t['bottleId'] ?? 'Not linked'}',
                                        ),
                                      ],
                                    ),
                                  ),
                              ]),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}
