import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:dio/dio.dart';
import 'package:pour_metrics_mobile_app/core/utils/money.dart';
import 'package:pour_metrics_mobile_app/core/utils/bottle_calibration.dart';
import 'package:pour_metrics_mobile_app/features/auth/domain/auth_state.dart';
import 'package:pour_metrics_mobile_app/features/auth/providers/auth_provider.dart';
import 'package:pour_metrics_mobile_app/features/stocktaking/providers/monitoring_provider.dart';
import 'package:pour_metrics_mobile_app/features/stocktaking/data/stocktake_repository.dart';
import 'package:pour_metrics_mobile_app/features/stocktaking/presentation/shifts_screen.dart';

class SignedInAdmin extends AuthNotifier {
  @override
  Future<AuthState> build() async =>
      const AuthState(status: AuthStatus.authenticated, role: 'Admin');
}

class SetupRepository extends StocktakeRepository {
  SetupRepository({
    required this.hasBottles,
    this.templates = const [],
  }) : super(Dio());
  final bool hasBottles;
  final List<Map<String, dynamic>> templates;
  @override
  Future<List<Map<String, dynamic>>> locations(String venue) async => [
    {'id': 'area', 'name': 'Main bar'},
  ];
  @override
  Future<List<Map<String, dynamic>>> shiftTemplates(String venue) async =>
      templates;
  @override
  Future<List<Map<String, dynamic>>> shifts(String venue) async => [];
  @override
  Future<List<Map<String, dynamic>>> devices(String venue) async => [
    {
      'id': 'scale',
      'kind': 'Station',
      'venueId': 'venue',
      'barLocation': 'Count scale',
    },
  ];
  @override
  Future<List<Map<String, dynamic>>> bottles(String venue) async => hasBottles
      ? [
          {'stockLocationId': 'area', 'isRetired': false},
        ]
      : [];
  @override
  Future<bool> simulatorAvailable() async => false;
}

void main() {
  test('Currency codes are honoured and no dollar symbol is assumed', () {
    expect(formatMoney(1500, 'NGN'), 'NGN 1,500.00');
    expect(formatMoney(15, 'USD'), 'USD 15.00');
    expect(formatMoney(15, 'GBP'), 'GBP 15.00');
    expect(formatMoney(15, null), '15.00');
  });
  test('Density uses actual measured weights unless explicitly overridden', () {
    expect(bottleDensity('', '350', '1015', '700'), .95);
    expect(bottleDensity('.96', '350', '1015', '700'), .96);
    expect(bottleDensity('', '', '', '700'), isNull);
    expect(bottleDensity('', '350', '300', '700'), isNull);
    expect(bottleDensity('Infinity', '350', '1015', '700'), isNull);
  });
  for (final hasBottles in [true, false]) {
    testWidgets(
      'Opening count requires a name and received bottles: $hasBottles',
      (tester) async {
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              authProvider.overrideWith(SignedInAdmin.new),
              stocktakeRepositoryProvider.overrideWithValue(
                SetupRepository(hasBottles: hasBottles),
              ),
              monitoringAccessProvider.overrideWith(
                (_) async => const MonitoringAccess(
                  plan: 'Shift',
                  venueId: 'venue',
                  shift: true,
                  continuous: false,
                  qrTracking: true,
                  venues: [],
                ),
              ),
            ],
            child: const MaterialApp(home: ShiftsScreen()),
          ),
        );
        await tester.pumpAndSettle();
        final button = find.widgetWithText(FilledButton, 'Start opening count');
        await tester.ensureVisible(button);
        expect(tester.widget<FilledButton>(button).onPressed, isNull);
        await tester.enterText(find.byType(TextField), '   ');
        await tester.pump();
        expect(tester.widget<FilledButton>(button).onPressed, isNull);
        await tester.enterText(find.byType(TextField), 'Morning');
        await tester.pump();
        expect(
          tester.widget<FilledButton>(button).onPressed,
          hasBottles ? isNotNull : isNull,
        );
        await tester.enterText(find.byType(TextField), '');
        await tester.pump();
        expect(tester.widget<FilledButton>(button).onPressed, isNull);
      },
    );
  }

  testWidgets(
    'Barcode mode allows starting a shift with zero QR bottles and selects from shift template dropdown',
    (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authProvider.overrideWith(SignedInAdmin.new),
            stocktakeRepositoryProvider.overrideWithValue(
              SetupRepository(
                hasBottles: false,
                templates: const [
                  {
                    'id': 'tpl-1',
                    'venueId': 'venue',
                    'name': 'Evening',
                    'startTime': '16:00',
                    'endTime': '23:30',
                    'isActive': true,
                    'sortOrder': 1,
                  },
                ],
              ),
            ),
            monitoringAccessProvider.overrideWith(
              (_) async => const MonitoringAccess(
                plan: 'Shift',
                venueId: 'venue',
                shift: true,
                continuous: false,
                qrTracking: false,
                venues: [],
              ),
            ),
          ],
          child: const MaterialApp(home: ShiftsScreen()),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Evening (16:00–23:30)'), findsOneWidget);
      expect(find.byType(TextField), findsNothing);
      final button = find.widgetWithText(FilledButton, 'Start opening count');
      expect(tester.widget<FilledButton>(button).onPressed, isNotNull);
    },
  );
}
