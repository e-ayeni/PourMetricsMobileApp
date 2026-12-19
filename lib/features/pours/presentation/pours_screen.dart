import 'package:flutter/material.dart';
import '../../../core/ui/ui.dart';
import '../../../core/utils/money.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../../core/widgets/error_view.dart';
import '../providers/pours_provider.dart';
import '../../../core/widgets/pour_loading_indicator.dart';

class PoursScreen extends ConsumerWidget {
  const PoursScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final filter = ref.watch(poursFilterProvider);
    final page = ref.watch(poursPageProvider);
    final query = PoursQuery(filter: filter, page: page);
    final poursAsync = ref.watch(poursListProvider(query));
    final hasActiveFilter = filter.preset != DatePreset.today ||
        filter.oversizeOnly ||
        filter.afterHoursOnly;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Pours'),
        actions: [
          IconButton(
            icon: Badge(
              isLabelVisible: hasActiveFilter,
              backgroundColor: context.pm.action,
              child: const Icon(Icons.filter_list),
            ),
            tooltip: 'Filter',
            onPressed: () => _showFilterSheet(context, ref, filter),
          ),
          IconButton(
            tooltip: 'Refresh pours',
            icon: const Icon(Icons.refresh),
            onPressed: () {
              ref.invalidate(poursListProvider);
              ref.read(poursPageProvider.notifier).state = 1;
            },
          ),
        ],
      ),
      body: Column(
        children: [
          _ActiveFilterBar(filter: filter, ref: ref),
          Expanded(
            child: poursAsync.when(
              loading: () => Center(child: PourLoadingIndicator()),
              error: (e, _) => ErrorView(
                message:
                    'Could not load pours. Check your connection and try again.',
                onRetry: () => ref.invalidate(poursListProvider),
              ),
              data: (pours) => RefreshIndicator(
                onRefresh: () async {
                  ref.invalidate(poursListProvider);
                  ref.read(poursPageProvider.notifier).state = 1;
                },
                child: pours.isEmpty
                    ? ListView(children: const [
                        SizedBox(height: PmSpace.s8),
                        PmEmptyState(
                          title: 'No pours here',
                          message: 'Nothing matches these filters.',
                          icon: Icons.local_bar_outlined,
                        ),
                      ])
                    : ListView(
                        padding: const EdgeInsets.fromLTRB(
                            PmSpace.s4, PmSpace.s2, PmSpace.s4, PmSpace.s4),
                        children: [
                          PmListGroup(children: [
                            for (final p in pours.cast<Map<String, dynamic>>())
                              _PourEventTile(data: p),
                          ]),
                        ],
                      ),
              ),
            ),
          ),
          _Pagination(page: page, poursAsync: poursAsync),
        ],
      ),
    );
  }

  void _showFilterSheet(
      BuildContext context, WidgetRef ref, PoursFilter current) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (_) => _FilterSheet(current: current, ref: ref),
    );
  }
}

// ── Active filter summary bar ─────────────────────────────────────────────────

class _ActiveFilterBar extends StatelessWidget {
  const _ActiveFilterBar({required this.filter, required this.ref});

  final PoursFilter filter;
  final WidgetRef ref;

  @override
  Widget build(BuildContext context) {
    final fmt = DateFormat('d MMM');
    final dateLabel = switch (filter.preset) {
      DatePreset.today => 'Today',
      DatePreset.yesterday => 'Yesterday',
      DatePreset.sevenDays => 'Last 7 days',
      DatePreset.custom =>
        '${fmt.format(filter.from)} – ${fmt.format(filter.to)}',
    };

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: context.pm.surface,
        border: Border(bottom: BorderSide(color: context.pm.border)),
      ),
      child: Row(
        children: [
          Icon(Icons.calendar_today_outlined,
              size: 14, color: context.pm.inkMuted),
          SizedBox(width: 6),
          Text(dateLabel,
              style: PmText.bodySm.copyWith(color: context.pm.inkMuted)),
          if (filter.oversizeOnly) ...[
            const SizedBox(width: 8),
            const PmStatusChip(
                label: 'Oversize',
                tone: PmTone.attention,
                icon: Icons.priority_high),
          ],
          if (filter.afterHoursOnly) ...[
            const SizedBox(width: 8),
            const PmStatusChip(
                label: 'After hours',
                tone: PmTone.info,
                icon: Icons.nightlight_outlined),
          ],
          const Spacer(),
          if (filter.oversizeOnly ||
              filter.afterHoursOnly ||
              filter.preset != DatePreset.today)
            TextButton(
              onPressed: () {
                ref.read(poursFilterProvider.notifier).state =
                    PoursFilter.today();
                ref.read(poursPageProvider.notifier).state = 1;
              },
              child: const Text('Clear'),
            ),
        ],
      ),
    );
  }
}

// ── Filter bottom sheet ───────────────────────────────────────────────────────

class _FilterSheet extends ConsumerStatefulWidget {
  const _FilterSheet({required this.current, required this.ref});

  final PoursFilter current;
  final WidgetRef ref;

  @override
  ConsumerState<_FilterSheet> createState() => _FilterSheetState();
}

class _FilterSheetState extends ConsumerState<_FilterSheet> {
  late DatePreset _preset;
  late DateTime _from;
  late DateTime _to;
  late bool _oversizeOnly;
  late bool _afterHoursOnly;

  @override
  void initState() {
    super.initState();
    _preset = widget.current.preset;
    _from = widget.current.from;
    _to = widget.current.to;
    _oversizeOnly = widget.current.oversizeOnly;
    _afterHoursOnly = widget.current.afterHoursOnly;
  }

  void _applyPreset(DatePreset preset) {
    final now = DateTime.now();
    setState(() {
      _preset = preset;
      switch (preset) {
        case DatePreset.today:
          _from = DateTime(now.year, now.month, now.day);
          _to = now;
        case DatePreset.yesterday:
          final y = now.subtract(const Duration(days: 1));
          _from = DateTime(y.year, y.month, y.day);
          _to = DateTime(y.year, y.month, y.day, 23, 59, 59);
        case DatePreset.sevenDays:
          _from = now.subtract(const Duration(days: 7));
          _to = now;
        case DatePreset.custom:
          break; // handled by date picker
      }
    });
  }

  Future<void> _pickCustomRange() async {
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime.now().subtract(const Duration(days: 365)),
      lastDate: DateTime.now(),
      initialDateRange: DateTimeRange(start: _from, end: _to),
    );
    if (picked != null) {
      setState(() {
        _preset = DatePreset.custom;
        _from = picked.start;
        _to = DateTime(
            picked.end.year, picked.end.month, picked.end.day, 23, 59, 59);
      });
    }
  }

  void _apply() {
    widget.ref.read(poursFilterProvider.notifier).state =
        PoursFilter.today().copyWith(
      preset: _preset,
      from: _from,
      to: _to,
      oversizeOnly: _oversizeOnly,
      afterHoursOnly: _afterHoursOnly,
    );
    widget.ref.read(poursPageProvider.notifier).state = 1;
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(
          20, 20, 20, MediaQuery.of(context).viewInsets.bottom + 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Date range
          Text('Date range', style: PmText.subtitle),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            children: [
              _PresetChip(
                  label: 'Today',
                  selected: _preset == DatePreset.today,
                  onTap: () => _applyPreset(DatePreset.today)),
              _PresetChip(
                  label: 'Yesterday',
                  selected: _preset == DatePreset.yesterday,
                  onTap: () => _applyPreset(DatePreset.yesterday)),
              _PresetChip(
                  label: 'Last 7 days',
                  selected: _preset == DatePreset.sevenDays,
                  onTap: () => _applyPreset(DatePreset.sevenDays)),
              _PresetChip(
                  label: _preset == DatePreset.custom
                      ? '${DateFormat('d MMM').format(_from)} – ${DateFormat('d MMM').format(_to)}'
                      : 'Custom…',
                  selected: _preset == DatePreset.custom,
                  onTap: _pickCustomRange),
            ],
          ),

          SizedBox(height: 24),

          // Flag filters
          Text('Event type', style: PmText.subtitle),
          const SizedBox(height: 12),
          SwitchListTile(
            value: _oversizeOnly,
            onChanged: (v) => setState(() => _oversizeOnly = v),
            title: const Text('Oversize pours only'),
            contentPadding: EdgeInsets.zero,
          ),
          SwitchListTile(
            value: _afterHoursOnly,
            onChanged: (v) => setState(() => _afterHoursOnly = v),
            title: const Text('After hours only'),
            contentPadding: EdgeInsets.zero,
          ),

          const SizedBox(height: 16),
          FilledButton(
            style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(PmSize.control)),
            onPressed: _apply,
            child: const Text('Show pours'),
          ),
        ],
      ),
    );
  }
}

class _PresetChip extends StatelessWidget {
  const _PresetChip(
      {required this.label, required this.selected, required this.onTap});

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => FilterChip(
        label: Text(label),
        selected: selected,
        onSelected: (_) => onTap(),
        showCheckmark: false,
        labelStyle: PmText.label.copyWith(
          color: selected ? context.pm.bg : context.pm.ink,
        ),
      );
}

// ── Pour event tile ───────────────────────────────────────────────────────────

class _PourEventTile extends StatelessWidget {
  const _PourEventTile({required this.data});

  final Map<String, dynamic> data;

  @override
  Widget build(BuildContext context) {
    final product = data['productName'] as String? ?? 'Unknown';
    final venue = data['venueName'] as String? ?? '';
    final volume = (data['volumeMl'] as num?)?.toDouble() ?? 0.0;
    final revenue = (data['estimatedRevenue'] as num?)?.toDouble() ?? 0.0;
    final isOversize = data['isOversize'] as bool? ?? false;
    final isAfterHours = data['isAfterHours'] as bool? ?? false;
    final ts = data['timestamp'] as String?;
    final time = ts != null
        ? DateFormat('d MMM · HH:mm').format(DateTime.parse(ts).toLocal())
        : '';

    return PmListRow(
      title: product,
      subtitle: [
        if (venue.isNotEmpty) venue,
        if (time.isNotEmpty) time,
        if (isOversize) 'Oversize',
        if (isAfterHours) 'After hours',
      ].join(' · '),
      leading: isOversize || isAfterHours
          ? Icon(
              isOversize ? Icons.priority_high : Icons.nightlight_outlined,
              color: isOversize ? context.pm.actionStrong : context.pm.info,
            )
          : Icon(Icons.local_bar_outlined, color: context.pm.inkMuted),
      trailing: Column(
        crossAxisAlignment: CrossAxisAlignment.end,
        mainAxisSize: MainAxisSize.min,
        children: [
          PmRowValue(PmFormat.ml(volume)),
          Text(formatMoney(revenue, data['currency'] as String?),
              style: PmText.caption.copyWith(color: context.pm.inkMuted)),
        ],
      ),
    );
  }
}

// ── Pagination ────────────────────────────────────────────────────────────────

class _Pagination extends ConsumerWidget {
  const _Pagination({required this.page, required this.poursAsync});

  final int page;
  final AsyncValue<List<dynamic>> poursAsync;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hasMore = poursAsync.valueOrNull?.length == 20;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: BoxDecoration(
        color: context.pm.surface,
        border: Border(top: BorderSide(color: context.pm.border)),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          TextButton.icon(
            onPressed: page > 1
                ? () => ref.read(poursPageProvider.notifier).state = page - 1
                : null,
            icon: const Icon(Icons.chevron_left),
            label: const Text('Newer'),
          ),
          Text('Page $page',
              style: PmText.bodySm.copyWith(color: context.pm.inkMuted)),
          TextButton.icon(
            onPressed: hasMore
                ? () => ref.read(poursPageProvider.notifier).state = page + 1
                : null,
            icon: const Icon(Icons.chevron_right),
            label: const Text('Older'),
          ),
        ],
      ),
    );
  }
}
