import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../core/ui/ui.dart';
import '../../../core/widgets/error_view.dart';
import '../../../core/widgets/ux_helpers.dart';
import '../../auth/providers/permissions_provider.dart';
import '../data/stocktake_repository.dart';
import '../providers/monitoring_provider.dart';

const _shiftsHelpPoints = [
  'A shift has three parts: the opening count, service, then the closing count.',
  'The shift, stock area and scale are picked for you. Tap a row to change one.',
  'During a count: scan a bottle, stand it on the scale, wait for the buzz, then tap Accept and next.',
];

const _customShiftValue = '__custom__';

String? _pickCurrentTemplate(List<Map<String, dynamic>> templates) {
  if (templates.isEmpty) return null;
  final now = DateTime.now();
  final nowMinutes = now.hour * 60 + now.minute;
  int? parseMinutes(String? value) {
    if (value == null) return null;
    final parts = value.split(':');
    if (parts.length < 2) return null;
    final h = int.tryParse(parts[0]), m = int.tryParse(parts[1]);
    if (h == null || m == null) return null;
    return h * 60 + m;
  }

  for (final t in templates) {
    final start = parseMinutes(t['startTime'] as String?);
    final end = parseMinutes(t['endTime'] as String?);
    if (start == null || end == null) continue;
    final matches = start <= end
        ? (nowMinutes >= start && nowMinutes < end)
        : (nowMinutes >= start || nowMinutes < end);
    if (matches) return t['id'] as String?;
  }
  return templates.first['id'] as String?;
}

class ShiftsScreen extends ConsumerStatefulWidget {
  const ShiftsScreen({super.key});
  @override
  ConsumerState<ShiftsScreen> createState() => _ShiftsState();
}

class _ShiftsState extends ConsumerState<ShiftsScreen> {
  List<Map<String, dynamic>> _shifts = [],
      _locations = [],
      _devices = [],
      _bottles = [],
      _products = [],
      _templates = [];
  Map<String, dynamic>? _expected;
  String? _loadedVenue, _location, _device, _selectedTemplate, _error;
  bool _loading = false, _busy = false, _simulator = false, _productsLoaded = false;
  final _name = TextEditingController();

  @override
  void initState() {
    super.initState();
    _name.addListener(_nameChanged);
  }

  void _nameChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  int get _bottleCount => _bottles
      .where((b) => b['stockLocationId'] == _location && b['isRetired'] != true)
      .length;

  int get _activeProductCount =>
      _products.where((p) => p['isActive'] != false).length;

  bool get _usingCustomName =>
      _templates.isEmpty || _selectedTemplate == _customShiftValue;

  Future<void> _load(String venue) async {
    if (_loading) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final repo = ref.read(stocktakeRepositoryProvider);
      final locations = await repo.locations(venue),
          shifts = await repo.shifts(venue),
          devices = await repo.devices(venue),
          bottles = await repo.bottles(venue);
      List<Map<String, dynamic>> templates = [];
      try {
        templates = await repo.shiftTemplates(venue);
      } catch (_) {}
      List<Map<String, dynamic>> products = [];
      var productsLoaded = false;
      try {
        products = await repo.products();
        productsLoaded = true;
      } catch (_) {}
      final firstLocation = locations.firstOrNull?['id'] as String?;
      Map<String, dynamic>? expected;
      if (firstLocation != null) {
        try {
          expected = await repo.expectedStock(firstLocation);
        } catch (_) {}
      }
      var simulator = false;
      if (kDebugMode) {
        try {
          simulator = await repo.simulatorAvailable();
        } catch (_) {}
      }
      if (!mounted) return;
      setState(() {
        _loadedVenue = venue;
        _simulator = simulator;
        _locations = locations;
        _shifts = shifts;
        _bottles = bottles;
        _products = products;
        _productsLoaded = productsLoaded;
        _templates = templates;
        _expected = expected;
        _devices = devices
            .where((d) => d['kind'] == 'Station' && d['isActive'] != false)
            .toList();
        _location = firstLocation;
        _device = _devices.firstOrNull?['id'] as String?;
        if (templates.isNotEmpty) {
          final validExisting =
              _selectedTemplate != null &&
              (_selectedTemplate == _customShiftValue ||
                  templates.any((t) => t['id'] == _selectedTemplate));
          if (!validExisting) {
            _selectedTemplate = _pickCurrentTemplate(templates);
          }
        } else {
          _selectedTemplate = _customShiftValue;
        }
      });
    } catch (e) {
      if (mounted) setState(() => _error = stocktakeError(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _createTestStation(String venue) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(stocktakeRepositoryProvider).createTestStation(venue);
      if (mounted) await _load(venue);
    } catch (e) {
      if (mounted) setState(() => _error = stocktakeError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _start(bool qrTracking) async {
    final templateId = _usingCustomName ? null : _selectedTemplate;
    final shiftName = _usingCustomName ? _name.text.trim() : '';
    if (_busy ||
        _location == null ||
        _device == null ||
        (templateId == null && shiftName.isEmpty) ||
        (qrTracking && _bottleCount == 0) ||
        (!qrTracking && _productsLoaded && _activeProductCount == 0)) {
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final id = await ref
          .read(stocktakeRepositoryProvider)
          .start(
            _location!,
            _device!,
            shiftName,
            shiftTemplateId: templateId,
          );
      if (mounted) {
        await context.push('/shifts/$id');
        if (mounted && _loadedVenue != null) await _load(_loadedVenue!);
      }
    } catch (e) {
      if (mounted) setState(() => _error = stocktakeError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _templateLabel(Map<String, dynamic> t) =>
      '${t['name']} (${t['startTime']}–${t['endTime']})';

  Future<String?> _choose(
    String title,
    List<(String, String, String?)> options,
    String? current,
  ) =>
      showModalBottomSheet<String>(
        context: context,
        isScrollControlled: true,
        builder: (sheet) => SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(
                    PmSpace.s5, 0, PmSpace.s5, PmSpace.s2),
                child: Text(title, style: PmText.title),
              ),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    for (final o in options)
                      ListTile(
                        title: Text(o.$2),
                        subtitle: o.$3 == null ? null : Text(o.$3!),
                        trailing: o.$1 == current
                            ? Icon(Icons.check, color: sheet.pm.ink)
                            : null,
                        onTap: () => Navigator.pop(sheet, o.$1),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: PmSpace.s2),
            ],
          ),
        ),
      );

  Future<void> _changeArea() async {
    final v = await _choose(
      'Stock area',
      [for (final l in _locations) (l['id'] as String, l['name'] as String, null)],
      _location,
    );
    if (v == null || v == _location || !mounted) return;
    setState(() {
      _location = v;
      _expected = null;
    });
    try {
      final exp = await ref.read(stocktakeRepositoryProvider).expectedStock(v);
      if (mounted && _location == v) setState(() => _expected = exp);
    } catch (_) {}
  }

  Future<void> _changeScale() async {
    final v = await _choose(
      'Scale',
      [for (final d in _devices) (d['id'] as String, d['barLocation'] as String, null)],
      _device,
    );
    if (v != null && mounted) setState(() => _device = v);
  }

  Future<void> _changeShift() async {
    final v = await _choose(
      'Shift',
      [
        for (final t in _templates) (t['id'] as String, _templateLabel(t), null),
        (_customShiftValue, 'Custom shift…', 'Type a name for this shift'),
      ],
      _selectedTemplate,
    );
    if (v != null && mounted) setState(() => _selectedTemplate = v);
  }

  Future<void> _changeVenue(MonitoringAccess a) async {
    final v = await _choose(
      'Venue',
      [for (final v in a.venues) (v['id'] as String, '${v['name']}', null)],
      a.venueId,
    );
    if (v != null && !_busy) {
      ref.read(selectedVenueProvider.notifier).state = v;
    }
  }

  Future<void> _openShift(String id) async {
    await context.push('/shifts/$id');
    if (mounted && _loadedVenue != null) await _load(_loadedVenue!);
  }

  @override
  Widget build(BuildContext context) {
    final access = ref.watch(monitoringAccessProvider);
    ref.listen(monitoringAccessProvider, (_, next) {
      final venue = next.valueOrNull?.venueId;
      if (venue != null && venue != _loadedVenue && !_loading) _load(venue);
    });
    final current = access.valueOrNull;
    if (current?.venueId != null &&
        current?.venueId != _loadedVenue &&
        !_loading &&
        _error == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_loading) _load(current!.venueId!);
      });
    }
    final venueName = current?.venues
        .where((v) => v['id'] == current.venueId)
        .firstOrNull?['name'] as String?;
    return Scaffold(
      appBar: AppBar(
        title: InkWell(
          borderRadius: PmRadius.smAll,
          onTap: (current?.venues.length ?? 0) > 1 && !_busy
              ? () => _changeVenue(current!)
              : null,
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Flexible(
              child: Text(venueName ?? 'Shifts', overflow: TextOverflow.ellipsis),
            ),
            if ((current?.venues.length ?? 0) > 1)
              const Icon(Icons.expand_more),
          ]),
        ),
        actions: [
          const HelpIconButton(
            title: 'Shift counting help',
            points: _shiftsHelpPoints,
          ),
          PopupMenuButton<String>(
            tooltip: 'More options',
            onSelected: (value) async {
              if (value == 'scale') {
                await context.push('/devices/bluetooth-scale');
                if (mounted && _loadedVenue != null) await _load(_loadedVenue!);
              } else if (value == 'stock') {
                context.go('/inventory');
              } else if (value == 'test_station' && current?.venueId != null) {
                await _createTestStation(current!.venueId!);
              }
            },
            itemBuilder: (_) => [
              if (ref.can('devices.manage'))
                const PopupMenuItem(value: 'scale', child: Text('Connect scale')),
              const PopupMenuItem(
                value: 'stock',
                child: Text('Prepare stock and calibration'),
              ),
              if (_simulator && _devices.isEmpty && current?.venueId != null)
                const PopupMenuItem(
                  value: 'test_station',
                  child: Text('Create development test station'),
                ),
            ],
          ),
        ],
      ),
      body: access.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => ErrorView(
          message: stocktakeError(e),
          onRetry: () => ref.invalidate(monitoringAccessProvider),
        ),
        data: (a) {
          if (a == null || !a.shift) {
            return const PmEmptyState(
              title: 'Shift counting is off',
              message:
                  'This account does not include shift counting. An administrator can turn it on.',
              icon: Icons.fact_check_outlined,
            );
          }
          final qrTracking = a.qrTracking;
          final canPerform = ref.can('counts.perform');
          final readyToStart = !_busy &&
              canPerform &&
              _device != null &&
              _location != null &&
              (!_usingCustomName || _name.text.trim().isNotEmpty) &&
              (qrTracking
                  ? _bottleCount > 0
                  : (!_productsLoaded || _activeProductCount > 0));
          final open = _shifts
              .where((s) =>
                  ['Opening', 'Trading', 'Closing'].contains(s['status']))
              .toList();
          final earlier = _shifts.where((s) => !open.contains(s)).toList();
          final template = _usingCustomName
              ? null
              : _templates.where((t) => t['id'] == _selectedTemplate).firstOrNull;
          final areaName = _locations
              .where((l) => l['id'] == _location)
              .firstOrNull?['name'] as String?;
          final scaleName = _devices
              .where((d) => d['id'] == _device)
              .firstOrNull?['barLocation'] as String?;
          final sealed = (_expected?['totalSealedBottles'] as num?)?.toInt();
          final openBottles = (_expected?['totalOpenBottles'] as num?)?.toInt();
          final productCount = (_expected?['productCount'] as num?)?.toInt();

          String? blocker;
          if (!canPerform) {
            blocker = 'You can view shifts but not count. Ask a manager for counting access.';
          } else if (_devices.isEmpty) {
            blocker = 'Connect a scale first.';
          } else if (qrTracking && _bottleCount == 0) {
            blocker = 'No bottles in this stock area yet.';
          } else if (!qrTracking && _productsLoaded && _activeProductCount == 0) {
            blocker = 'Add a product in Stock first.';
          } else if (_usingCustomName && _name.text.trim().isEmpty) {
            blocker = 'Give this shift a name below.';
          }

          return RefreshIndicator(
            onRefresh: () async {
              if (a.venueId != null) await _load(a.venueId!);
            },
            child: ListView(
              padding: const EdgeInsets.fromLTRB(
                  PmSpace.s4, PmSpace.s2, PmSpace.s4, PmSpace.s8),
              children: [
                if (_error != null) InlineErrorBanner(message: _error!),
                if (_loading) const LinearProgressIndicator(),
                if (a.venueId == null)
                  const NoticeBanner(
                    message: 'Ask an administrator to create a venue first.',
                  ),
                if (!_loading && a.venueId == _loadedVenue) ...[
                  for (final s in open) ...[
                    PmHero(
                      overline: StatusWords.shift(s['status'] as String?).label,
                      title: s['name'] as String,
                      subtitle: s['scheduledStartTime'] != null
                          ? '${s['scheduledStartTime']}–${s['scheduledEndTime']}'
                          : null,
                      action: FilledButton(
                        style: FilledButton.styleFrom(
                            minimumSize: const Size.fromHeight(PmSize.controlLg)),
                        onPressed: () => _openShift(s['id'] as String),
                        child: Text(s['status'] == 'Trading'
                            ? 'Open shift'
                            : 'Carry on counting'),
                      ),
                    ),
                    const SizedBox(height: PmSpace.s4),
                  ],
                  if (open.isNotEmpty)
                    const PmSectionHeader('Start another shift'),
                  if (_devices.isEmpty)
                    InlineErrorBanner(
                      message:
                          'No scale assigned to this venue. Connect a Bluetooth scale before starting a count.',
                      actionLabel: ref.can('devices.manage')
                          ? 'Connect scale'
                          : 'Open Devices',
                      onAction: () async {
                        if (ref.can('devices.manage')) {
                          await context.push('/devices/bluetooth-scale');
                          if (mounted && _loadedVenue != null) {
                            await _load(_loadedVenue!);
                          }
                        } else {
                          context.go('/devices');
                        }
                      },
                    ),
                  if (qrTracking && _bottleCount == 0)
                    InlineErrorBanner(
                      message:
                          'No bottles in this stock area. Receive bottles in Stock before starting.',
                      actionLabel: 'Open Stock',
                      onAction: () => context.go('/inventory'),
                    ),
                  if (!qrTracking && _productsLoaded && _activeProductCount == 0)
                    InlineErrorBanner(
                      message:
                          'No active products yet. Add at least one product in Stock before starting a shift.',
                      actionLabel: 'Open Stock',
                      onAction: () => context.go('/inventory'),
                    ),
                  if (open.isEmpty)
                  PmHero(
                    overline: open.isEmpty ? 'Ready to start' : 'New shift',
                    title: template?['name'] as String? ??
                        (_name.text.trim().isEmpty ? 'New shift' : _name.text.trim()),
                    subtitle: [
                      if (template != null)
                        '${template['startTime']}–${template['endTime']}',
                      if (areaName != null) areaName,
                    ].join(' · '),
                    stats: qrTracking
                        ? [PmHeroStat('$_bottleCount', 'bottles ready')]
                        : [
                            if (productCount != null && productCount > 0) ...[
                              PmHeroStat('$productCount', 'products'),
                              PmHeroStat('${sealed ?? 0}', 'sealed'),
                              PmHeroStat('${openBottles ?? 0}', 'open'),
                            ],
                          ],
                    action: FilledButton(
                      style: FilledButton.styleFrom(
                          minimumSize: const Size.fromHeight(PmSize.controlLg)),
                      onPressed: readyToStart ? () => _start(qrTracking) : null,
                      child: const Text('Start opening count'),
                    ),
                    footer: Row(children: [
                      Icon(
                        scaleName == null
                            ? Icons.bluetooth_disabled
                            : Icons.bluetooth_connected,
                        size: 16,
                        color: context.pm.onInverseMuted,
                      ),
                      const SizedBox(width: PmSpace.s1),
                      Expanded(
                        child: Text(blocker ??
                            (productCount == 0 || productCount == null
                                ? (qrTracking
                                    ? '${scaleName ?? 'Scale'} ready'
                                    : 'First count here: scan bottles on the shelf to set the baseline.')
                                : '${scaleName ?? 'Scale'} ready')),
                      ),
                    ]),
                  ),
                  if (open.isNotEmpty)
                    PmCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            template?['name'] as String? ??
                                (_name.text.trim().isEmpty
                                    ? 'New shift'
                                    : _name.text.trim()),
                            style: PmText.title,
                          ),
                          if (areaName != null)
                            Text(areaName,
                                style: PmText.bodySm
                                    .copyWith(color: context.pm.inkMuted)),
                          const SizedBox(height: PmSpace.s3),
                          OutlinedButton(
                            onPressed:
                                readyToStart ? () => _start(qrTracking) : null,
                            child: const Text('Start opening count'),
                          ),
                          if (blocker != null)
                            Padding(
                              padding: const EdgeInsets.only(top: PmSpace.s2),
                              child: Text(blocker,
                                  style: PmText.bodySm
                                      .copyWith(color: context.pm.inkMuted)),
                            ),
                        ],
                      ),
                    ),
                  const SizedBox(height: PmSpace.s3),
                  PmListGroup(children: [
                    PmListRow(
                      title: areaName ?? 'Choose a stock area',
                      subtitle: 'Stock area',
                      trailing: _locations.length > 1
                          ? Text('Change',
                              style: PmText.label
                                  .copyWith(color: context.pm.actionStrong))
                          : null,
                      showChevron: false,
                      onTap: _locations.length > 1 && !_busy ? _changeArea : null,
                    ),
                    if (_devices.isNotEmpty)
                      PmListRow(
                        title: scaleName ?? 'Choose a scale',
                        subtitle: 'Scale',
                        trailing: _devices.length > 1
                            ? Text('Change',
                                style: PmText.label
                                    .copyWith(color: context.pm.actionStrong))
                            : null,
                        showChevron: false,
                        onTap:
                            _devices.length > 1 && !_busy ? _changeScale : null,
                      ),
                    if (_templates.isNotEmpty)
                      PmListRow(
                        title: template == null
                            ? 'Custom shift…'
                            : _templateLabel(template),
                        subtitle: 'Shift',
                        trailing: Text('Change',
                            style: PmText.label
                                .copyWith(color: context.pm.actionStrong)),
                        showChevron: false,
                        onTap: _busy ? null : _changeShift,
                      ),
                    if (_usingCustomName)
                      Padding(
                        padding: const EdgeInsets.all(PmSpace.s4),
                        child: TextField(
                          controller: _name,
                          textCapitalization: TextCapitalization.sentences,
                          decoration: const InputDecoration(
                            labelText: 'Shift name',
                            hintText: 'Friday late',
                          ),
                          maxLength: 100,
                        ),
                      ),
                  ]),
                  const SizedBox(height: PmSpace.s6),
                  PmSectionHeader('Earlier shifts'),
                  if (earlier.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: PmSpace.s4),
                      child: Text(
                        'No shifts yet. Your first count sets the baseline.',
                        style: PmText.body.copyWith(color: context.pm.inkMuted),
                      ),
                    )
                  else
                    PmListGroup(children: [
                      for (final s in earlier)
                        Builder(builder: (context) {
                          final words =
                              StatusWords.shift(s['status'] as String?);
                          final start = s['scheduledStartTime'] as String?;
                          final end = s['scheduledEndTime'] as String?;
                          return PmListRow(
                            title: s['name'] as String,
                            subtitle: start != null && end != null
                                ? '$start–$end'
                                : null,
                            trailing: PmStatusChip(
                              label: words.label,
                              tone: words.tone,
                              icon: switch (words.tone) {
                                PmTone.success => Icons.check_circle_outline,
                                PmTone.attention => Icons.pending_outlined,
                                PmTone.info => Icons.local_bar_outlined,
                                _ => null,
                              },
                            ),
                            onTap: () => _openShift(s['id'] as String),
                          );
                        }),
                    ]),
                ],
              ],
            ),
          );
        },
      ),
    );
  }
}
