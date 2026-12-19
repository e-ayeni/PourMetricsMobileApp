import 'permission_editor.dart';
import 'package:flutter/material.dart';
import '../../../core/ui/ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/providers/dio_provider.dart';
import '../../../core/constants/api_constants.dart';
import '../../../core/widgets/error_view.dart';
import '../providers/users_provider.dart';
import '../../../core/widgets/pour_loading_indicator.dart';

const _roles = ['Admin', 'Manager', 'Viewer'];

class UsersScreen extends ConsumerWidget {
  const UsersScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final usersAsync = ref.watch(usersListProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Team'),
        actions: [
          IconButton(
            tooltip: 'Refresh team',
            icon: const Icon(Icons.refresh),
            onPressed: () => ref.invalidate(usersListProvider),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _showInviteDialog(context, ref),
        icon: const Icon(Icons.person_add_outlined),
        label: const Text('Invite staff'),
      ),
      body: usersAsync.when(
        loading: () => Center(child: PourLoadingIndicator()),
        error: (e, _) => ErrorView(
          message:
              'Could not load the team. Check your connection and try again.',
          onRetry: () => ref.invalidate(usersListProvider),
        ),
        data: (users) {
          final list = users.cast<Map<String, dynamic>>();
          final active = list.where((u) => u['isActive'] != false).toList();
          final inactive = list.where((u) => u['isActive'] == false).toList();
          return RefreshIndicator(
            onRefresh: () async => ref.invalidate(usersListProvider),
            child: list.isEmpty
                ? ListView(children: [
                    const SizedBox(height: PmSpace.s8),
                    PmEmptyState(
                      title: 'Just you so far',
                      message:
                          'Invite staff so they can count and receive stock.',
                      icon: Icons.people_outline,
                      actionLabel: 'Invite staff',
                      onAction: () => _showInviteDialog(context, ref),
                    ),
                  ])
                : ListView(
                    padding: const EdgeInsets.fromLTRB(
                        PmSpace.s4, PmSpace.s2, PmSpace.s4, 96),
                    children: [
                      PmSectionHeader('Active · ${active.length}'),
                      PmListGroup(children: [
                        for (final u in active) _UserTile(data: u),
                      ]),
                      if (inactive.isNotEmpty) ...[
                        const SizedBox(height: PmSpace.s4),
                        PmSectionHeader('No access · ${inactive.length}'),
                        PmListGroup(children: [
                          for (final u in inactive) _UserTile(data: u),
                        ]),
                      ],
                    ],
                  ),
          );
        },
      ),
    );
  }

  void _showInviteDialog(BuildContext context, WidgetRef ref) {
    showDialog(
      context: context,
      builder: (_) => _InviteDialog(ref: ref),
    );
  }
}

// ── User tile ─────────────────────────────────────────────────────────────────

class _UserTile extends ConsumerWidget {
  const _UserTile({required this.data});

  final Map<String, dynamic> data;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final id = data['id'] as String? ?? '';
    final firstName =
        data['name'] as String? ?? data['firstName'] as String? ?? '';
    final lastName = data['lastName'] as String? ?? '';
    final email = data['email'] as String? ?? '';
    final role = data['role'] as String? ?? 'Viewer';
    final isActive = data['isActive'] as bool? ?? true;
    final displayName = [
      firstName,
      lastName,
    ].where((s) => s.isNotEmpty).join(' ');
    final initial = displayName.isNotEmpty ? displayName[0].toUpperCase() : '?';

    final c = context.pm;
    return PmListRow(
      leading: CircleAvatar(
        backgroundColor: isActive ? c.surfaceInverse : c.surfaceSunken,
        child: Text(
          initial,
          style:
              PmText.label.copyWith(color: isActive ? c.onInverse : c.inkMuted),
        ),
      ),
      title: displayName.isNotEmpty ? displayName : email,
      subtitle: displayName.isNotEmpty ? email : null,
      trailing: PmStatusChip(
        label: isActive ? role : 'No access',
        tone: isActive
            ? (role == 'Admin' ? PmTone.attention : PmTone.neutral)
            : PmTone.danger,
        icon: isActive ? Icons.badge_outlined : Icons.block,
      ),
      onTap: () => _sheet(context, ref, id, role, isActive,
          displayName.isNotEmpty ? displayName : email),
    );
  }

  Future<void> _sheet(BuildContext context, WidgetRef ref, String id,
      String role, bool isActive, String name) async {
    final admin = ['Admin', 'SuperAdmin'].contains(role);
    final choice = await showModalBottomSheet<String>(
      context: context,
      builder: (sheet) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                  PmSpace.s5, 0, PmSpace.s5, PmSpace.s2),
              child: Text(name, style: PmText.title),
            ),
            if (isActive)
              ListTile(
                leading: const Icon(Icons.badge_outlined),
                title: const Text('Change role'),
                subtitle: Text(role),
                onTap: () => Navigator.pop(sheet, 'role'),
              ),
            if (isActive && !admin)
              ListTile(
                leading: const Icon(Icons.tune),
                title: const Text('Permissions'),
                subtitle: const Text('What this person can do'),
                onTap: () => Navigator.pop(sheet, 'permissions'),
              ),
            if (isActive)
              ListTile(
                leading: Icon(Icons.block_outlined, color: sheet.pm.danger),
                title: Text('Remove access',
                    style: TextStyle(color: sheet.pm.danger)),
                onTap: () => Navigator.pop(sheet, 'deactivate'),
              ),
            const SizedBox(height: PmSpace.s2),
          ],
        ),
      ),
    );
    if (choice == null || !context.mounted) return;
    if (choice == 'role') {
      _RoleDropdown(userId: id, currentRole: role, isActive: isActive)
          ._showRolePicker(context, ref);
      return;
    }
    await _handleAction(context, ref, id, choice, isActive);
  }

  Future<void> _handleAction(
    BuildContext context,
    WidgetRef ref,
    String id,
    String action,
    bool isActive,
  ) async {
    if (action == 'permissions') {
      await showDialog(
        context: context,
        builder: (_) => StaffPermissionEditor(userId: id),
      );
      return;
    }
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          action == 'deactivate' ? 'Remove access?' : 'Give access back?',
        ),
        content: Text(
          action == 'deactivate'
              ? 'They are signed out straight away and cannot sign in again.'
              : 'They can sign in again.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(
              action == 'deactivate' ? 'Remove access' : 'Give access',
              style: TextStyle(
                color: action == 'deactivate'
                    ? context.pm.danger
                    : context.pm.success,
              ),
            ),
          ),
        ],
      ),
    );
    if (confirm != true || !context.mounted) return;
    try {
      await ref.read(dioProvider).delete('${ApiConstants.users}/$id');
      ref.invalidate(usersListProvider);
    } catch (_) {
      if (context.mounted) {
        showPmSnack(
            context, 'That did not work. Check your connection and try again.',
            tone: PmTone.danger);
      }
    }
  }
}

// ── Role dropdown ─────────────────────────────────────────────────────────────

class _RoleDropdown extends ConsumerWidget {
  const _RoleDropdown({
    required this.userId,
    required this.currentRole,
    required this.isActive,
  });

  final String userId;
  final String currentRole;
  final bool isActive;

  Color _roleColor(BuildContext context, String role) => switch (role) {
        'Admin' => context.pm.danger,
        'Manager' => context.pm.actionStrong,
        'Bartender' => context.pm.actionStrong,
        _ => context.pm.inkMuted,
      };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: isActive ? () => _showRolePicker(context, ref) : null,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 44),
        child: Center(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: _roleColor(context, currentRole).withAlpha(20),
              borderRadius: BorderRadius.circular(6),
              border: Border.all(
                  color: _roleColor(context, currentRole).withAlpha(60)),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  currentRole,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: _roleColor(context, currentRole),
                  ),
                ),
                if (isActive) ...[
                  const SizedBox(width: 2),
                  Icon(
                    Icons.arrow_drop_down,
                    size: 16,
                    color: _roleColor(context, currentRole),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _showRolePicker(BuildContext context, WidgetRef ref) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Change role'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: _roles
              .map(
                (r) => ListTile(
                  title: Text(r),
                  selected: r == currentRole,
                  leading: Icon(
                    r == currentRole
                        ? Icons.radio_button_checked
                        : Icons.radio_button_unchecked,
                  ),
                  onTap: () async {
                    final v = r;
                    Navigator.pop(ctx);
                    if (v == currentRole) return;
                    try {
                      await ref.read(dioProvider).put(
                        '${ApiConstants.users}/$userId/role',
                        data: {'role': v},
                      );
                      ref.invalidate(usersListProvider);
                    } catch (_) {
                      if (context.mounted) {
                        showPmSnack(context,
                            'Could not change the role. Check your connection and try again.',
                            tone: PmTone.danger);
                      }
                    }
                  },
                ),
              )
              .toList(),
        ),
      ),
    );
  }
}

// ── Invite dialog ─────────────────────────────────────────────────────────────

class _InviteDialog extends ConsumerStatefulWidget {
  const _InviteDialog({required this.ref});

  final WidgetRef ref;

  @override
  ConsumerState<_InviteDialog> createState() => _InviteDialogState();
}

class _InviteDialogState extends ConsumerState<_InviteDialog> {
  final _emailCtrl = TextEditingController();
  final _nameCtrl = TextEditingController();
  String _selectedRole = 'Viewer';
  bool _sending = false;

  @override
  void dispose() {
    _emailCtrl.dispose();
    _nameCtrl.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final email = _emailCtrl.text.trim();
    if (email.isEmpty ||
        !email.contains('@') ||
        _nameCtrl.text.trim().isEmpty) {
      showPmSnack(context, 'Enter a name and a full email address.');
      return;
    }
    setState(() => _sending = true);
    try {
      await ref.read(dioProvider).post(
        '${ApiConstants.users}/invite',
        data: {
          'email': email,
          'name': _nameCtrl.text.trim(),
          'role': _selectedRole,
        },
      );
      if (!mounted) return;
      ref.invalidate(usersListProvider);
      Navigator.pop(context);
      showPmSnack(context, 'Invite sent to $email', tone: PmTone.success);
    } catch (_) {
      if (!mounted) return;
      showPmSnack(context,
          'Could not send the invite. Check your connection and try again.',
          tone: PmTone.danger);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Invite team member'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            controller: _emailCtrl,
            keyboardType: TextInputType.emailAddress,
            autofocus: true,
            decoration: const InputDecoration(
              labelText: 'Email address',
              prefixIcon: Icon(Icons.email_outlined),
            ),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _nameCtrl,
            decoration: const InputDecoration(labelText: 'Name'),
          ),
          const SizedBox(height: 16),
          Text('Role',
              style: PmText.bodySm.copyWith(color: context.pm.inkMuted)),
          const SizedBox(height: 8),
          DropdownButtonFormField<String>(
            initialValue: _selectedRole,
            decoration: const InputDecoration(),
            items: _roles
                .map((r) => DropdownMenuItem(value: r, child: Text(r)))
                .toList(),
            onChanged: (v) => setState(() => _selectedRole = v!),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        ElevatedButton(
          onPressed: _sending ? null : _send,
          child: _sending
              ? SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: context.pm.onAction,
                  ),
                )
              : const Text('Send invite'),
        ),
      ],
    );
  }
}
