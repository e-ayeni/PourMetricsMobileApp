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
            icon: const Icon(Icons.refresh),
            onPressed: () => ref.invalidate(usersListProvider),
          ),
          IconButton(
            icon: const Icon(Icons.person_add_outlined),
            tooltip: 'Invite user',
            onPressed: () => _showInviteDialog(context, ref),
          ),
        ],
      ),
      body: usersAsync.when(
        loading: () => Center(child: PourLoadingIndicator()),
        error: (e, _) => ErrorView(
          message: 'Failed to load team',
          onRetry: () => ref.invalidate(usersListProvider),
        ),
        data: (users) => RefreshIndicator(
          onRefresh: () async => ref.invalidate(usersListProvider),
          child: users.isEmpty
              ? Center(
                  child: Text('No users found', style: PmText.bodySm.copyWith(color: context.pm.inkMuted)),
                )
              : ListView.builder(
                  padding: const EdgeInsets.all(12),
                  itemCount: users.length,
                  itemBuilder: (_, i) =>
                      _UserTile(data: users[i] as Map<String, dynamic>),
                ),
        ),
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

    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(
          children: [
            CircleAvatar(
              backgroundColor: isActive
                  ? context.pm.actionTint
                  : context.pm.border,
              child: Text(
                initial,
                style: TextStyle(
                  color: isActive ? context.pm.actionStrong : context.pm.inkMuted,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(
                        displayName.isNotEmpty ? displayName : email,
                        style: PmText.body,
                      ),
                      if (!isActive) ...[
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: context.pm.danger.withAlpha(20),
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Text(
                            'Inactive',
                            style: PmText.overline.copyWith(
                              color: context.pm.danger,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  Text(email, style: PmText.bodySm.copyWith(color: context.pm.inkMuted)),
                ],
              ),
            ),
            // Role dropdown
            _RoleDropdown(userId: id, currentRole: role, isActive: isActive),
            // Deactivate / reactivate menu
            PopupMenuButton<String>(
              icon: Icon(
                Icons.more_vert,
                color: context.pm.inkMuted,
                size: 20,
              ),
              onSelected: (action) =>
                  _handleAction(context, ref, id, action, isActive),
              itemBuilder: (_) => [
                if (isActive && !['Admin', 'SuperAdmin'].contains(role))
                  const PopupMenuItem(
                    value: 'permissions',
                    child: Text('Permissions'),
                  ),
                if (isActive)
                  PopupMenuItem(
                    value: isActive ? 'deactivate' : 'reactivate',
                    child: Row(
                      children: [
                        Icon(
                          isActive
                              ? Icons.block_outlined
                              : Icons.check_circle_outline,
                          color: isActive ? context.pm.danger : context.pm.success,
                          size: 18,
                        ),
                        const SizedBox(width: 8),
                        Text(isActive ? 'Deactivate' : 'Reactivate'),
                      ],
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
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
          action == 'deactivate' ? 'Deactivate user?' : 'Reactivate user?',
        ),
        content: Text(
          action == 'deactivate'
              ? 'This user will lose access immediately.'
              : 'This user will regain access.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(
              action == 'deactivate' ? 'Deactivate' : 'Reactivate',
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
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Action failed'),
            backgroundColor: context.pm.danger,
          ),
        );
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
              border: Border.all(color: _roleColor(context, currentRole).withAlpha(60)),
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
        title: const Text('Change Role'),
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
                      await ref
                          .read(dioProvider)
                          .put(
                            '${ApiConstants.users}/$userId/role',
                            data: {'role': v},
                          );
                      ref.invalidate(usersListProvider);
                    } catch (_) {
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text('Failed to update role'),
                            backgroundColor: context.pm.danger,
                          ),
                        );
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
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Enter a name and valid email')),
      );
      return;
    }
    setState(() => _sending = true);
    try {
      await ref
          .read(dioProvider)
          .post(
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
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Invite sent to $email'),
          backgroundColor: context.pm.success,
        ),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Failed to send invite'),
          backgroundColor: context.pm.danger,
        ),
      );
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Invite Team Member'),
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
          Text('Role', style: PmText.bodySm.copyWith(color: context.pm.inkMuted)),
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
