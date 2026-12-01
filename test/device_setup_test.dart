import 'package:pour_metrics_mobile_app/features/auth/providers/permissions_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:pour_metrics_mobile_app/features/auth/providers/auth_provider.dart';
import 'package:pour_metrics_mobile_app/features/auth/domain/auth_state.dart';
import 'package:pour_metrics_mobile_app/features/devices/providers/devices_provider.dart';
import 'package:pour_metrics_mobile_app/features/devices/presentation/devices_screen.dart';

class Admin extends AuthNotifier {
  @override
  Future<AuthState> build() async =>
      const AuthState(status: AuthStatus.authenticated, role: 'Admin');
}

class Viewer extends AuthNotifier {
  @override
  Future<AuthState> build() async =>
      const AuthState(status: AuthStatus.authenticated, role: 'Viewer');
}

class PlatformAdmin extends AuthNotifier {
 @override Future<AuthState> build() async => const AuthState(status: AuthStatus.authenticated, role:'SuperAdmin');
}
void main() {
 testWidgets('Platform administrator sees labelled device setup', (tester) async {
  await tester.pumpWidget(ProviderScope(overrides:[authProvider.overrideWith(PlatformAdmin.new),devicesListProvider.overrideWith((_) async => [])],child:const MaterialApp(home:DevicesScreen())));
  await tester.pumpAndSettle();
  expect(find.text('Add device'), findsOneWidget);
 });
 testWidgets('Delegated staff can manage devices without becoming admin', (tester) async {
  await tester.pumpWidget(ProviderScope(overrides:[authProvider.overrideWith(Viewer.new),staffAccessProvider.overrideWith((_) async => const StaffAccess({'devices.manage'})),devicesListProvider.overrideWith((_) async => [])],child:const MaterialApp(home:DevicesScreen())));
  await tester.pumpAndSettle();
  expect(find.text('Add device'), findsOneWidget);
 });
  for (final choice in ['Bluetooth scale', 'PourMetrics coaster']) {
    testWidgets('Add device routes $choice to its own setup', (tester) async {
      final router = GoRouter(
        routes: [
          GoRoute(path: '/', builder: (_, __) => const DevicesScreen()),
          GoRoute(
            path: '/devices/bluetooth-scale',
            builder: (_, __) => const Scaffold(body: Text('Scale setup')),
          ),
          GoRoute(
            path: '/devices/claim',
            builder: (_, __) => const Scaffold(body: Text('Coaster QR setup')),
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authProvider.overrideWith(Admin.new),
            devicesListProvider.overrideWith((_) async => []),
          ],
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add device'));
      await tester.pumpAndSettle();
      expect(find.text('Bluetooth scale'), findsOneWidget);
      expect(find.text('PourMetrics coaster'), findsOneWidget);
      await tester.tap(find.text(choice));
      await tester.pumpAndSettle();
      expect(
        find.text(
          choice == 'Bluetooth scale' ? 'Scale setup' : 'Coaster QR setup',
        ),
        findsOneWidget,
      );
    });
  }
  testWidgets('Viewer cannot add devices', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authProvider.overrideWith(Viewer.new),
          devicesListProvider.overrideWith((_) async => []),
        ],
        child: const MaterialApp(home: DevicesScreen()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Add device'), findsNothing);
  });
}
