import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/ui/ui.dart';
import '../../core/widgets/ux_helpers.dart';
import '../inventory/presentation/barcode_scanner_screen.dart';
import '../stocktaking/data/offline_count_sync.dart';
import '../stocktaking/data/stocktake_repository.dart';
import 'lefu_scale_controller.dart';
import 'offline_bluetooth_capture.dart';
import 'scale_connection_controls.dart';

const _countHelpPointsQr = [
  'Set the scale to grams (g) and zero the empty scale using its physical button.',
  'Scan the bottle QR sticker before placing the bottle on the scale.',
  'Hold the bottle still until your phone vibrates, tap Accept & Next, then remove the bottle.',
  'PourMetrics subtracts the bottle’s saved empty weight to calculate remaining liquor in ml.',
];

const _countHelpPointsBarcode = [
  'Set the scale to grams (g) and zero the empty scale using its physical button.',
  'Scan the bottle barcode (or tap Pick product) before placing an open bottle on the scale.',
  'Hold the bottle still until your phone vibrates, tap Accept & Next, then remove the bottle.',
  'For unopened bottles, tap Sealed count instead of placing them on the scale.',
];

final countScannerProvider =
    Provider<Future<Map<String, dynamic>?> Function(BuildContext)>(
      (ref) =>
          (context) => Navigator.of(context).push<Map<String, dynamic>>(
            MaterialPageRoute(
              builder: (_) => const BarcodeScannerScreen(
                qrOnly: true,
                title: 'Scan bottle QR',
                returnMethod: true,
              ),
            ),
          ),
    );

final barcodeCountScannerProvider =
    Provider<Future<Map<String, dynamic>?> Function(BuildContext)>(
      (ref) =>
          (context) => Navigator.of(context).push<Map<String, dynamic>>(
            MaterialPageRoute(
              builder: (_) => const BarcodeScannerScreen(
                qrOnly: false,
                title: 'Scan bottle barcode',
                returnMethod: true,
              ),
            ),
          ),
    );

class BluetoothCountPanel extends ConsumerStatefulWidget {
  const BluetoothCountPanel({
    super.key,
    required this.session,
    required this.identifier,
    required this.paused,
    required this.onRefresh,
    this.qrTracking,
    this.onRecordSealed,
    this.productRequest,
  });
  final Map<String, dynamic> session;
  final String identifier;
  final bool paused;
  final Future<void> Function() onRefresh;
  final bool? qrTracking;
  final Future<void> Function([Map<String, dynamic>? product])? onRecordSealed;

  /// Set to a product id to tell the dock which product is about to be
  /// weighed (the "Weigh" button on a count row), skipping the scan.
  final ValueNotifier<String?>? productRequest;
  @override
  ConsumerState<BluetoothCountPanel> createState() =>
      _BluetoothCountPanelState();
}

class _BluetoothCountPanelState extends ConsumerState<BluetoothCountPanel> {
  OfflineBluetoothCapture? _capture;
  String? _error;
  Timer? _timer;
  double _pourerOffsetG = 0;
  final _notified = <String>{};

  @override
  void initState() {
    super.initState();
    unawaited(_prepare());
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => _changed());
    widget.productRequest?.addListener(_weighRequested);
  }

  void _weighRequested() {
    final id = widget.productRequest?.value;
    final capture = _capture;
    if (id == null || capture == null) return;
    widget.productRequest!.value = null;
    final product = objects(capture.context['products'])
        .where((p) => p['id'] == id || p['productId'] == id)
        .firstOrNull;
    if (product == null || capture.hasPlacement) return;
    try {
      capture.beginProduct(
        product,
        identification: 'ProductSearch',
        accessoryOffset: _pourerOffsetG,
      );
      _error = null;
    } catch (e) {
      _error = e.toString().replaceFirst('Bad state: ', '');
    }
    _changed();
  }

  Future<void> _prepare({bool refresh = false}) async {
    try {
      final sync = ref.read(offlineCountSyncProvider);
      final context = await sync.prepare(
        widget.session['id'] as String,
        refresh: refresh,
        expectedQrTracking: widget.qrTracking,
      );
      if (!mounted) return;
      final capture = OfflineBluetoothCapture(
        context: context,
        scale: ref.read(lefuScaleProvider),
        sync: sync,
      );
      await capture.restore();
      if (!mounted) {
        capture.dispose();
        return;
      }
      _capture?.dispose();
      _capture = capture..addListener(_changed);
      _error = null;
      _changed();
    } catch (e) {
      if (mounted) setState(() => _error = stocktakeError(e));
    }
  }

  void _changed() {
    if (!mounted) return;
    final capture = _capture;
    if (capture?.canAccept == true && _notified.add(capture!.placementId!)) {
      unawaited(PmHaptics.stable());
    }
    setState(() {});
  }

  Future<void> _scan() async {
    final capture = _capture;
    if (capture == null) return;
    if (!capture.qrTracking) {
      await _scanBarcode();
      return;
    }
    final result = await ref.read(countScannerProvider)(context);
    if (result == null || !mounted) return;
    try {
      final tag = (result['value'] as String).trim().toUpperCase();
      final entry = objects(widget.session['entries'])
          .where((e) => (e['tag'] as String).trim().toUpperCase() == tag)
          .firstOrNull;
      if (entry?['quantityMl'] != null) {
        final confirmed = await showDialog<bool>(
          context: context,
          builder: (c) => AlertDialog(
            title: const Text('Count this bottle again?'),
            content: const Text(
              'The new accepted reading replaces its draft quantity. Both readings stay in the audit log.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(c, false),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(c, true),
                child: const Text('Count again'),
              ),
            ],
          ),
        );
        if (confirmed != true || !mounted) return;
      }
      capture.begin(
        result['value'] as String,
        identification: result['method'] as String,
      );
      unawaited(PmHaptics.scanned());
      _error = null;
    } catch (e) {
      _error = e.toString().replaceFirst('Bad state: ', '');
      unawaited(PmHaptics.problem());
    }
    _changed();
  }

  Future<void> _scanBarcode() async {
    final capture = _capture;
    if (capture == null) return;
    final result = await ref.read(barcodeCountScannerProvider)(context);
    if (result == null || !mounted) return;
    try {
      capture.beginByBarcode(
        result['value'] as String,
        accessoryOffset: _pourerOffsetG,
      );
      unawaited(PmHaptics.scanned());
      _error = null;
    } catch (e) {
      _error = e.toString().replaceFirst('Bad state: ', '');
      unawaited(PmHaptics.problem());
    }
    _changed();
  }

  Future<void> _pickProductToWeigh() async {
    final capture = _capture;
    if (capture == null) return;
    final products = objects(capture.context['products']);
    var query = '';
    final selected = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModal) {
          final filtered = products
              .where(
                (p) =>
                    query.isEmpty ||
                    (p['name'] as String).toLowerCase().contains(
                      query.toLowerCase(),
                    ) ||
                    ((p['barcode'] as String?) ?? '').contains(query),
              )
              .toList();
          return AlertDialog(
            title: const Text('Pick product to weigh'),
            content: SizedBox(
              width: 360,
              height: 360,
              child: Column(
                children: [
                  TextField(
                    autofocus: true,
                    decoration: const InputDecoration(
                      labelText: 'Search product or barcode',
                      prefixIcon: Icon(Icons.search),
                    ),
                    onChanged: (v) => setModal(() => query = v.trim()),
                  ),
                  const SizedBox(height: 8),
                  Expanded(
                    child: filtered.isEmpty
                        ? const Center(child: Text('No matching products.'))
                        : ListView.builder(
                            itemCount: filtered.length,
                            itemBuilder: (_, i) {
                              final p = filtered[i];
                              final calibrated =
                                  ((p['tareG'] as num?)?.toDouble() ?? 0) > 0;
                              return ListTile(
                                title: Text(p['name'] as String),
                                subtitle: Text(
                                  calibrated
                                      ? '${p['bottleVolumeMl']} ml'
                                      : 'Needs empty bottle weight',
                                ),
                                onTap: () => Navigator.pop(ctx, p),
                              );
                            },
                          ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Cancel'),
              ),
            ],
          );
        },
      ),
    );
    if (selected == null || !mounted) return;
    try {
      capture.beginProduct(
        selected,
        identification: 'ProductSearch',
        accessoryOffset: _pourerOffsetG,
      );
      _error = null;
    } catch (e) {
      _error = e.toString().replaceFirst('Bad state: ', '');
      unawaited(PmHaptics.problem());
    }
    _changed();
  }

  Future<void> _zeroScale(LefuScaleController scale) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('Is the scale empty?'),
        content: const Text('Remove any bottle before zeroing the scale.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: const Text('Scale is empty'),
          ),
        ],
      ),
    );
    if (confirmed == true) await scale.zero();
  }

  Future<void> _review(Map<String, dynamic> row) async {
    final controller = TextEditingController();
    final reason = await showDialog<String>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('Keep the server reading?'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'This reading stays in the audit log without changing the server quantity. Recount the bottle if needed.',
            ),
            const SizedBox(height: 12),
            TextField(
              controller: controller,
              decoration: const InputDecoration(labelText: 'Reason'),
              maxLength: 500,
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, controller.text.trim()),
            child: const Text('Keep server reading'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (reason == null || reason.isEmpty || !mounted) return;
    await ref
        .read(offlineCountSyncProvider)
        .reviewKeepingServer(row['payload']['commandId'] as String, reason);
    if (mounted) {
      await widget.onRefresh();
      await _prepare(refresh: true);
    }
  }

  String _bottleLabel(String? bottleId) {
    if (bottleId == null) return 'Bottle';
    final fromContext = objects(
      _capture?.context['bottles'],
    ).where((b) => b['bottleId'] == bottleId).firstOrNull;
    if (fromContext?['productName'] is String) {
      return fromContext!['productName'] as String;
    }
    final fromEntries = objects(
      widget.session['entries'],
    ).where((e) => e['bottleId'] == bottleId).firstOrNull;
    if (fromEntries?['productName'] is String) {
      return fromEntries!['productName'] as String;
    }
    return 'Bottle';
  }

  @override
  void dispose() {
    widget.productRequest?.removeListener(_weighRequested);
    _timer?.cancel();
    _capture?.removeListener(_changed);
    _capture?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scale = ref.watch(lefuScaleProvider);
    ref.watch(offlineCountSyncProvider);
    final c = _capture;
    if (c != null) c.paused = widget.paused;
    final pm = context.pm;
    final reading = scale.lastReading;
    final grams = reading == null ? null : PmFormat.grams(reading.grams);
    final qr = c?.qrTracking ?? widget.qrTracking ?? true;
    final canSealed = widget.onRecordSealed != null && !qr;

    // Work out the one thing to say, in the order staff meet it.
    late final PmDockState state;
    late final String strip;
    String? stripTrailing = grams;
    final body = <Widget>[];

    Widget step(PmDockStep step) {
      if (c == null || !c.matchesScale || c.hasPlacement) return step;
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: step),
          HelpIconButton(
            title: 'Scale help',
            tooltip: 'Scale help',
            points: qr ? _countHelpPointsQr : _countHelpPointsBarcode,
          ),
          PopupMenuButton<String>(
            tooltip: 'Scale options',
            iconColor: pm.onInverse,
            enabled: !c.busy && !widget.paused,
            onSelected: (action) {
              if (action == 'refresh') {
                _prepare(refresh: true);
              } else if (action == 'zero') {
                _zeroScale(scale);
              } else if (action == 'disconnect') {
                scale.disconnect();
              }
            },
            itemBuilder: (_) => [
              PopupMenuItem(
                value: 'zero',
                child: Text(scale.supportsRemoteZero
                    ? 'Zero empty scale'
                    : 'Zero using scale button'),
              ),
              const PopupMenuItem(
                value: 'refresh',
                child: Text('Refresh checklist and calibration'),
              ),
              const PopupMenuItem(
                value: 'disconnect',
                child: Text('Disconnect scale'),
              ),
            ],
          ),
        ],
      );
    }

    if (c == null) {
      if (_error != null) {
        state = PmDockState.lost;
        strip = 'Count not ready';
        stripTrailing = null;
        body.addAll([
          const PmDockStep('Could not get this count ready',
              hint: 'Your readings are safe. Check the signal and try again.'),
          const SizedBox(height: PmSpace.s3),
          InlineErrorBanner(message: _error!),
          FilledButton(
            onPressed: _prepare,
            style: _lg,
            child: const Text('Retry preparation'),
          ),
        ]);
      } else {
        state = PmDockState.neutral;
        strip = 'Getting ready';
        stripTrailing = null;
        body.addAll([
          const PmDockStep('Preparing this count…'),
          const SizedBox(height: PmSpace.s3),
          const LinearProgressIndicator(),
        ]);
      }
    } else if (!scale.connected) {
      state = PmDockState.lost;
      strip = 'Scale not connected';
      stripTrailing = null;
      body.addAll([
        const PmDockStep('Wake the scale',
            hint:
                'Your readings are safe. Press the button on the scale, then connect it.'),
        const SizedBox(height: PmSpace.s3),
        const ScaleConnectionControls(compact: true),
        if (canSealed) ...[
          const SizedBox(height: PmSpace.s2),
          TextButton(
            onPressed: c.busy || widget.paused ? null : () => widget.onRecordSealed!(),
            child: const Text('Carry on with sealed bottles'),
          ),
        ],
      ]);
    } else if (!c.matchesScale) {
      state = PmDockState.lost;
      strip = 'Wrong scale';
      body.addAll([
        const PmDockStep('Connect the scale for this count',
            hint: 'Disconnect this scale and connect the one assigned to the count.'),
        const SizedBox(height: PmSpace.s3),
        const InlineErrorBanner(
          message:
              'Wrong scale connected. Disconnect and connect the scale assigned to this count.',
        ),
        const ScaleConnectionControls(compact: true),
      ]);
    } else if (!c.hasPlacement) {
      final clear = reading?.platformEmpty == true;
      final enabled = !c.busy && !widget.paused && clear;
      state = clear ? PmDockState.clear : PmDockState.notClear;
      strip = clear ? 'Scale clear' : 'Clear the scale';
      body.addAll([
        step(clear
            ? const PmDockStep('Scan a bottle',
                hint: 'Then stand it on the scale.')
            : const PmDockStep('Take everything off the scale',
                hint: 'Then scan the next bottle.')),
        const SizedBox(height: PmSpace.s3),
        FilledButton.icon(
          onPressed: enabled ? _scan : null,
          style: _lg,
          icon: Icon(qr ? Icons.qr_code_scanner : Icons.barcode_reader),
          label: Text(qr ? 'Scan QR sticker' : 'Scan barcode'),
        ),
        if (!qr) ...[
          const SizedBox(height: PmSpace.s2),
          Row(children: [
            Expanded(
              child: OutlinedButton(
                onPressed: enabled ? _pickProductToWeigh : null,
                child: const Text('Find product'),
              ),
            ),
            if (canSealed) ...[
              const SizedBox(width: PmSpace.s2),
              Expanded(
                child: OutlinedButton(
                  onPressed: c.busy || widget.paused
                      ? null
                      : () => widget.onRecordSealed!(),
                  child: const Text('Count sealed'),
                ),
              ),
            ],
          ]),
          const SizedBox(height: PmSpace.s1),
          _PourerSwitch(
            value: _pourerOffsetG > 0,
            onChanged: (v) => setState(() => _pourerOffsetG = v ? 15 : 0),
          ),
        ],
      ]);
    } else if (c.awaitingRemoval) {
      state = PmDockState.saved;
      strip = 'Saved';
      body.addAll([
        PmDockStep('Lift the bottle off',
            hint: c.productName == null
                ? 'The next scan starts when the scale is clear.'
                : '${c.productName} is counted.'),
        if (reading?.platformEmpty == true) ...[
          const SizedBox(height: PmSpace.s3),
          OutlinedButton(
            onPressed: c.busy ? null : c.confirmRemoval,
            child: const Text('Retry bottle removal'),
          ),
        ],
      ]);
    } else {
      final ready = c.canAccept;
      final ml = c.quantity;
      final capacity = c.capacityMl;
      final fraction = ml != null && capacity != null && capacity > 0
          ? (ml / capacity).clamp(0.0, 1.0)
          : null;
      final outOfRange = ml == null && c.grams != null;
      state = ready
          ? PmDockState.stable
          : (outOfRange ? PmDockState.notClear : PmDockState.settling);
      strip = ready
          ? 'Stable'
          : (outOfRange ? 'Check this bottle' : 'Hold still');
      stripTrailing = c.grams == null ? grams : PmFormat.grams(c.grams!);
      body.addAll([
        if (c.productName != null)
          Text(c.productName!,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: PmText.subtitle.copyWith(color: pm.onInverse)),
        const SizedBox(height: PmSpace.s2),
        Row(children: [
          BottleLevel(
            fillPercent: fraction ?? 0,
            width: 40,
            height: 102,
            onInverse: true,
          ),
          const SizedBox(width: PmSpace.s4),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: [
                    Text(
                      ml == null ? '—' : PmFormat.count(ml),
                      style: PmText.metric2xl.copyWith(
                          color: ready ? pm.onInverse : pm.onInverseMuted),
                    ),
                    const SizedBox(width: PmSpace.s1),
                    Text('ml',
                        style: PmText.metricMd
                            .copyWith(color: pm.onInverseMuted)),
                  ],
                ),
                Text(
                  ready
                      ? (fraction == null
                          ? 'Ready to save'
                          : '${PmFormat.percent(fraction)} full')
                      : (outOfRange ? 'Outside this bottle\'s range' : 'Settling'),
                  style: PmText.metricSm.copyWith(color: pm.onInverseMuted),
                ),
              ],
            ),
          ),
        ]),
        if (outOfRange) ...[
          const SizedBox(height: PmSpace.s2),
          Text(c.guidance,
              style: PmText.bodySm.copyWith(color: pm.onInverseMuted)),
        ],
        const SizedBox(height: PmSpace.s3),
        if (ready)
          FilledButton.icon(
            style: _lg,
            onPressed: () async {
              await c.accept();
              if (mounted) await widget.onRefresh();
            },
            icon: const Icon(Icons.check),
            label: const Text('Accept and next'),
          )
        else
          const PmWaitingButton(label: 'Waiting for a steady reading'),
        if (!c.busy)
          Row(children: [
            Expanded(
              child: TextButton(
                onPressed: () {
                  c.cancelPlacement();
                  _changed();
                },
                child: const Text('Not this bottle'),
              ),
            ),
            if (widget.onRecordSealed != null && c.productId != null)
              Expanded(
                child: TextButton(
                  onPressed: () {
                    final pid = c.productId;
                    c.cancelPlacement();
                    if (pid != null) widget.onRecordSealed!({'id': pid});
                  },
                  child: const Text('It is sealed'),
                ),
              ),
          ]),
      ]);
    }

    return PmScaleDock(
      state: state,
      stripLabel: strip,
      stripTrailing: stripTrailing,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          ...body,
          if (_error != null && c != null) InlineErrorBanner(message: _error!),
          if (c?.error != null) InlineErrorBanner(message: c!.error!),
          FutureBuilder<List<Map<String, dynamic>>>(
            future: ref
                .read(offlineCountSyncProvider)
                .commands(widget.session['id'] as String),
            builder: (context, snapshot) {
              final blocked = (snapshot.data ?? [])
                  .where(
                    (r) => ['blocked', 'reviewPending'].contains(r['status']),
                  )
                  .toList();
              if (blocked.isEmpty) return const SizedBox.shrink();
              return Padding(
                padding: const EdgeInsets.only(top: PmSpace.s2),
                child: Theme(
                  data: Theme.of(context),
                  child: PmListGroup(children: [
                    for (final row in blocked)
                      ListTile(
                        textColor: pm.ink,
                        title: const Text('Accepted reading needs review'),
                        subtitle: Text(
                          row['status'] == 'reviewPending'
                              ? 'Review decision waiting to upload.'
                              : '${(row['payload']['productName'] as String?) ?? _bottleLabel(row['payload']['bottleId'] as String?)} · ${row['issue'] ?? 'Retry or review before finalising.'}',
                        ),
                        onTap: () => showDetailsDialog(
                          context,
                          title: _bottleLabel(
                            row['payload']['bottleId'] as String?,
                          ),
                          details: [
                            ('Bottle ID', '${row['payload']['bottleId'] ?? '—'}'),
                            (
                              'Issue',
                              '${row['issue'] ?? 'Needs review before finalising.'}',
                            ),
                          ],
                        ),
                        trailing: row['status'] == 'blocked'
                            ? PopupMenuButton<String>(
                                enabled:
                                    !widget.paused && c?.hasPlacement != true,
                                onSelected: (value) async {
                                  if (value == 'retry') {
                                    await ref
                                        .read(offlineCountSyncProvider)
                                        .retryBlocked(
                                          row['payload']['commandId'] as String,
                                        );
                                  } else {
                                    await _review(row);
                                  }
                                  if (mounted) await widget.onRefresh();
                                },
                                itemBuilder: (_) => const [
                                  PopupMenuItem(
                                    value: 'retry',
                                    child: Text('Retry upload'),
                                  ),
                                  PopupMenuItem(
                                    value: 'review',
                                    child: Text('Keep server reading'),
                                  ),
                                ],
                              )
                            : null,
                      ),
                  ]),
                ),
              );
            },
          ),
          if (c?.busy == true) ...[
            const SizedBox(height: PmSpace.s2),
            const LinearProgressIndicator(),
          ],
        ],
      ),
    );
  }

  static final _lg = FilledButton.styleFrom(
    minimumSize: const Size.fromHeight(PmSize.controlLg),
    textStyle: PmText.button.copyWith(fontSize: 18),
  );
}

class _PourerSwitch extends StatelessWidget {
  const _PourerSwitch({required this.value, required this.onChanged});
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => MergeSemantics(
        child: InkWell(
          onTap: () => onChanged(!value),
          child: SizedBox(
            height: PmSize.touch,
            child: Row(children: [
              Switch(value: value, onChanged: onChanged),
              const SizedBox(width: PmSpace.s2),
              Expanded(
                child: Text('Pourers fitted (+15 g)',
                    style: PmText.label.copyWith(color: context.pm.onInverse)),
              ),
            ]),
          ),
        ),
      );
}
