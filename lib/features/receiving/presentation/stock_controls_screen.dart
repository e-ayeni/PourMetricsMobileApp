import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../../core/providers/dio_provider.dart';
import '../../../core/widgets/ux_helpers.dart';
import '../../auth/providers/auth_provider.dart';
import '../../auth/providers/permissions_provider.dart';
import '../../stocktaking/data/stocktake_repository.dart';
import '../../stocktaking/providers/monitoring_provider.dart';
import '../data/receiving_repository.dart';

const _controlsHelpPoints = [
  'Deliveries: an approved delivery defines which products and quantities can be received. Business Admins can approve and receive deliveries; other staff need manager approval first.',
  'Exceptions: unplanned stock requests stay pending without adding usable stock until your manager inspects and approves them.',
  'QR labels: issue unused 40 × 40 mm labels to this venue before receiving. Issuing labels does not approve a delivery.',
];

class StockControlsScreen extends ConsumerStatefulWidget {
  const StockControlsScreen({super.key});
  @override
  ConsumerState<StockControlsScreen> createState() => _StockControlsState();
}

class _StockControlsState extends ConsumerState<StockControlsScreen> {
  String? _venue, _user, _error;
  int _org = 0;
  bool _loading = true, _busy = false, _isAdmin = false;
  List<Map<String, dynamic>> _deliveries = [],
      _exceptions = [],
      _products = [],
      _batches = [];

  @override
  void initState() {
    super.initState();
    Future.microtask(_load);
  }

  Future<void> _load() async {
    try {
      await ref.read(authProvider.future);
      await ref.read(staffAccessProvider.future);
      final access = await ref.read(monitoringAccessProvider.future);
      final venue = access?.venueId;
      if (venue == null) throw StateError('Select a venue in Shifts first.');
      final dio = ref.read(dioProvider);
      final actor = object((await dio.get('/users/me')).data);
      final receiving = object(
        (await dio.get(
          '/receiving/access',
          queryParameters: {'venueId': venue},
        ))
            .data,
      );
      final readDeliveries = [
        'stock.receive',
        'deliveries.view',
        'deliveries.manage',
        'deliveries.approve',
        'receiving.exceptions.approve',
      ].any(ref.readCan);
      final deliveries = readDeliveries
          ? objects(
              (await dio.get(
                '/receiving/deliveries',
                queryParameters: {'venueId': venue},
              ))
                  .data,
            )
          : <Map<String, dynamic>>[];
      final products = readDeliveries
          ? objects(
              (await dio.get(
                '/receiving/delivery-products',
                queryParameters: {'venueId': venue},
              ))
                  .data,
            )
          : <Map<String, dynamic>>[];
      final exceptions = [
        'stock.receive',
        'deliveries.view',
        'receiving.exceptions.approve',
      ].any(ref.readCan)
          ? objects(
              (await dio.get(
                '/receiving/exceptions',
                queryParameters: {'venueId': venue},
              ))
                  .data,
            )
          : <Map<String, dynamic>>[];
      final batches = ['qr.view', 'qr.issue', 'qr.print'].any(ref.readCan)
          ? objects(
              (await dio.get('/qr-batches')).data,
            ).where((b) => b['venueId'] == venue).toList()
          : <Map<String, dynamic>>[];
      if (mounted) {
        setState(() {
          _venue = venue;
          _org = receiving['orgId'] as int;
          _user = actor['id'] as String;
          _isAdmin = (actor['role'] as String?) == 'Admin';
          _deliveries = deliveries;
          _products = products;
          _exceptions = exceptions;
          _batches = batches;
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

  String _product(dynamic id) =>
      _products.where((p) => p['id'] == id).firstOrNull?['name'] as String? ??
      id.toString();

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

  Future<String?> _reason(String title) async {
    var text = '';
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, update) => AlertDialog(
          title: Text(title),
          content: TextField(
            maxLength: 500,
            decoration: const InputDecoration(labelText: 'Decision reason'),
            onChanged: (v) => update(() => text = v),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: text.trim().isEmpty
                  ? null
                  : () => Navigator.pop(ctx, text.trim()),
              child: const Text('Confirm'),
            ),
          ],
        ),
      ),
    );
    return result;
  }

  Future<void> _decide(
    Map<String, dynamic> row,
    bool exception,
    bool approve,
  ) async {
    final reason = await _reason(
      exception
          ? (approve
              ? 'Approve this exact stock request?'
              : 'Reject this stock request?')
          : (approve ? 'Approve expected delivery?' : 'Close delivery?'),
    );
    if (reason == null || !mounted) return;
    await _run(() async {
      await ref.read(dioProvider).post(
        exception
            ? '/receiving/exceptions/${row['id']}/${approve ? 'approve' : 'reject'}'
            : '/receiving/deliveries/${row['id']}/${approve ? 'approve' : 'close'}',
        data: {
          'reason': reason,
          if (!exception) 'expectedVersion': row['version'],
        },
      );
    });
  }

  Future<void> _createDelivery() async {
    var reference = '', supplier = '';
    final lines = <Map<String, dynamic>>[
      {'productId': null, 'quantity': 1},
    ];
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, update) => AlertDialog(
          title: const Text('Expected delivery'),
          content: SizedBox(
            width: 500,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    decoration: const InputDecoration(
                      labelText: 'Purchase / delivery reference',
                    ),
                    maxLength: 100,
                    onChanged: (v) => update(() => reference = v),
                  ),
                  TextField(
                    decoration: const InputDecoration(labelText: 'Supplier'),
                    maxLength: 200,
                    onChanged: (v) => update(() => supplier = v),
                  ),
                  for (var i = 0; i < lines.length; i++)
                    Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: Column(
                        children: [
                          DropdownButtonFormField<String>(
                            initialValue: lines[i]['productId'] as String?,
                            isExpanded: true,
                            decoration: const InputDecoration(
                              labelText: 'Product and bottle size',
                            ),
                            items: _products
                                .map(
                                  (p) => DropdownMenuItem(
                                    value: p['id'] as String,
                                    child: Text(
                                      '${p['name']} · ${p['bottleVolumeMl']} ml',
                                    ),
                                  ),
                                )
                                .toList(),
                            onChanged: (v) =>
                                update(() => lines[i]['productId'] = v),
                          ),
                          const SizedBox(height: 8),
                          TextFormField(
                            initialValue: '1',
                            decoration: const InputDecoration(
                              labelText: 'Expected bottle quantity',
                            ),
                            keyboardType: TextInputType.number,
                            onChanged: (v) => update(
                              () => lines[i]['quantity'] = int.tryParse(v) ?? 0,
                            ),
                          ),
                        ],
                      ),
                    ),
                  TextButton(
                    onPressed: lines.length >= 100
                        ? null
                        : () => update(
                              () =>
                                  lines.add({'productId': null, 'quantity': 1}),
                            ),
                    child: const Text('Add product'),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: reference.trim().isEmpty ||
                      supplier.trim().isEmpty ||
                      lines.any(
                        (l) =>
                            l['productId'] == null ||
                            (l['quantity'] as int) < 1,
                      )
                  ? null
                  : () => Navigator.pop(ctx, true),
              child: const Text('Create draft'),
            ),
          ],
        ),
      ),
    );
    if (ok == true && mounted) {
      await _run(() async {
        await ref.read(dioProvider).post(
          '/receiving/deliveries',
          data: {
            'venueId': _venue,
            'reference': reference.trim(),
            'supplier': supplier.trim(),
            'lines': lines,
          },
        );
      });
    }
  }

  Future<void> _issue() async {
    var reference = '', count = '50';
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, update) => AlertDialog(
          title: const Text('Issue QR labels'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                '40 × 40 mm labels. Issuing labels does not approve a delivery.',
              ),
              const SizedBox(height: 12),
              TextField(
                decoration: const InputDecoration(labelText: 'Batch reference'),
                maxLength: 100,
                onChanged: (v) => update(() => reference = v),
              ),
              TextFormField(
                initialValue: '50',
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Label quantity (1–1000)',
                ),
                onChanged: (v) => update(() => count = v),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: reference.trim().isEmpty ||
                      (int.tryParse(count) ?? 0) < 1 ||
                      (int.tryParse(count) ?? 0) > 1000
                  ? null
                  : () => Navigator.pop(ctx, true),
              child: const Text('Generate preview'),
            ),
          ],
        ),
      ),
    );
    if (ok == true && mounted) {
      await _run(() async {
        final preview = object(
          (await ref.read(dioProvider).post(
            '/qr-batches/preview',
            data: {
              'orgId': _org,
              'venueId': _venue,
              'batchReference': reference.trim(),
              'count': int.parse(count),
              'labelWidthMm': 40,
              'labelHeightMm': 40,
            },
          ))
              .data,
        );
        if (!mounted) return;
        bool reviewed = false;
        final confirm = await showDialog<bool>(
          context: context,
          builder: (ctx) => StatefulBuilder(
            builder: (ctx, update) => AlertDialog(
              title: const Text('Review QR labels'),
              content: SizedBox(
                width: 400,
                child: SingleChildScrollView(
                  child: Column(
                    children: [
                      Text(
                        '${preview['venueName']} · ${(preview['codes'] as List).length} labels',
                      ),
                      ...objects(preview['samples']).map(
                        (p) => Column(
                          children: [
                            Image.memory(
                              base64Decode(
                                (p['pngDataUrl'] as String).split(',').last,
                              ),
                              width: 140,
                              height: 140,
                            ),
                            SelectableText(p['code'] as String),
                          ],
                        ),
                      ),
                      ExpansionTile(
                        title: const Text('All identifiers'),
                        children: (preview['codes'] as List)
                            .map((c) => SelectableText(c as String))
                            .toList(),
                      ),
                      CheckboxListTile(
                        title: const Text('I reviewed this batch and venue'),
                        value: reviewed,
                        onChanged: (v) => update(() => reviewed = v == true),
                      ),
                    ],
                  ),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx, false),
                  child: const Text('Cancel'),
                ),
                FilledButton(
                  onPressed: reviewed ? () => Navigator.pop(ctx, true) : null,
                  child: const Text('Register labels'),
                ),
              ],
            ),
          ),
        );
        if (confirm == true) {
          await ref.read(dioProvider).post(
            '/qr-batches/confirm',
            data: {'previewToken': preview['previewToken']},
          );
        }
      });
    }
  }

  Future<void> _batch(Map<String, dynamic> batch) async {
    await _run(() async {
      final detail = object(
        (await ref.read(dioProvider).get('/qr-batches/${batch['id']}')).data,
      );
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(batch['batchReference'] as String),
          content: SizedBox(
            width: 400,
            child: SingleChildScrollView(
              child: Column(
                children: [
                  ...objects(detail['samples']).map(
                    (p) => Column(
                      children: [
                        Image.memory(
                          base64Decode(
                            (p['pngDataUrl'] as String).split(',').last,
                          ),
                          width: 140,
                          height: 140,
                        ),
                        SelectableText(p['code'] as String),
                      ],
                    ),
                  ),
                  ...objects(detail['labels']).map(
                    (l) => ListTile(
                      title: SelectableText(l['code'] as String),
                      subtitle: Text(l['status'] as String),
                    ),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            if (ref.readCan('qr.print'))
              TextButton(
                onPressed: () => launchUrl(
                  Uri.parse(
                    'https://app.pourmetrics.uk/qr-labels/${batch['id']}',
                  ),
                  mode: LaunchMode.externalApplication,
                ),
                child: const Text('Print / export on web'),
              ),
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Close'),
            ),
          ],
        ),
      );
    });
  }

  @override
  Widget build(BuildContext context) => DefaultTabController(
        length: 3,
        child: Scaffold(
          appBar: AppBar(
            title: const Text('Deliveries & QR labels'),
            actions: [
              const HelpIconButton(
                title: 'Deliveries & QR labels help',
                points: _controlsHelpPoints,
              ),
              IconButton(
                onPressed: _busy ? null : _load,
                icon: const Icon(Icons.refresh),
                tooltip: 'Refresh',
              ),
            ],
            bottom: const TabBar(
              tabs: [
                Tab(text: 'Deliveries'),
                Tab(text: 'Exceptions'),
                Tab(text: 'QR labels'),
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
                              if (ref.can('deliveries.manage')) ...[
                                FilledButton(
                                  onPressed: _busy ? null : _createDelivery,
                                  child: const Text('Prepare delivery'),
                                ),
                                const SizedBox(height: 12),
                              ],
                              if (_deliveries.isEmpty)
                                const Padding(
                                  padding: EdgeInsets.symmetric(vertical: 16),
                                  child: Text(
                                    'No expected deliveries for this venue.',
                                  ),
                                ),
                              ..._deliveries.map(
                                (d) => Card(
                                  child: ExpansionTile(
                                    title: Text(
                                      '${d['reference']} · ${d['status']}',
                                    ),
                                    subtitle: Text('${d['supplier']}'),
                                    children: [
                                      ...objects(d['lines']).map(
                                        (l) => ListTile(
                                          title: Text(_product(l['productId'])),
                                          subtitle: Text(
                                            'Approved ${l['quantity']} · Received ${(d['received'] as Map)[l['productId']] ?? 0}',
                                          ),
                                        ),
                                      ),
                                      if (d['approvedBy'] == _user && !_isAdmin)
                                        const Padding(
                                          padding: EdgeInsets.symmetric(
                                            horizontal: 16,
                                          ),
                                          child: NoticeBanner(
                                            message:
                                                'You approved this delivery. Another team member must receive it.',
                                          ),
                                        ),
                                      Padding(
                                        padding: const EdgeInsets.fromLTRB(
                                          12,
                                          0,
                                          12,
                                          8,
                                        ),
                                        child: Wrap(
                                          spacing: 8,
                                          children: [
                                            if (ref.can('deliveries.approve') &&
                                                d['status'] == 'Draft')
                                              FilledButton(
                                                onPressed: _busy
                                                    ? null
                                                    : () =>
                                                        _decide(d, false, true),
                                                child: const Text(
                                                  'Approve delivery',
                                                ),
                                              ),
                                            if (ref.can('deliveries.approve') &&
                                                d['status'] == 'Approved')
                                              OutlinedButton(
                                                onPressed: _busy
                                                    ? null
                                                    : () => _decide(
                                                        d, false, false),
                                                child: const Text(
                                                    'Close delivery'),
                                              ),
                                            TextButton(
                                              onPressed: () =>
                                                  showDetailsDialog(
                                                context,
                                                title: '${d['reference']}',
                                                details: [
                                                  (
                                                    'Supplier',
                                                    '${d['supplier']}'
                                                  ),
                                                  ('Status', '${d['status']}'),
                                                  (
                                                    'Created by',
                                                    '${d['createdBy'] ?? '—'}',
                                                  ),
                                                  (
                                                    'Approved by',
                                                    '${d['approvedBy'] ?? 'Not approved'}',
                                                  ),
                                                ],
                                              ),
                                              child: const Text('Details'),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ),
                          ListView(
                            padding: const EdgeInsets.all(16),
                            children: [
                              const NoticeBanner(
                                message:
                                    'Pending requests do not add usable stock. Inspect the delivery before approving.',
                              ),
                              if (_exceptions.isEmpty)
                                const Padding(
                                  padding: EdgeInsets.symmetric(vertical: 16),
                                  child: Text('No receiving exceptions.'),
                                ),
                              ..._exceptions.map(
                                (e) => Card(
                                  child: ExpansionTile(
                                    title: Text(
                                      '${(e['receipt'] as Map)['reference']} · ${e['status']}',
                                    ),
                                    subtitle: Text(e['reason'] as String),
                                    children: [
                                      ...objects(
                                        (e['receipt'] as Map)['lines'],
                                      ).map(
                                        (l) => ListTile(
                                          title: Text(_product(l['productId'])),
                                          subtitle: Text(
                                            '${l['manufacturerBarcode'] ?? l['manualSelectionReason'] ?? 'Manual selection'}',
                                          ),
                                          onTap: () => showDetailsDialog(
                                            context,
                                            title: _product(l['productId']),
                                            details: [
                                              ('Bottle QR', '${l['qrCode']}'),
                                              if (l['manufacturerBarcode'] !=
                                                  null)
                                                (
                                                  'Barcode',
                                                  '${l['manufacturerBarcode']}',
                                                ),
                                              if (l['manualSelectionReason'] !=
                                                  null)
                                                (
                                                  'Manual reason',
                                                  '${l['manualSelectionReason']}',
                                                ),
                                            ],
                                          ),
                                        ),
                                      ),
                                      if (e['decisionReason'] != null)
                                        Padding(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 16,
                                            vertical: 4,
                                          ),
                                          child: Text(
                                            'Decision: ${e['decisionReason']}',
                                          ),
                                        ),
                                      if (e['status'] == 'Pending' &&
                                          e['operatorId'] == _user)
                                        const Padding(
                                          padding: EdgeInsets.symmetric(
                                            horizontal: 16,
                                          ),
                                          child: NoticeBanner(
                                            message:
                                                'You cannot approve or reject your own receiving request.',
                                          ),
                                        ),
                                      Padding(
                                        padding: const EdgeInsets.fromLTRB(
                                          12,
                                          4,
                                          12,
                                          8,
                                        ),
                                        child: Wrap(
                                          spacing: 8,
                                          children: [
                                            if (e['status'] == 'Pending' &&
                                                e['operatorId'] != _user &&
                                                ref.can(
                                                  'receiving.exceptions.approve',
                                                )) ...[
                                              FilledButton(
                                                onPressed: _busy
                                                    ? null
                                                    : () =>
                                                        _decide(e, true, true),
                                                child: const Text(
                                                  'Approve exact stock',
                                                ),
                                              ),
                                              OutlinedButton(
                                                onPressed: _busy
                                                    ? null
                                                    : () =>
                                                        _decide(e, true, false),
                                                child: const Text('Reject'),
                                              ),
                                            ],
                                            TextButton(
                                              onPressed: () =>
                                                  showDetailsDialog(
                                                context,
                                                title:
                                                    '${(e['receipt'] as Map)['reference']}',
                                                details: [
                                                  (
                                                    'Receiver ID',
                                                    '${e['operatorId'] ?? '—'}',
                                                  ),
                                                  if (e['decidedBy'] != null)
                                                    (
                                                      'Decided by',
                                                      '${e['decidedBy']}',
                                                    ),
                                                  if (e['decisionReason'] !=
                                                      null)
                                                    (
                                                      'Decision reason',
                                                      '${e['decisionReason']}',
                                                    ),
                                                ],
                                              ),
                                              child: const Text('Details'),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ),
                          ListView(
                            padding: const EdgeInsets.all(16),
                            children: [
                              if (ref.can('qr.issue')) ...[
                                FilledButton(
                                  onPressed: _busy ? null : _issue,
                                  child: const Text('Issue QR labels'),
                                ),
                                const SizedBox(height: 12),
                              ],
                              if (_batches.isEmpty)
                                const Padding(
                                  padding: EdgeInsets.symmetric(vertical: 16),
                                  child: Text('No issued QR batches yet.'),
                                ),
                              ..._batches.map(
                                (b) => Card(
                                  child: ListTile(
                                    title: Text(b['batchReference'] as String),
                                    subtitle: Text('${b['count']} labels'),
                                    trailing: const Icon(Icons.qr_code),
                                    onTap: _busy ? null : () => _batch(b),
                                  ),
                                ),
                              ),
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
