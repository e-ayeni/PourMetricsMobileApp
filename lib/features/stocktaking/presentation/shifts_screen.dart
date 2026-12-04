import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../core/widgets/error_view.dart';
import '../../../core/widgets/ux_helpers.dart';
import '../../auth/providers/permissions_provider.dart';
import '../data/stocktake_repository.dart';
import '../providers/monitoring_provider.dart';

const _shiftsHelpPoints = [
  'A shift runs in three steps: Opening count, service, and Closing count.',
  'Pick your shift from the venue schedule (or enter a custom shift name if needed).',
  'During a count, zero the empty scale, scan a bottle, place it on the scale, wait for the vibration, and tap Accept & Next.',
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
    return Scaffold(
      appBar: AppBar(
        title: const Text('Shifts'),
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
                const PopupMenuItem(
                  value: 'scale',
                  child: Text('Connect scale'),
                ),
              const PopupMenuItem(
                value: 'stock',
                child: Text('Prepare stock & calibration'),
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
            return const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text('Shift counting is unavailable for this account.'),
              ),
            );
          }
          final qrTracking = a.qrTracking;
          final readyToStart =
              !_busy &&
              ref.can('counts.perform') &&
              _device != null &&
              _location != null &&
              (!_usingCustomName || _name.text.trim().isNotEmpty) &&
              (qrTracking
                  ? _bottleCount > 0
                  : (!_productsLoaded || _activeProductCount > 0));
          return RefreshIndicator(
            onRefresh: () async {
              if (a.venueId != null) await _load(a.venueId!);
            },
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                if (a.venues.length > 1) ...[
                  DropdownButtonFormField<String>(
                    initialValue: a.venueId,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Venue'),
                    items: a.venues
                        .map(
                          (v) => DropdownMenuItem(
                            value: v['id'] as String,
                            child: Text('${v['name']}'),
                          ),
                        )
                        .toList(),
                    onChanged: _busy
                        ? null
                        : (v) {
                            ref.read(selectedVenueProvider.notifier).state = v;
                          },
                  ),
                  const SizedBox(height: 16),
                ],
                if (_error != null) InlineErrorBanner(message: _error!),
                if (_loading) const LinearProgressIndicator(),
                if (a.venueId == null)
                  const NoticeBanner(
                    message: 'Ask an administrator to create a venue first.',
                  ),
                if (!_loading && a.venueId == _loadedVenue) ...[
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            'Start a shift',
                            style: Theme.of(context).textTheme.titleLarge,
                          ),
                          const SizedBox(height: 12),
                          DropdownButtonFormField<String>(
                            initialValue: _location,
                            isExpanded: true,
                            decoration: const InputDecoration(
                              labelText: 'Stock area',
                            ),
                            items: _locations
                                .map(
                                  (l) => DropdownMenuItem(
                                    value: l['id'] as String,
                                    child: Text(l['name'] as String),
                                  ),
                                )
                                .toList(),
                            onChanged: _busy
                                ? null
                                : (v) async {
                                    setState(() {
                                      _location = v;
                                      _expected = null;
                                    });
                                    if (v != null) {
                                      try {
                                        final exp = await ref
                                            .read(stocktakeRepositoryProvider)
                                            .expectedStock(v);
                                        if (mounted && _location == v) {
                                          setState(() => _expected = exp);
                                        }
                                      } catch (_) {}
                                    }
                                  },
                          ),
                          const SizedBox(height: 12),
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
                            )
                          else
                            DropdownButtonFormField<String>(
                              initialValue: _device,
                              isExpanded: true,
                              decoration: const InputDecoration(
                                labelText: 'Scale',
                              ),
                              items: _devices
                                  .map(
                                    (d) => DropdownMenuItem(
                                      value: d['id'] as String,
                                      child: Text(d['barLocation'] as String),
                                    ),
                                  )
                                  .toList(),
                              onChanged: _busy
                                  ? null
                                  : (v) => setState(() => _device = v),
                            ),
                          const SizedBox(height: 12),
                          if (qrTracking) ...[
                            if (_bottleCount == 0)
                              InlineErrorBanner(
                                message:
                                    'No bottles in this stock area. Receive bottles in Stock before starting.',
                                actionLabel: 'Open Stock',
                                onAction: () => context.go('/inventory'),
                              )
                            else
                              Text(
                                '$_bottleCount bottles ready in this area.',
                                style: Theme.of(context).textTheme.bodyMedium,
                              ),
                          ] else if (_productsLoaded &&
                              _activeProductCount == 0) ...[
                            InlineErrorBanner(
                              message:
                                  'No active products yet. Add at least one product in Stock before starting a shift.',
                              actionLabel: 'Open Stock',
                              onAction: () => context.go('/inventory'),
                            ),
                          ] else ...[
                            Builder(
                              builder: (context) {
                                final count =
                                    (_expected?['productCount'] as num?)
                                        ?.toInt() ??
                                    0;
                                final sealed =
                                    (_expected?['totalSealedBottles'] as num?)
                                        ?.toInt() ??
                                    0;
                                final open =
                                    (_expected?['totalOpenBottles'] as num?)
                                        ?.toInt() ??
                                    0;
                                final label = count > 0
                                    ? '$count product${count == 1 ? '' : 's'} expected ($sealed sealed, $open open)'
                                    : 'Initial count · scan bottles on the shelf to set your baseline.';
                                return Text(
                                  label,
                                  style: Theme.of(context).textTheme.bodyMedium,
                                );
                              },
                            ),
                          ],
                          const SizedBox(height: 12),
                          if (_templates.isNotEmpty) ...[
                            DropdownButtonFormField<String>(
                              key: ValueKey('shift-tpl-$_selectedTemplate'),
                              initialValue: _selectedTemplate,
                              isExpanded: true,
                              decoration: const InputDecoration(
                                labelText: 'Shift',
                              ),
                              items: [
                                ..._templates.map(
                                  (t) => DropdownMenuItem(
                                    value: t['id'] as String,
                                    child: Text(
                                      '${t['name']} (${t['startTime']}–${t['endTime']})',
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                ),
                                const DropdownMenuItem(
                                  value: _customShiftValue,
                                  child: Text('Custom shift…'),
                                ),
                              ],
                              onChanged: _busy
                                  ? null
                                  : (v) =>
                                        setState(() => _selectedTemplate = v),
                            ),
                            const SizedBox(height: 12),
                          ],
                          if (_usingCustomName) ...[
                            TextField(
                              controller: _name,
                              decoration: const InputDecoration(
                                labelText: 'Shift name',
                              ),
                              maxLength: 100,
                            ),
                            const SizedBox(height: 4),
                          ],
                          FilledButton(
                            onPressed: readyToStart
                                ? () => _start(qrTracking)
                                : null,
                            child: const Text('Start opening count'),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),
                  Text(
                    'Recent shifts',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  const SizedBox(height: 8),
                  if (_shifts.isEmpty)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 16),
                      child: Text(
                        'No shifts yet. Start an opening count above.',
                      ),
                    ),
                  ..._shifts.map((s) {
                    final start = s['scheduledStartTime'] as String?;
                    final end = s['scheduledEndTime'] as String?;
                    final schedule =
                        start != null && end != null ? '$start–$end · ' : '';
                    return Card(
                      child: ListTile(
                        title: Text(s['name'] as String),
                        subtitle: Text('$schedule${s['status']}'),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () async {
                          await context.push('/shifts/${s['id']}');
                          if (mounted && _loadedVenue != null) {
                            await _load(_loadedVenue!);
                          }
                        },
                      ),
                    );
                  }),
                ],
              ],
            ),
          );
        },
      ),
    );
  }
}
