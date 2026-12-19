import 'package:flutter/material.dart';
import '../../../core/ui/ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/widgets/ux_helpers.dart';
import '../../stocktaking/providers/monitoring_provider.dart';
import '../data/receiving_repository.dart';

const _permissionsHelpPoints = [
  'Receiving access applies only to the selected venue.',
  'Business admins can always receive stock and manage permissions.',
  'A delegated Manager can grant staff receiving access, while only business admins can delegate permission management.',
];

class ReceivingPermissionsScreen extends ConsumerStatefulWidget {
  const ReceivingPermissionsScreen({super.key});
  @override
  ConsumerState<ReceivingPermissionsScreen> createState() =>
      _ReceivingPermissionsState();
}

class _ReceivingPermissionsState
    extends ConsumerState<ReceivingPermissionsScreen> {
  List<Map<String, dynamic>> _users = [];
  String? _venue, _venueName, _error;
  bool _loading = true, _busy = false, _delegate = false, _allowed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final monitoring = await ref.read(monitoringAccessProvider.future);
      final venue = monitoring?.venueId;
      if (venue == null) throw StateError('Select a venue in Shifts first.');
      final repo = ref.read(receivingRepositoryProvider);
      final access = await repo.access(venue);
      final users = access['canManagePermissions'] == true
          ? await repo.users(venue)
          : <Map<String, dynamic>>[];
      if (!mounted) return;
      setState(() {
        _venue = venue;
        _venueName = monitoring!.venues
            .where((v) => v['id'] == venue)
            .firstOrNull?['name'] as String?;
        _delegate = access['canDelegateManagement'] == true;
        _allowed = access['canManagePermissions'] == true;
        _users = users;
        _error = null;
      });
    } catch (e) {
      if (mounted) {
        setState(
          () => _error =
              e is StateError ? e.message.toString() : receivingError(e),
        );
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _save(
    Map<String, dynamic> user, {
    bool? receive,
    bool? manage,
  }) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(receivingRepositoryProvider).permission(
            _venue!,
            user['userId'] as String,
            receive ?? user['canReceive'] == true,
            manage ?? user['canManagePermissions'] == true,
          );
      await _load();
      ref.invalidate(receivingAccessProvider);
    } catch (e) {
      if (mounted) setState(() => _error = receivingError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          title: const Text('Receiving access'),
          actions: [
            const HelpIconButton(
              title: 'Receiving access help',
              points: _permissionsHelpPoints,
            ),
            IconButton(
              tooltip: 'Refresh',
              onPressed: _busy ? null : _load,
              icon: const Icon(Icons.refresh),
            ),
          ],
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  if (_venueName != null) ...[
                    PmSectionHeader(_venueName!),
                  ],
                  if (_error != null) InlineErrorBanner(message: _error!),
                  if (!_allowed)
                    const NoticeBanner(
                      message:
                          'You do not have permission to manage receiving access at this venue.',
                    ),
                  if (_busy) const LinearProgressIndicator(),
                  ..._users.map((u) {
                    final admin = u['role'] == 'Admin';
                    final manager = u['canManagePermissions'] == true;
                    final editable =
                        !_busy && !admin && (_delegate || !manager);
                    return Padding(
                      padding: const EdgeInsets.only(bottom: PmSpace.s3),
                      child: PmCard(
                        padding: EdgeInsets.zero,
                        child: Column(
                          children: [
                            PmListRow(
                              title: '${u['name']}',
                              subtitle: u['email'] as String,
                              trailing: PmStatusChip(
                                label: '${u['role']}',
                                icon: Icons.badge_outlined,
                              ),
                            ),
                            const Divider(height: 1),
                            SwitchListTile(
                              title: const Text('Receive stock'),
                              value: u['canReceive'] == true,
                              onChanged: editable && !manager
                                  ? (v) => _save(u, receive: v)
                                  : null,
                            ),
                            if (admin || u['role'] == 'Manager')
                              SwitchListTile(
                                title: const Text('Manage receiving access'),
                                subtitle:
                                    const Text('Includes receiving stock'),
                                value: manager,
                                onChanged: !_busy && _delegate && !admin
                                    ? (v) => _save(u, manage: v)
                                    : null,
                              ),
                          ],
                        ),
                      ),
                    );
                  }),
                ],
              ),
      );
}
