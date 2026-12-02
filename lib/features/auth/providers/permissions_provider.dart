import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../domain/auth_state.dart';
import 'auth_provider.dart';
import '../../stocktaking/data/offline_count_sync.dart';

class StaffAccess {
  const StaffAccess(this.permissions, {this.admin = false});
  final Set<String> permissions;
  final bool admin;
  bool allows(String permission) => admin || permissions.contains(permission);
}

final staffAccessProvider = FutureProvider<StaffAccess>((ref) async {
  final auth = ref.watch(authProvider).valueOrNull;
  if (auth?.status != AuthStatus.authenticated) return const StaffAccess({});
  if (['Admin', 'SuperAdmin'].contains(auth?.role))
    return const StaffAccess({}, admin: true);
  final result = await ref
      .watch(offlineCountSyncProvider.notifier)
      .cachedGet('/users/me/permissions');
  return StaffAccess(
    Set<String>.from((result as Map)['permissions'] as List? ?? []),
  );
});

extension StaffPermissions on WidgetRef {
  bool readCan(String permission) {
    final role = read(authProvider).valueOrNull?.role;
    return ['Admin', 'SuperAdmin'].contains(role) ||
        read(staffAccessProvider).valueOrNull?.allows(permission) == true;
  }

  bool can(String permission) {
    final role = watch(authProvider).valueOrNull?.role;
    if (['Admin', 'SuperAdmin'].contains(role)) return true;
    return watch(staffAccessProvider).valueOrNull?.allows(permission) == true;
  }
}

String? permissionForMobilePath(String path) {
  if (path == '/devices/bluetooth-scale' ||
      path == '/devices/claim' ||
      path == '/devices/setup')
    return 'devices.manage';
  if (path == '/inventory/rfid-tags') return 'labels.manage';
  if (path == '/inventory/empty-bottle-weight') return 'tare.measure';
  if (path == '/inventory/stock-areas' || path == '/inventory/stock-setup')
    return 'stock.move';
  if (path == '/inventory/add-product') return 'inventory.configure';
  if (path == '/shifts' || path.startsWith('/shifts/')) return 'counts.view';
  if (path == '/inventory/receive-stock' ||
      path == '/inventory/register-bottle')
    return 'stock.receive';
  if (path.startsWith('/dashboard') || path.startsWith('/pours'))
    return 'live.view';
  if (path.startsWith('/alerts')) return 'alerts.view';
  return null;
}
