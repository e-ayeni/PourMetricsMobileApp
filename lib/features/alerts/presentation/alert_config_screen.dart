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
    if (_oversizeMl == null) {
      _oversizeMl =
          (config['oversizeThresholdMl'] as num?)?.toDouble() ?? 50.0;
    }
    if (_afterHoursStart == null) {
      _afterHoursStart = _parseTime(
          config['afterHoursStart'] as String? ?? '23:00');
    }
    if (_afterHoursEnd == null) {
      _afterHoursEnd = _parseTime(
          config['afterHoursEnd'] as String? ?? '06:00');
    }
  }

  TimeOfDay _parseTime(String hhmm) {
    final parts = hhmm.split(':');
    return TimeOfDay(
        hour: int.parse(parts[0]), minute: int.parse(parts[1]));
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
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
            content: Text('Alert settings saved'),
            backgroundColor: context.pm.success),
      );
      Navigator.of(context).pop();
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
            content: Text('Failed to save'),
            backgroundColor: context.pm.danger),
      );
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
        actions: [
          TextButton(
            onPressed: _saving ? null : _save,
            child: _saving
                ? SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                        strokeWidth: 2, color: context.pm.actionStrong))
                : Text('Save',
                    style: TextStyle(
                        color: context.pm.actionStrong,
                        fontWeight: FontWeight.w700)),
          ),
        ],
      ),
      body: configAsync.when(
        loading: () => Center(child: PourLoadingIndicator()),
        error: (e, _) => ErrorView(
          message: 'Failed to load config',
          onRetry: () => ref.invalidate(alertConfigProvider),
        ),
        data: (config) {
          _initFrom(config);
          return ListView(
            padding: const EdgeInsets.all(20),
            children: [
              // ── Master toggle ───────────────────────────────────────────
              Card(
                child: SwitchListTile(
                  value: _enabled ?? true,
                  onChanged: (v) => setState(() => _enabled = v),
                  title: Text('Alerts enabled',
                      style: PmText.subtitle),
                  subtitle: Text('Turn off to silence all alerts',
                      style: PmText.bodySm.copyWith(color: context.pm.inkMuted)),
                  activeColor: context.pm.actionStrong,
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
                          '${_oversizeMl?.round() ?? 50} ml',
                          style: TextStyle(
                              fontSize: 28,
                              fontWeight: FontWeight.w700,
                              color: context.pm.actionStrong),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          'triggers an alert',
                          style: PmText.bodySm.copyWith(color: context.pm.inkMuted),
                        ),
                      ],
                    ),
                    Slider(
                      value: _oversizeMl ?? 50,
                      min: 20,
                      max: 120,
                      divisions: 20,
                      activeColor: context.pm.actionStrong,
                      onChanged: (_enabled ?? true)
                          ? (v) => setState(() => _oversizeMl = v)
                          : null,
                    ),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text('20 ml', style: PmText.bodySm.copyWith(color: context.pm.inkMuted)),
                        Text('120 ml', style: PmText.bodySm.copyWith(color: context.pm.inkMuted)),
                      ],
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 16),

              // ── After-hours window ──────────────────────────────────────
              _Section(
                title: 'After-Hours Window',
                child: Column(
                  children: [
                    _TimePicker(
                      label: 'Starts at',
                      time: _afterHoursStart ?? const TimeOfDay(hour: 23, minute: 0),
                      enabled: _enabled ?? true,
                      onChanged: (t) =>
                          setState(() => _afterHoursStart = t),
                    ),
                    const SizedBox(height: 12),
                    _TimePicker(
                      label: 'Ends at',
                      time: _afterHoursEnd ?? const TimeOfDay(hour: 6, minute: 0),
                      enabled: _enabled ?? true,
                      onChanged: (t) =>
                          setState(() => _afterHoursEnd = t),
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
                            style: PmText.bodySm.copyWith(color: context.pm.inkMuted),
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
  Widget build(BuildContext context) => Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: PmText.subtitle),
              const SizedBox(height: 14),
              child,
            ],
          ),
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
  Widget build(BuildContext context) => InkWell(
        onTap: enabled
            ? () async {
                final picked = await showTimePicker(
                  context: context,
                  initialTime: time,
                  builder: (context, child) => Theme(
                    data: Theme.of(context).copyWith(
                      colorScheme: Theme.of(context)
                          .colorScheme
                          .copyWith(primary: context.pm.actionStrong),
                    ),
                    child: child!,
                  ),
                );
                if (picked != null) onChanged(picked);
              }
            : null,
        borderRadius: BorderRadius.circular(8),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            color: enabled ? context.pm.actionTint : context.pm.border,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Row(
            children: [
              Icon(Icons.access_time,
                  size: 18,
                  color: enabled
                      ? context.pm.actionStrong
                      : context.pm.inkMuted),
              const SizedBox(width: 10),
              Expanded(
                child: Text(label,
                    style: PmText.body.copyWith(
                        color: enabled
                            ? context.pm.actionStrong
                            : context.pm.inkMuted)),
              ),
              Text(
                time.format(context),
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: enabled
                      ? context.pm.actionStrong
                      : context.pm.inkMuted,
                ),
              ),
            ],
          ),
        ),
      );
}
