import '../../auth/providers/permissions_provider.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import '../../../core/ui/ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../core/constants/api_constants.dart';
import '../../../core/providers/dio_provider.dart';
import '../../../core/widgets/error_view.dart';
import '../providers/inventory_provider.dart';
import 'detail_widgets.dart';
import '../../../core/widgets/pour_loading_indicator.dart';

class BottleDetailScreen extends ConsumerStatefulWidget {
  const BottleDetailScreen({super.key, required this.bottleId});
  final String bottleId;

  @override
  ConsumerState<BottleDetailScreen> createState() => _BottleDetailScreenState();
}

class _BottleDetailScreenState extends ConsumerState<BottleDetailScreen> {
  bool _editing = false;
  bool _saving = false;
  Map<String, dynamic>? _data;
  late Future<Response<dynamic>> _loadFuture;

  late final TextEditingController _rfidCtrl;
  String? _selectedVenueId;

  @override
  void initState() {
    super.initState();
    _rfidCtrl = TextEditingController();
    _loadFuture = _fetchBottle();
  }

  Future<Response<dynamic>> _fetchBottle() =>
      ref.read(dioProvider).get('${ApiConstants.bottles}/${widget.bottleId}');

  @override
  void dispose() {
    _rfidCtrl.dispose();
    super.dispose();
  }

  void _populate(Map<String, dynamic> d) {
    _data = d;
    _rfidCtrl.text = d['rfidTag'] as String? ?? '';
    _selectedVenueId = d['venueId'] as String?;
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      final changes = {
        'rfidTag': _rfidCtrl.text.trim(),
        'venueId': _selectedVenueId,
      };
      await ref
          .read(bottlesListProvider.notifier)
          .updateBottle(widget.bottleId, changes);
      if (!mounted) return;
      setState(() => _editing = false);
      showPmSnack(context, 'Bottle updated', tone: PmTone.success);
    } catch (_) {
      if (!mounted) return;
      showPmSnack(
          context, 'Could not save. Check your connection and try again.',
          tone: PmTone.danger);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _retire(Map<String, dynamic> d) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Retire bottle'),
        content: const Text(
          'This bottle will be marked retired and removed from active service.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(
              'Retire',
              style: TextStyle(color: context.pm.danger),
            ),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      await ref
          .read(bottlesListProvider.notifier)
          .retireBottle(widget.bottleId);
      if (!mounted) return;
      context.pop();
    } catch (_) {
      if (!mounted) return;
      showPmSnack(context,
          'Could not retire the bottle. Check your connection and try again.',
          tone: PmTone.danger);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isAdmin = ref.can('bottles.retire');

    return FutureBuilder<Response<dynamic>>(
      future: _loadFuture,
      builder: (context, snap) {
        if (snap.connectionState == ConnectionState.waiting) {
          return const Scaffold(body: Center(child: PourLoadingIndicator()));
        }
        if (snap.hasError || snap.data == null) {
          return Scaffold(
            appBar: AppBar(title: const Text('Bottle')),
            body: ErrorView(
              message:
                  'Could not load bottle details. Check your connection and try again.',
              onRetry: () => setState(() => _loadFuture = _fetchBottle()),
            ),
          );
        }

        final d = snap.data!.data as Map<String, dynamic>;
        if (_data == null) _populate(d);

        final product = d['productName'] as String? ?? 'Unknown';
        final rfid = d['rfidTag'] as String? ?? '';
        final venue = d['venueName'] as String? ?? '';
        final coaster = d['coasterName'] as String?;
        final barLocation = d['barLocation'] as String?;
        final weightG = (d['currentWeightG'] as num?)?.toDouble() ?? 0;
        final fullG = (d['fullWeightG'] as num?)?.toDouble() ?? 1;
        final emptyG = (d['emptyWeightG'] as num?)?.toDouble() ?? 0;
        final isRetired = d['isRetired'] as bool? ?? false;
        final fillPct = fullG > emptyG
            ? ((weightG - emptyG) / (fullG - emptyG)).clamp(0.0, 1.0)
            : 0.0;

        return Scaffold(
          appBar: AppBar(
            title: Text(product),
            actions: [
              if (isAdmin && !isRetired && !_editing)
                IconButton(
                  tooltip: 'Edit bottle',
                  icon: const Icon(Icons.edit_outlined),
                  onPressed: () => setState(() => _editing = true),
                ),
            ],
          ),
          bottomNavigationBar: _editing
              ? PmActionBar(children: [
                  FilledButton(
                    style: FilledButton.styleFrom(
                        minimumSize: const Size.fromHeight(PmSize.control)),
                    onPressed: _saving ? null : _save,
                    child: Text(_saving ? 'Saving…' : 'Save changes'),
                  ),
                  TextButton(
                    onPressed: _saving
                        ? null
                        : () => setState(() {
                              _editing = false;
                              _populate(d);
                            }),
                    child: const Text('Cancel'),
                  ),
                ])
              : null,
          body: ListView(
            padding: const EdgeInsets.fromLTRB(
                PmSpace.s4, PmSpace.s2, PmSpace.s4, PmSpace.s8),
            children: [
              PmCard(
                child: Row(children: [
                  BottleLevel(
                    width: 56,
                    height: 142,
                    fillPercent: fillPct,
                    isRetired: isRetired,
                  ),
                  const SizedBox(width: PmSpace.s5),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(product, style: PmText.title),
                        const SizedBox(height: PmSpace.s2),
                        Text(
                          isRetired ? 'Retired' : PmFormat.percent(fillPct),
                          style: PmText.metricXl,
                        ),
                        Text(
                          PmFormat.grams(weightG),
                          style: PmText.metricSm
                              .copyWith(color: context.pm.inkMuted),
                        ),
                        const SizedBox(height: PmSpace.s2),
                        if (isRetired)
                          const PmStatusChip(
                              label: 'Retired',
                              tone: PmTone.neutral,
                              icon: Icons.block)
                        else if (BottleLevelRule.isLow(fillPct))
                          const PmStatusChip(
                              label: 'Low',
                              tone: PmTone.attention,
                              icon: Icons.priority_high),
                      ],
                    ),
                  ),
                ]),
              ),
              const SizedBox(height: PmSpace.s4),
              InfoSection(
                title: 'Bottle details',
                rows: [
                  if (_editing) ...[
                    EditRow(
                      label: 'Bottle QR identifier',
                      child: TextFormField(
                        controller: _rfidCtrl,
                        readOnly: true,
                        decoration: const InputDecoration(
                          prefixIcon: Icon(Icons.nfc),
                        ),
                      ),
                    ),
                  ] else ...[
                    InfoRow(
                      label: 'Bottle QR identifier',
                      value: rfid,
                      mono: true,
                    ),
                  ],
                  InfoRow(label: 'Product', value: product),
                ],
              ),
              const SizedBox(height: PmSpace.s4),
              InfoSection(
                title: 'Location',
                rows: [
                  if (_editing) ...[
                    EditRow(
                      label: 'Venue',
                      child: _VenueDropdown(
                        currentId: _selectedVenueId,
                        onChanged: (v) => setState(() => _selectedVenueId = v),
                      ),
                    ),
                  ] else ...[
                    InfoRow(label: 'Venue', value: venue),
                  ],
                  InfoRow(
                    label: 'Status',
                    value: _locationLabel(
                      d['location'] as String? ?? 'Bar',
                      coaster,
                    ),
                  ),
                  InfoRow(
                    label: 'Coaster',
                    value: coaster != null
                        ? '$coaster${barLocation != null ? ' · $barLocation' : ''}'
                        : 'Not on a coaster',
                  ),
                ],
              ),
              const SizedBox(height: PmSpace.s4),
              InfoSection(
                title: 'Weights',
                rows: [
                  InfoRow(
                    label: 'Current',
                    value: PmFormat.grams(weightG),
                    mono: true,
                  ),
                  InfoRow(
                    label: 'Full',
                    value: PmFormat.grams(fullG),
                    mono: true,
                  ),
                  InfoRow(
                    label: 'Empty bottle weight',
                    value: PmFormat.grams(emptyG),
                    mono: true,
                  ),
                ],
              ),
              if (!isRetired &&
                  ref.can('stock.move') &&
                  (d['location'] == 'Stockroom' || d['location'] == 'Bar')) ...[
                const SizedBox(height: 16),
                OutlinedButton.icon(
                  icon: Icon(
                    d['location'] == 'Stockroom'
                        ? Icons.local_bar_outlined
                        : Icons.inventory_2_outlined,
                  ),
                  label: Text(
                    d['location'] == 'Stockroom'
                        ? 'Move to the bar'
                        : 'Move to the stockroom',
                  ),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(double.infinity, 48),
                  ),
                  onPressed: () async {
                    final target =
                        d['location'] == 'Stockroom' ? 'Bar' : 'Stockroom';
                    try {
                      await ref
                          .read(bottlesListProvider.notifier)
                          .moveBottleLocation(widget.bottleId, target);
                      if (!context.mounted) return;
                      setState(() {
                        _data = null;
                        _loadFuture = _fetchBottle();
                      });
                      showPmSnack(
                          context,
                          target == 'Bar'
                              ? 'Moved to the bar'
                              : 'Moved to the stockroom',
                          tone: PmTone.success);
                    } catch (_) {
                      if (!context.mounted) return;
                      showPmSnack(context,
                          'Could not move bottle. Check your connection and try again.',
                          tone: PmTone.danger);
                    }
                  },
                ),
              ],
              if (isAdmin && !isRetired) ...[
                const SizedBox(height: 32),
                const Divider(),
                const SizedBox(height: 16),
                OutlinedButton.icon(
                  icon: Icon(
                    Icons.archive_outlined,
                    color: context.pm.danger,
                  ),
                  label: Text(
                    'Retire bottle',
                    style: TextStyle(color: context.pm.danger),
                  ),
                  style: OutlinedButton.styleFrom(
                    side: BorderSide(color: context.pm.danger),
                    minimumSize: const Size(double.infinity, 52),
                  ),
                  onPressed: () => _retire(d),
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}

String _locationLabel(String location, String? coasterName) =>
    switch (location) {
      'Stockroom' => 'In stockroom',
      'OnCoaster' => 'On coaster',
      'TableService' => 'Table service',
      _ => 'At bar',
    };

class _VenueDropdown extends ConsumerWidget {
  const _VenueDropdown({required this.currentId, required this.onChanged});
  final String? currentId;
  final ValueChanged<String?> onChanged;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(venuesListProvider);
    return async.when(
      loading: () => const LinearProgressIndicator(),
      error: (_, __) => Text('Could not load venues',
          style: PmText.bodySm.copyWith(color: context.pm.inkMuted)),
      data: (venues) => DropdownButtonFormField<String>(
        initialValue: currentId,
        decoration: const InputDecoration(),
        items: venues
            .map(
              (v) => DropdownMenuItem<String>(
                value: v['id'] as String,
                child: Text(v['name'] as String? ?? ''),
              ),
            )
            .toList(),
        onChanged: onChanged,
      ),
    );
  }
}
