import 'package:flutter/material.dart';
import '../../../core/providers/theme_mode_provider.dart';
import '../../../core/ui/ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../core/widgets/error_view.dart';
import '../../../core/widgets/ux_helpers.dart';
import '../../../core/models/user_profile.dart';
import '../../auth/providers/auth_provider.dart';
import '../providers/profile_provider.dart';
import '../../../core/widgets/pour_loading_indicator.dart';

class ProfileScreen extends ConsumerWidget {
  const ProfileScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profileAsync = ref.watch(profileProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('Profile')),
      body: profileAsync.when(
        loading: () => Center(child: PourLoadingIndicator()),
        error: (e, _) => ErrorView(
          message: 'Failed to load profile',
          onRetry: () => ref.invalidate(profileProvider),
        ),
        data: (profile) => _ProfileBody(profile: profile),
      ),
    );
  }
}

class _ProfileBody extends ConsumerWidget {
  const _ProfileBody({required this.profile});

  final UserProfile profile;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isAdmin = ref.watch(authProvider).valueOrNull?.role == 'Admin';

    final c = context.pm;
    final mode = ref.watch(themeModeProvider);
    return ListView(
      padding: const EdgeInsets.fromLTRB(
          PmSpace.s4, PmSpace.s2, PmSpace.s4, PmSpace.s8),
      children: [
        Row(children: [
          CircleAvatar(
            radius: 28,
            backgroundColor: c.surfaceInverse,
            child: Text(
              profile.displayName.isNotEmpty
                  ? profile.displayName[0].toUpperCase()
                  : '?',
              style: PmText.title.copyWith(color: c.onInverse),
            ),
          ),
          const SizedBox(width: PmSpace.s3),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(profile.displayName, style: PmText.headline),
                const SizedBox(height: PmSpace.s1),
                PmStatusChip(
                  label: profile.role,
                  icon: Icons.badge_outlined,
                ),
              ],
            ),
          ),
        ]),
        const SizedBox(height: PmSpace.s6),
        const PmSectionHeader('Account'),
        PmListGroup(children: [
          PmListRow(
            leading: Icon(Icons.email_outlined, color: c.inkMuted),
            title: profile.email,
            subtitle: 'Email',
          ),
          PmListRow(
            leading: Icon(Icons.info_outline, color: c.inkMuted),
            title: 'Account details',
            onTap: () => showDetailsDialog(
              context,
              title: 'Account details',
              details: [
                ('Email', profile.email),
                ('Role', profile.role),
                ('User ID', profile.id),
              ],
            ),
          ),
        ]),
        const SizedBox(height: PmSpace.s4),
        const PmSectionHeader('Appearance'),
        SegmentedButton<ThemeMode>(
          showSelectedIcon: false,
          segments: const [
            ButtonSegment(
                value: ThemeMode.system,
                icon: Icon(Icons.phone_iphone),
                label: Text('Follow phone')),
            ButtonSegment(
                value: ThemeMode.light,
                icon: Icon(Icons.light_mode_outlined),
                label: Text('Light')),
            ButtonSegment(
                value: ThemeMode.dark,
                icon: Icon(Icons.dark_mode_outlined),
                label: Text('Dark')),
          ],
          selected: {mode},
          onSelectionChanged: (v) =>
              ref.read(themeModeProvider.notifier).set(v.first),
        ),
        if (isAdmin) ...[
          const SizedBox(height: PmSpace.s4),
          const PmSectionHeader('Administration'),
          PmListGroup(children: [
            PmListRow(
              leading: Icon(Icons.sensors, color: c.inkMuted),
              title: 'Devices',
              subtitle: 'Scales and coasters, battery and signal',
              onTap: () => context.push('/devices'),
            ),
            PmListRow(
              leading: Icon(Icons.people_outline, color: c.inkMuted),
              title: 'Team',
              subtitle: 'Invite and manage staff',
              onTap: () => context.push('/users'),
            ),
            PmListRow(
              leading: Icon(Icons.notifications_none_outlined,
                  color: c.inkMuted),
              title: 'Alert settings',
              subtitle: 'Thresholds and after-hours window',
              onTap: () => context.push('/alerts/config'),
            ),
          ]),
        ],
        const SizedBox(height: PmSpace.s8),
        OutlinedButton.icon(
          icon: Icon(Icons.logout, color: c.danger),
          label: Text('Sign out', style: TextStyle(color: c.danger)),
          style: OutlinedButton.styleFrom(
            side: BorderSide(color: c.danger),
            minimumSize: const Size.fromHeight(PmSize.control),
          ),
          onPressed: () => _confirmLogout(context, ref),
        ),
      ],
    );
  }

  Future<void> _confirmLogout(BuildContext context, WidgetRef ref) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Sign out?'),
        content: const Text('Are you sure you want to sign out?'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel')),
          TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text('Sign out',
                  style: TextStyle(color: context.pm.danger))),
        ],
      ),
    );
    if (confirmed == true) {
      await ref.read(authProvider.notifier).logout();
    }
  }
}
