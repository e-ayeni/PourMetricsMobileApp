import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pour_metrics_mobile_app/features/auth/domain/auth_state.dart';
import 'package:pour_metrics_mobile_app/features/auth/providers/auth_provider.dart';
import 'package:pour_metrics_mobile_app/features/inventory/presentation/inventory_screen.dart';
import 'package:pour_metrics_mobile_app/features/inventory/providers/inventory_provider.dart';
import 'package:pour_metrics_mobile_app/features/receiving/data/receiving_repository.dart';
import 'package:pour_metrics_mobile_app/features/scales/bluetooth_scale_screen.dart';
import 'package:pour_metrics_mobile_app/features/scales/bottle_tare_panel.dart';
import 'package:pour_metrics_mobile_app/features/scales/lefu_scale_controller.dart';
import 'package:pour_metrics_mobile_app/features/stocktaking/data/offline_count_sync.dart';
import 'package:pour_metrics_mobile_app/features/stocktaking/data/stocktake_repository.dart';
import 'package:pour_metrics_mobile_app/features/stocktaking/presentation/shift_detail_screen.dart';
import 'package:pour_metrics_mobile_app/features/stocktaking/providers/monitoring_provider.dart';
import 'package:dio/dio.dart';
import 'bluetooth_scale_test.dart' show TestScale;
import 'helpers/count_support.dart';

class _AdminAuth extends AuthNotifier {
  @override
  Future<AuthState> build() async =>
      const AuthState(status: AuthStatus.authenticated, role: 'Admin');
}

class _FakeProductsNotifier extends ProductsNotifier {
  @override
  Future<List<dynamic>> build() async => const [
    {
      'id': 'p1',
      'name': 'Jameson 700ml',
      'category': 'Whisky',
      'bottleVolumeMl': 700,
      'standardPourMl': 25,
      'sellingPricePerShot': 2500,
      'currency': 'NGN',
      'emptyWeightG': 480,
      'fullWeightG': 1138,
    },
  ];
}

class _FakeBottlesNotifier extends BottlesNotifier {
  @override
  Future<List<dynamic>> build() async => const [];
}

class _TradingShiftRepo extends StocktakeRepository {
  _TradingShiftRepo() : super(Dio());
  @override
  Future<Map<String, dynamic>> detail(String id) async => {
    'shift': {
      'id': id,
      'venueId': 'venue-1',
      'locationId': 'loc-1',
      'name': 'Evening shift',
      'status': 'Trading',
      'qrTrackingEnabled': false,
    },
    'sessions': [],
    'adjustments': [],
    'audit': [],
    'simulatorAvailable': false,
  };
  @override
  Future<List<Map<String, dynamic>>> products() async => [
    {'id': 'p1', 'name': 'Jameson 700ml', 'bottleVolumeMl': 700},
  ];
  @override
  Future<List<Map<String, dynamic>>> bottles(String venue) async => [];
  @override
  Future<List<Map<String, dynamic>>> devices(String venue) async => [];
}

class _EmptyHistoryRepo extends StocktakeRepository {
  _EmptyHistoryRepo() : super(Dio());
  @override
  Future<List<Map<String, dynamic>>> tareHistory(String bottleId) async => [];
}

void main() {
  testWidgets(
    'Connect scale hides naming fields until connected and opens help on demand',
    (tester) async {
      final scale = TestScale()..disconnect();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authProvider.overrideWith(_AdminAuth.new),
            lefuScaleProvider.overrideWith((_) => scale),
            monitoringAccessProvider.overrideWith(
              (_) async => const MonitoringAccess(
                plan: 'Shift',
                venueId: 'venue-1',
                shift: true,
                continuous: false,
                venues: [
                  {'id': 'venue-1', 'name': 'Main Venue'},
                ],
              ),
            ),
          ],
          child: const MaterialApp(home: BluetoothScaleScreen()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Connect scale'), findsOneWidget);
      expect(find.text('Find Bluetooth scale'), findsOneWidget);
      expect(find.text('Scale name'), findsNothing);
      expect(find.text('Use for bottle counts'), findsNothing);

      await tester.tap(find.byTooltip('Scale help'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Turn on Bluetooth and wake the scale'),
        findsOneWidget,
      );
      await tester.tap(find.text('Got it'));
      await tester.pumpAndSettle();
    },
  );

  testWidgets(
    'Empty bottle weight screen uses plain language and shows fields only when relevant',
    (tester) async {
      final scale = TestScale();
      scale.emit(0, DateTime.now());
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            lefuScaleProvider.overrideWith((_) => scale),
            stocktakeRepositoryProvider.overrideWithValue(_EmptyHistoryRepo()),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: BottleTarePanel(
                  bottles: const [
                    {
                      'id': 'b1',
                      'rfidTag': 'PM-1',
                      'productName': 'Whisky',
                      'tareWeightG': 400,
                    },
                  ],
                  bottleId: 'b1',
                  onSelected: (_) {},
                  onSaved: () async {},
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.textContaining('tare'), findsNothing);
      expect(find.textContaining('Tare'), findsNothing);
      expect(find.text('Cap or pourer setup'), findsNothing);
      expect(find.text('Bottle is empty and dry'), findsNothing);
      expect(find.text('Scan empty bottle QR'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
  );

  for (final qrTracking in [false, true]) {
    testWidgets(
      'Stock screen keeps product actions and tracked bottle navigation: QR=$qrTracking',
      (tester) async {
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              authProvider.overrideWith(_AdminAuth.new),
              productsListProvider.overrideWith(_FakeProductsNotifier.new),
              bottlesListProvider.overrideWith(_FakeBottlesNotifier.new),
              receivingAccessProvider.overrideWith(
                (_) async => {'canReceive': true, 'qrTracking': qrTracking},
              ),
              monitoringAccessProvider.overrideWith(
                (_) async => MonitoringAccess(
                  plan: 'Shift',
                  venueId: 'venue-1',
                  shift: true,
                  continuous: false,
                  qrTracking: qrTracking,
                  venues: [
                    {'id': 'venue-1', 'name': 'Main Venue'},
                  ],
                ),
              ),
            ],
            child: const MaterialApp(home: InventoryScreen()),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.text('Bottles'),
          qrTracking ? findsOneWidget : findsNothing,
        );
        if (qrTracking) {
          await tester.tap(find.text('Bottles'));
          await tester.pumpAndSettle();
          expect(find.text('No bottles match this view'), findsOneWidget);
          await tester.tap(find.text('Products'));
          await tester.pumpAndSettle();
        }
        expect(find.text('Jameson 700ml'), findsOneWidget);
        expect(find.text('Add product'), findsOneWidget);
        expect(find.text('Receive stock'), findsOneWidget);
      },
    );
  }

  testWidgets(
    'Trading shift screen surfaces Record movement and Transfer stock buttons',
    (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authProvider.overrideWith(_AdminAuth.new),
            offlineCountSyncProvider.overrideWith((_) => testCountSync()),
            stocktakeRepositoryProvider.overrideWithValue(_TradingShiftRepo()),
          ],
          child: const MaterialApp(home: ShiftDetailScreen(shiftId: 'shift-1')),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Stop service & start closing count'), findsOneWidget);
      expect(find.text('Record movement'), findsOneWidget);
      expect(find.text('Transfer stock'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
  );
}
