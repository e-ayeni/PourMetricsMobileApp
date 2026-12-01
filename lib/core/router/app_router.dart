import '../../features/auth/providers/permissions_provider.dart';
import '../../features/catalogue/presentation/catalogue_screen.dart';
import '../../features/receiving/presentation/receive_stock_screen.dart';
import '../../features/receiving/presentation/receiving_permissions_screen.dart';
import 'package:flutter/foundation.dart';
import '../../features/scales/bluetooth_scale_screen.dart';
import '../../features/stocktaking/providers/monitoring_provider.dart';
import '../../features/stocktaking/presentation/shifts_screen.dart';
import '../../features/stocktaking/presentation/shift_detail_screen.dart';
import '../../features/stocktaking/presentation/stock_setup_screen.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../features/auth/domain/auth_state.dart';
import '../../features/auth/presentation/login_screen.dart';
import '../../features/auth/providers/auth_provider.dart';
import '../../features/dashboard/presentation/dashboard_screen.dart';
import '../../features/pours/presentation/pours_screen.dart';
import '../../features/alerts/presentation/alerts_screen.dart';
import '../../features/alerts/presentation/alert_config_screen.dart';
import '../../features/devices/presentation/devices_screen.dart';
import '../../features/devices/presentation/device_setup_screen.dart';
import '../../features/devices/presentation/claim_coaster_screen.dart';
import '../../features/inventory/presentation/inventory_screen.dart';
import '../../features/inventory/presentation/add_product_screen.dart';
import '../../features/inventory/presentation/register_bottle_screen.dart';
import '../../features/inventory/presentation/bottle_detail_screen.dart';
import '../../features/inventory/presentation/product_detail_screen.dart';
import '../../features/profile/presentation/profile_screen.dart';
import '../../features/users/presentation/users_screen.dart';
import '../widgets/main_shell.dart';

final routerProvider = Provider<GoRouter>((ref) {
  final refresh = ValueNotifier<int>(0);
  ref.listen(authProvider, (_, __) => refresh.value++);
  ref.listen(monitoringAccessProvider, (_, __) => refresh.value++);
  ref.listen(staffAccessProvider, (_, __) => refresh.value++);
  ref.onDispose(refresh.dispose);

  final router = GoRouter(
    initialLocation: '/shifts',
    refreshListenable: refresh,
    redirect: (context, state) {
      final authAsync = ref.read(authProvider);
      final auth = authAsync.valueOrNull;
      final isAuthenticated = auth?.status == AuthStatus.authenticated;
      final isGoingToLogin = state.matchedLocation == '/login';

      if (authAsync.isLoading) return null;

      if (!isAuthenticated && !isGoingToLogin) return '/login';
      if (isAuthenticated && isGoingToLogin) return '/shifts';
      final required = permissionForMobilePath(state.matchedLocation);
      if (isAuthenticated &&
          !['Admin', 'SuperAdmin'].contains(auth?.role) &&
          required != null) {
        final permissions = ref.read(staffAccessProvider);
        if (!permissions.isLoading) {
          final granted = permissions.valueOrNull;
          final allowed =
              granted?.allows(required) == true ||
              (required == 'counts.view' &&
                  [
                    'counts.perform',
                    'counts.approve',
                    'counts.override',
                  ].any((p) => granted?.allows(p) == true)) ||
              (required == 'stock.move' &&
                  granted?.allows('venues.manage') == true);
          if (!allowed) return '/profile';
        }
      }
      final access = ref.read(monitoringAccessProvider).valueOrNull;
      if (isAuthenticated &&
          requiresContinuous(state.matchedLocation) &&
          access?.continuous != true) {
        return '/shifts';
      }
      return null;
    },
    routes: [
      GoRoute(
        path: '/inventory/catalogue',
        builder: (context, state) => const CatalogueScreen(),
      ),
      GoRoute(path: '/login', builder: (context, state) => const LoginScreen()),
      ShellRoute(
        builder: (context, state, child) => MainShell(child: child),
        routes: [
          GoRoute(
            path: '/shifts',
            builder: (context, state) => const ShiftsScreen(),
          ),
          GoRoute(
            path: '/dashboard',
            builder: (context, state) => const DashboardScreen(),
          ),
          GoRoute(
            path: '/inventory',
            builder: (context, state) => const InventoryScreen(),
          ),
          GoRoute(
            path: '/devices',
            builder: (context, state) => const DevicesScreen(),
          ),
          GoRoute(
            path: '/profile',
            builder: (context, state) => const ProfileScreen(),
          ),
        ],
      ),
      GoRoute(
        path: '/shifts/:id',
        builder: (context, state) =>
            ShiftDetailScreen(shiftId: state.pathParameters['id']!),
      ),
      GoRoute(
        path: '/inventory/receive-stock',
        builder: (context, state) => const ReceiveStockScreen(),
      ),
      GoRoute(
        path: '/inventory/receiving-permissions',
        builder: (context, state) => const ReceivingPermissionsScreen(),
      ),
      GoRoute(
        path: '/inventory/stock-setup',
        builder: (context, state) => const StockSetupScreen(),
      ),
      GoRoute(
        path: '/inventory/stock-areas',
        builder: (context, state) => const StockSetupScreen(),
      ),
      GoRoute(
        path: '/inventory/empty-bottle-weight',
        builder: (context, state) => const StockSetupScreen(emptyWeight: true),
      ),
      GoRoute(path: '/pours', builder: (context, state) => const PoursScreen()),
      GoRoute(
        path: '/alerts',
        builder: (context, state) => const AlertsScreen(),
      ),
      GoRoute(
        path: '/alerts/config',
        builder: (context, state) => const AlertConfigScreen(),
      ),
      GoRoute(
        path: '/devices/bluetooth-scale',
        builder: (context, state) => const BluetoothScaleScreen(),
      ),
      GoRoute(
        path: '/devices/claim',
        builder: (context, state) => const ClaimCoasterScreen(),
      ),
      GoRoute(
        path: '/devices/setup',
        builder: (context, state) => const DeviceSetupScreen(),
      ),
      GoRoute(path: '/users', builder: (context, state) => const UsersScreen()),
      GoRoute(
        path: '/inventory/add-product',
        builder: (context, state) {
          final query = state.uri.queryParameters;
          return AddProductScreen(
            catalogueProductId: query['catalogueId'],
            prefillBarcode: query['barcode'],
            initialMode: query['mode'],
            preselectedDeviceId: query['deviceId'],
            preselectedDeviceName: query['deviceName'],
            preselectedVenueId: query['venueId'],
            preselectedVenueName: query['venueName'],
          );
        },
      ),
      GoRoute(
        path: '/inventory/bottle/:id',
        builder: (context, state) =>
            BottleDetailScreen(bottleId: state.pathParameters['id']!),
      ),
      GoRoute(
        path: '/inventory/product/:id',
        builder: (context, state) =>
            ProductDetailScreen(productId: state.pathParameters['id']!),
      ),
      GoRoute(
        path: '/inventory/register-bottle',
        builder: (context, state) {
          final query = state.uri.queryParameters;
          return RegisterBottleScreen(
            prefillProductId: query['productId'],
            prefillProductName: query['productName'],
            prefillRfidTag: query['rfidTag'],
            prefillVenueId: query['venueId'],
            prefillVenueName: query['venueName'],
            prefillDeviceId: query['deviceId'],
            prefillDeviceName: query['deviceName'],
          );
        },
      ),
    ],
  );
  ref.onDispose(router.dispose);
  return router;
});
