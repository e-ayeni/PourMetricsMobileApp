import 'dart:async';
import 'dart:convert';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../core/ui/ui.dart';
import '../../../core/widgets/error_view.dart';
import '../../../core/widgets/ux_helpers.dart';
import '../../auth/providers/permissions_provider.dart';
import '../../inventory/presentation/barcode_scanner_screen.dart';
import '../../scales/bluetooth_count_panel.dart';
import '../data/offline_count_sync.dart';
import '../data/sales_csv.dart';
import '../data/stocktake_repository.dart';
import '../providers/monitoring_provider.dart';
import '../domain/count_models.dart';
import 'count_review_screen.dart';
import 'sealed_count_sheet.dart';
import 'widgets/count_row.dart';

part 'shift_detail/sealed_actions.dart';
part 'shift_detail/count_actions.dart';
part 'shift_detail/shift_actions.dart';
part 'shift_detail/count_view.dart';
part 'shift_detail/shift_summary.dart';
part 'shift_detail/count_dock.dart';

const _countingHelpPoints = [
  'Sealed bottles: tap the expected number on the row, or Different to change it. No scale needed.',
  'Open bottles: scan, stand the bottle on the scale, wait for the buzz, then tap Accept and next.',
  'Finished products: tap None left.',
  'Tap a row for more: shelf photo, a reading by hand, or removing a count.',
  'Every reading is saved on this phone straight away, even with no signal.',
];

enum _CountFilter { toCount, counted, check }

class ShiftDetailScreen extends ConsumerStatefulWidget {
  const ShiftDetailScreen(
      {super.key, required this.shiftId, this.weighRequest});
  final String shiftId;

  /// Lets tests and the design gallery ask the scale dock to weigh a
  /// product, as the Weigh button on a count row does.
  @visibleForTesting
  final ValueNotifier<String?>? weighRequest;
  @override
  ConsumerState<ShiftDetailScreen> createState() => _ShiftDetailState();
}

/// State shared by the count screen's parts: the loaded shift, polling,
/// and the helpers every action uses.
abstract class _ShiftDetailBase extends ConsumerState<ShiftDetailScreen>
    with WidgetsBindingObserver {
  Map<String, dynamic>? _data;
  List<Map<String, dynamic>> _products = [], _bottles = [], _stations = [];
  String? _error;
  bool _busy = false, _fetching = false;
  Timer? _timer;
  final _notifiedPlacements = <(String, String)>{};
  (String, Map<String, dynamic>)? _pendingAdjustment;
  _CountFilter _filter = _CountFilter.toCount;
  final _ownWeighRequest = ValueNotifier<String?>(null);
  ValueNotifier<String?> get _weighRequest =>
      widget.weighRequest ?? _ownWeighRequest;
  StocktakeRepository get _repo => ref.read(stocktakeRepositoryProvider);
  Map<String, dynamic> get _shift => object(_data!['shift']);
  Map<String, dynamic>? get _session => _data == null
      ? null
      : objects(
          _data!['sessions'],
        ).where((s) => s['isFinalised'] != true).firstOrNull;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load(setup: true);
    _startPolling();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _ownWeighRequest.dispose();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _timer?.cancel();
    if (state == AppLifecycleState.resumed) {
      _load();
      _startPolling();
    }
  }

  void _startPolling() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 2), (_) {
      if (!_busy && !_fetching && _session != null) _load();
    });
  }

  Future<void> _load({bool setup = false}) async {
    if (_fetching) return;
    _fetching = true;
    try {
      final data = await ref
          .read(offlineCountSyncProvider)
          .overlay(await _repo.detail(widget.shiftId));
      if (setup) {
        final venue = object(data['shift'])['venueId'] as String;
        _products = await _repo.products();
        _bottles = await _repo.bottles(venue);
        _stations = (await _repo.devices(venue))
            .where((d) => d['kind'] == 'Station' && d['isActive'] != false)
            .toList();
      }
      if (mounted) {
        final session = objects(
          data['sessions'],
        ).where((s) => s['isFinalised'] != true).firstOrNull;
        if (session != null) {
          final candidate = object(session['candidate']);
          final placementId = candidate['placementId'] as String?;
          final station = _stations
              .where((d) => d['id'] == session['deviceId'])
              .firstOrNull;
          final bluetooth = station?['bluetoothIdentifier'] as String?;
          final available = bluetooth == null;
          if (available &&
              candidate['state'] == 'ReadyToAccept' &&
              placementId != null &&
              _notifiedPlacements.add((session['id'] as String, placementId))) {
            unawaited(PmHaptics.stable());
          }
        }
        setState(() {
          _data = data;
          _error = null;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = stocktakeError(e));
    } finally {
      _fetching = false;
    }
  }

  Future<bool> _run(Future<void> Function() action) async {
    if (_busy) return false;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
      await _load();
      return true;
    } catch (e) {
      if (mounted) setState(() => _error = stocktakeError(e));
      return false;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<bool> _confirm(String title, String description) async =>
      await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text(title),
          content: Text(description),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('Keep reviewing'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: const Text('Confirm'),
            ),
          ],
        ),
      ) ??
      false;

  Future<List<String>?> _fields(
    String title,
    List<(String, String, bool)> fields,
  ) async {
    final controls =
        fields.map((f) => TextEditingController(text: f.$2)).toList();
    final result = await showDialog<List<String>>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(title),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: List.generate(
              fields.length,
              (i) => Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: TextField(
                  controller: controls[i],
                  keyboardType: fields[i].$3
                      ? const TextInputType.numberWithOptions(decimal: true)
                      : TextInputType.text,
                  maxLines: fields[i].$1.startsWith('reference,') ? 8 : 1,
                  decoration: InputDecoration(labelText: fields[i].$1),
                ),
              ),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.pop(c, controls.map((c) => c.text.trim()).toList()),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    Future.delayed(const Duration(milliseconds: 400), () {
      for (final control in controls) {
        control.dispose();
      }
    });
    return result;
  }

  bool get _qrTracking {
    if (_data == null) return false;
    final flag = _shift['qrTrackingEnabled'];
    if (flag is bool) return flag;
    return ref.read(monitoringAccessProvider).valueOrNull?.qrTracking ?? false;
  }
}

class _ShiftDetailState extends _ShiftDetailBase
    with
        _SealedActions,
        _CountActions,
        _ShiftActions,
        _CountDock,
        _ShiftSummary,
        _CountView {}
