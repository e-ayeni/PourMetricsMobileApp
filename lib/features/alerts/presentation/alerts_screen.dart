import 'package:flutter/material.dart';
import '../../../core/ui/ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../../core/widgets/error_view.dart';
import '../../../core/providers/dio_provider.dart';
import '../../../core/constants/api_constants.dart';
import '../providers/alerts_provider.dart';
import '../../../core/widgets/pour_loading_indicator.dart';

class AlertsScreen extends ConsumerWidget {
  const AlertsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final alertsAsync = ref.watch(alertsListProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Alerts'),
        actions: [
          IconButton(
            tooltip: 'Refresh alerts',
            icon: const Icon(Icons.refresh),
            onPressed: () => ref.invalidate(alertsListProvider),
          ),
        ],
      ),
      body: alertsAsync.when(
        loading: () => Center(child: PourLoadingIndicator()),
        error: (e, _) => ErrorView(
          message:
              'Could not load alerts. Check your connection and try again.',
          onRetry: () => ref.invalidate(alertsListProvider),
        ),
        data: (alerts) {
          final list = alerts.cast<Map<String, dynamic>>();
          final open = list.where((a) => a['isAcknowledged'] != true).toList();
          final done = list.where((a) => a['isAcknowledged'] == true).toList();
          if (list.isEmpty) {
            return const PmEmptyState(
              title: 'All quiet',
              message:
                  'No alerts. Unusual pours and device problems show up here.',
              icon: Icons.notifications_none_outlined,
            );
          }
          return RefreshIndicator(
            onRefresh: () async => ref.invalidate(alertsListProvider),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(
                  PmSpace.s4, PmSpace.s2, PmSpace.s4, PmSpace.s8),
              children: [
                if (open.isNotEmpty) ...[
                  PmSectionHeader('Needs a look · ${open.length}'),
                  PmListGroup(children: [
                    for (final a in open) _AlertTile(data: a, ref: ref),
                  ]),
                  const SizedBox(height: PmSpace.s4),
                ],
                if (done.isNotEmpty) ...[
                  const PmSectionHeader('Seen'),
                  PmListGroup(children: [
                    for (final a in done) _AlertTile(data: a, ref: ref),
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

class _AlertTile extends StatelessWidget {
  const _AlertTile({required this.data, required this.ref});

  final Map<String, dynamic> data;
  final WidgetRef ref;

  @override
  Widget build(BuildContext context) {
    final type =
        data['alertType'] as String? ?? data['type'] as String? ?? 'Alert';
    final message = data['message'] as String? ?? '';
    final isAcknowledged = data['isAcknowledged'] as bool? ?? false;
    final ts = data['triggeredAt'] as String?;
    final time = ts != null
        ? DateFormat('d MMM HH:mm').format(DateTime.parse(ts).toLocal())
        : '';

    final tone = _tone(type);
    final t = context.pm.tone(tone);
    return PmListRow(
      leading: Container(
        width: 40,
        height: 40,
        decoration: BoxDecoration(color: t.tint, shape: BoxShape.circle),
        child: Icon(_typeIcon(type), color: t.strong, size: PmSize.iconSm),
      ),
      title: StatusWords.sentence(type),
      subtitle: [if (message.isNotEmpty) message, if (time.isNotEmpty) time]
          .join(' · '),
      showChevron: false,
      trailing: isAcknowledged
          ? Icon(Icons.check, color: context.pm.inkMuted)
          : TextButton(
              onPressed: () => _acknowledge(context, data['id'] as String?),
              child: const Text('Mark seen'),
            ),
    );
  }

  PmTone _tone(String type) {
    final t = type.toLowerCase();
    if (t.contains('battery') || t.contains('offline')) return PmTone.danger;
    if (t.contains('after')) return PmTone.info;
    return PmTone.attention;
  }

  IconData _typeIcon(String type) {
    final t = type.toLowerCase();
    if (t.contains('battery')) return Icons.battery_alert;
    if (t.contains('oversize')) return Icons.local_bar_outlined;
    if (t.contains('after')) return Icons.nightlight_outlined;
    return Icons.notifications;
  }

  Future<void> _acknowledge(BuildContext context, String? id) async {
    if (id == null) return;
    try {
      final dio = ref.read(dioProvider);
      await dio.post('${ApiConstants.alerts}/$id/acknowledge');
      ref.invalidate(alertsListProvider);
    } catch (_) {
      if (context.mounted) {
        showPmSnack(context,
            'Could not mark the alert as seen. Check your connection and try again.',
            tone: PmTone.danger);
      }
    }
  }
}
