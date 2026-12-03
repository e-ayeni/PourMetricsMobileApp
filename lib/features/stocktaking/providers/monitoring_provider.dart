import '../data/offline_count_sync.dart';
import '../../../core/providers/venue_scope_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../auth/providers/auth_provider.dart';
import '../../auth/domain/auth_state.dart';

class MonitoringAccess {
  const MonitoringAccess({
    required this.plan,
    required this.venueId,
    required this.continuous,
    required this.shift,
    required this.venues,
    this.qrTracking = false,
  });
  final String plan;
  final String? venueId;
  final bool continuous, shift, qrTracking;
  final List<Map<String, dynamic>> venues;
  factory MonitoringAccess.fromJson(Map<String, dynamic> json) =>
      MonitoringAccess(
        plan: json['plan'] as String? ?? 'Unknown',
        venueId: json['venueId'] as String?,
        continuous: json['continuousMonitoring'] == true,
        shift: json['shiftStocktaking'] == true,
        qrTracking: json['qrTracking'] == true,
        venues: (json['venues'] as List? ?? [])
            .map((v) => Map<String, dynamic>.from(v as Map))
            .toList(),
      );
}

final selectedVenueProvider = StateProvider<String?>((ref) {
  ref.watch(authProvider);
  return null;
});
final monitoringAccessProvider = FutureProvider<MonitoringAccess?>((ref) async {
  final auth = ref.watch(authProvider).valueOrNull;
  if (auth?.status != AuthStatus.authenticated) {
    ref.read(venueScopeProvider).venueId = null;
    return null;
  }
  final venue = ref.watch(selectedVenueProvider);
  final result = await ref.watch(offlineCountSyncProvider.notifier).cachedGet(
    '/organisation/subscription',
    query: {if (venue != null) 'venueId': venue},
  );
  final access = MonitoringAccess.fromJson(
    Map<String, dynamic>.from(result as Map),
  );
  ref.read(venueScopeProvider).venueId = access.venueId;
  return access;
});
bool requiresContinuous(String path) => [
      '/dashboard',
      '/pours',
      '/alerts',
    ].any((p) => path == p || path.startsWith('$p/'));
