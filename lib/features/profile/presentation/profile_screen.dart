import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/constants/app_text_styles.dart';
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

    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Center(
          child: CircleAvatar(
            radius: 44,
            backgroundColor: AppColors.primaryLight,
            child: Text(
              profile.displayName.isNotEmpty
                  ? profile.displayName[0].toUpperCase()
                  : '?',
              style: const TextStyle(
                  fontSize: 36,
                  color: AppColors.primaryDark,
                  fontWeight: FontWeight.w700),
            ),
          ),
        ),
        const SizedBox(height: 16),
        Center(
          child: Text(profile.displayName, style: AppTextStyles.heading),
        ),
        const SizedBox(height: 4),
        Center(
          child: Chip(
            label: Text(profile.role),
            avatar: const Icon(Icons.badge,
                size: 16, color: AppColors.primaryDark),
          ),
        ),
        const SizedBox(height: 32),

        _InfoTile(
            icon: Icons.email_outlined, label: 'Email', value: profile.email),
        _InfoTile(
            icon: Icons.person_outlined, label: 'Role', value: profile.role),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: () => showDetailsDialog(
              context,
              title: 'Account details',
              details: [
                ('Email', profile.email),
                ('Role', profile.role),
                ('User ID', profile.id),
              ],
            ),
            icon: const Icon(Icons.info_outline, size: 18),
            label: const Text('Account details'),
          ),
        ),

        // ── Admin tools ───────────────────────────────────────────────────
        if (isAdmin) ...[
          const SizedBox(height: 28),
          Text('Administration', style: AppTextStyles.title),
          const SizedBox(height: 12),
          _AdminTile(
            icon: Icons.sensors,
            label: 'Smart Coasters',
            subtitle: 'Device health & battery',
            onTap: () => context.push('/devices'),
          ),
          _AdminTile(
            icon: Icons.people_outline,
            label: 'Team',
            subtitle: 'Invite & manage users',
            onTap: () => context.push('/users'),
          ),
          _AdminTile(
            icon: Icons.notifications_none_outlined,
            label: 'Alert Settings',
            subtitle: 'Thresholds & after-hours window',
            onTap: () => context.push('/alerts/config'),
          ),
        ],

        const SizedBox(height: 32),
        const Divider(),
        const SizedBox(height: 16),

        OutlinedButton.icon(
          icon: const Icon(Icons.logout, color: AppColors.error),
          label: const Text('Sign Out',
              style: TextStyle(color: AppColors.error)),
          style: OutlinedButton.styleFrom(
            side: const BorderSide(color: AppColors.error),
            minimumSize: const Size(double.infinity, 52),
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
        title: const Text('Sign Out'),
        content: const Text('Are you sure you want to sign out?'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel')),
          TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Sign Out',
                  style: TextStyle(color: AppColors.error))),
        ],
      ),
    );
    if (confirmed == true) {
      await ref.read(authProvider.notifier).logout();
    }
  }
}

class _InfoTile extends StatelessWidget {
  const _InfoTile({
    required this.icon,
    required this.label,
    required this.value,
  });

  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.surfaceMuted,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        children: [
          Icon(icon, color: AppColors.primaryDark, size: 20),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: AppTextStyles.label),
                Text(value, style: AppTextStyles.body),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _AdminTile extends StatelessWidget {
  const _AdminTile({
    required this.icon,
    required this.label,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Card(
        margin: const EdgeInsets.only(bottom: 8),
        child: ListTile(
          leading: CircleAvatar(
            backgroundColor: AppColors.primaryLight,
            child: Icon(icon, color: AppColors.primaryDark, size: 20),
          ),
          title: Text(label, style: AppTextStyles.body),
          subtitle: Text(subtitle, style: AppTextStyles.caption),
          trailing: const Icon(Icons.chevron_right, color: AppColors.textMuted),
          onTap: onTap,
        ),
      );
}
