import 'package:flutter/material.dart';
import '../../../core/ui/ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/providers/dio_provider.dart';
import '../../../core/constants/api_constants.dart';
import '../../../core/widgets/error_view.dart';
import '../providers/alerts_provider.dart';
import '../../../core/widgets/pour_loading_indicator.dart';

class AlertConfigScreen extends ConsumerStatefulWidget {
  const AlertConfigScreen({super.key});

  @override
  ConsumerState<AlertConfigScreen> createState() => _AlertConfigScreenState();
}

class _AlertConfigScreenState extends ConsumerState<AlertConfigScreen> {
  bool _saving = false;

  // Editable state — initialised from fetched config
  bool? _enabled;
  double? _oversizeMl;
  TimeOfDay? _afterHoursStart;
  TimeOfDay? _afterHoursEnd;

  void _initFrom(Map<String, dynamic> config) {
    _enabled ??= config['enabled'] as bool? ?? true;
    _oversizeMl ??= (config['oversizeThresholdMl'] as num?)?.toDouble() ?? 50.0;
    _afterHoursStart ??=
        _parseTime(config['afterHoursStart'] as String? ?? '23:00');
    _afterHoursEnd ??=
        _parseTime(config['afterHoursEnd'] as String? ?? '06:00');
  }

  TimeOfDay _parseTime(String hhmm) {
    final parts = hhmm.split(':');
    return TimeOfDay(hour: int.parse(parts[0]), minute: int.parse(parts[1]));
  }

  String _formatTime(TimeOfDay t) =>
      '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      await ref.read(dioProvider).put(
        '${ApiConstants.alerts}/config',
        data: {
          'enabled': _enabled,
          'oversizeThresholdMl': _oversizeMl?.round(),
          'afterHoursStart': _formatTime(_afterHoursStart!),
          'afterHoursEnd': _formatTime(_afterHoursEnd!),
        },
      );
      if (!mounted) return;
      ref.invalidate(alertConfigProvider);
      showPmSnack(context, 'Alert settings saved', tone: PmTone.success);
      Navigator.of(context).pop();
    } catch (_) {
      if (!mounted) return;
      showPmSnack(
          context, 'Could not save. Check your connection and try again.',
          tone: PmTone.danger);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final configAsync = ref.watch(alertConfigProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Alert settings'),
      ),
      bottomNavigationBar: PmActionBar(children: [
        FilledButton(
          style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(PmSize.controlLg)),
          onPressed: _saving ? null : _save,
          child: Text(_saving ? 'Saving…' : 'Save alert settings'),
        ),
      ]),
      body: configAsync.when(
        loading: () => Center(child: PourLoadingIndicator()),
        error: (e, _) => ErrorView(
          message:
              'Could not load alert settings. Check your connection and try again.',
          onRetry: () => ref.invalidate(alertConfigProvider),
        ),
        data: (config) {
          _initFrom(config);
          return ListView(
            padding: const EdgeInsets.all(PmSpace.s4),
            children: [
              // ── Master toggle ───────────────────────────────────────────
              PmCard(
                padding: EdgeInsets.zero,
                child: SwitchListTile(
                  value: _enabled ?? true,
                  onChanged: (v) => setState(() => _enabled = v),
                  title: const Text('Alerts on'),
                  subtitle: const Text('Turn off to silence every alert'),
                ),
              ),

              const SizedBox(height: 20),

              // ── Oversize threshold ──────────────────────────────────────
              _Section(
                title: 'Oversize pour threshold',
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          PmFormat.ml(_oversizeMl ?? 50),
                          style: PmText.metricLg,
                        ),
                        const SizedBox(width: 8),
                        Text(
                          'or more in one pour raises an alert',
                          style: PmText.bodySm
                              .copyWith(color: context.pm.inkMuted),
                        ),
                      ],
                    ),
                    Slider(
                      value: _oversizeMl ?? 50,
                      min: 20,
                      max: 120,
                      divisions: 20,
                      onChanged: (_enabled ?? true)
                          ? (v) => setState(() => _oversizeMl = v)
                          : null,
                    ),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text('20 ml',
                            style: PmText.bodySm
                                .copyWith(color: context.pm.inkMuted)),
                        Text('120 ml',
                            style: PmText.bodySm
                                .copyWith(color: context.pm.inkMuted)),
                      ],
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 16),

              // ── After-hours window ──────────────────────────────────────
              _Section(
                title: 'After-hours window',
                child: Column(
                  children: [
                    _TimePicker(
                      label: 'Starts at',
                      time: _afterHoursStart ??
                          const TimeOfDay(hour: 23, minute: 0),
                      enabled: _enabled ?? true,
                      onChanged: (t) => setState(() => _afterHoursStart = t),
                    ),
                    const SizedBox(height: 12),
                    _TimePicker(
                      label: 'Ends at',
                      time:
                          _afterHoursEnd ?? const TimeOfDay(hour: 6, minute: 0),
                      enabled: _enabled ?? true,
                      onChanged: (t) => setState(() => _afterHoursEnd = t),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Icon(Icons.info_outline,
                            size: 14, color: context.pm.inkMuted),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            'Pours between ${_formatTime(_afterHoursStart ?? const TimeOfDay(hour: 23, minute: 0))} '
                            'and ${_formatTime(_afterHoursEnd ?? const TimeOfDay(hour: 6, minute: 0))} '
                            'will be flagged.',
                            style: PmText.bodySm
                                .copyWith(color: context.pm.inkMuted),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

// ── Supporting widgets ────────────────────────────────────────────────────────

class _Section extends StatelessWidget {
  const _Section({required this.title, required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) => PmCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: PmText.subtitle),
            const SizedBox(height: PmSpace.s3),
            child,
          ],
        ),
      );
}

class _TimePicker extends StatelessWidget {
  const _TimePicker({
    required this.label,
    required this.time,
    required this.enabled,
    required this.onChanged,
  });

  final String label;
  final TimeOfDay time;
  final bool enabled;
  final ValueChanged<TimeOfDay> onChanged;

  @override
  Widget build(BuildContext context) => PmListGroup(children: [
        PmListRow(
          leading: Icon(Icons.access_time,
              color: enabled ? context.pm.ink : context.pm.inkMuted),
          title: label,
          trailing: Text(time.format(context), style: PmText.metricMd),
          showChevron: false,
          onTap: enabled
              ? () async {
                  final picked =
                      await showTimePicker(context: context, initialTime: time);
                  if (picked != null) onChanged(picked);
                }
              : null,
        ),
      ]);
}
