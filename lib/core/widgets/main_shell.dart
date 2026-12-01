import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../features/stocktaking/providers/monitoring_provider.dart';
import '../../features/auth/providers/permissions_provider.dart';
import '../../features/stocktaking/data/offline_count_sync.dart';

class MainShell extends ConsumerStatefulWidget {
  const MainShell({super.key, required this.child});
  final Widget child;
  @override
  ConsumerState<MainShell> createState() => _MainShellState();
}

class _MainShellState extends ConsumerState<MainShell>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) ref.invalidate(staffAccessProvider);
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(offlineCountSyncProvider.notifier);
    final access = ref.watch(monitoringAccessProvider).valueOrNull;
    final tabs = [
      if ([
        'counts.view',
        'counts.perform',
        'counts.approve',
        'counts.override',
      ].any(ref.can))
        (path: '/shifts', label: 'Shifts', icon: Icons.fact_check_outlined),
      if (access?.continuous == true && ref.can('live.view'))
        (path: '/dashboard', label: 'Live', icon: Icons.monitor_heart_outlined),
      (path: '/inventory', label: 'Stock', icon: Icons.inventory_2_rounded),
      (path: '/devices', label: 'Devices', icon: Icons.sensors_rounded),
      (path: '/profile', label: 'Profile', icon: Icons.person_rounded),
    ];
    final path = GoRouterState.of(context).matchedLocation;
    final index = tabs.indexWhere((t) => path.startsWith(t.path));
    return Scaffold(
      body: widget.child,
      bottomNavigationBar: NavigationBar(
        selectedIndex: index < 0 ? 0 : index,
        onDestinationSelected: (i) => context.go(tabs[i].path),
        destinations: tabs
            .map(
              (t) => NavigationDestination(icon: Icon(t.icon), label: t.label),
            )
            .toList(),
      ),
    );
  }
}
