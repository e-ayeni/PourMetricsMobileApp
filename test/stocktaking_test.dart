import 'helpers/count_support.dart';
import 'package:pour_metrics_mobile_app/features/stocktaking/data/offline_count_sync.dart';
import 'dart:typed_data';
import 'dart:convert';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:pour_metrics_mobile_app/core/providers/dio_provider.dart';
import 'package:pour_metrics_mobile_app/core/providers/venue_scope_provider.dart';
import 'package:pour_metrics_mobile_app/core/widgets/main_shell.dart';
import 'package:pour_metrics_mobile_app/features/auth/providers/auth_provider.dart';
import 'package:pour_metrics_mobile_app/features/auth/domain/auth_state.dart';
import 'package:pour_metrics_mobile_app/features/stocktaking/providers/monitoring_provider.dart';
import 'package:pour_metrics_mobile_app/features/stocktaking/data/stocktake_repository.dart';
import 'package:pour_metrics_mobile_app/features/stocktaking/data/sales_csv.dart';
import 'package:pour_metrics_mobile_app/features/stocktaking/presentation/shift_detail_screen.dart';

const venue = '11111111-1111-4111-8111-111111111111';

class SignedIn extends AuthNotifier {
  @override
  Future<AuthState> build() async =>
      const AuthState(status: AuthStatus.authenticated, role: 'Admin');
}

class Adapter implements HttpClientAdapter {
  final requests = <RequestOptions>[];
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    final payload = options.path == '/organisation/subscription'
        ? {
            'plan': 'Continuous',
            'venueId': venue,
            'shiftStocktaking': true,
            'continuousMonitoring': false,
            'venues': [
              {'id': venue, 'name': 'Bar', 'plan': 'Shift'},
            ],
          }
        : {'id': 'new-shift'};
    return ResponseBody.fromString(
      jsonEncode(payload),
      200,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

class CountRepository extends StocktakeRepository {
  CountRepository() : super(Dio());
  final commands = <String>[];
  bool accepted = false, stable = false;
  @override
  Future<Map<String, dynamic>> detail(String id) async => {
        'shift': {
          'id': id,
          'venueId': venue,
          'name': 'Evening shift',
          'status': 'Opening',
          'qrTrackingEnabled': true,
        },
        'sessions': [
          {
            'id': 'session-1',
            'stage': 'Opening',
            'deviceId': 'station-1',
            'isFinalised': false,
            'candidate': {
              'state': accepted
                  ? 'AcceptedAwaitingRemoval'
                  : stable
                      ? 'ReadyToAccept'
                      : 'Stabilising',
              'placementId': 'placement-1',
              'tag': 'TAG-1',
              'productName': 'Whisky',
              'weightG': 1100.0,
              'quantityMl': 700.0,
            },
            'entries': [
              {
                'id': 'entry-1',
                'productName': 'Whisky',
                'tag': 'TAG-1',
                'quantityMl': accepted ? 700.0 : null,
                'source': accepted ? 'Device' : '',
              },
            ],
          },
        ],
        'adjustments': [],
        'audit': [],
        'simulatorAvailable': false,
      };
  @override
  Future<List<Map<String, dynamic>>> products() async => [];
  @override
  Future<List<Map<String, dynamic>>> bottles(String venue) async => [];
  @override
  Future<List<Map<String, dynamic>>> devices(String venue) async => [];
  @override
  Future<void> command(String path, [dynamic body]) async {
    commands.add(path);
    if (path.endsWith('/accept')) accepted = true;
  }
}

void main() {
  test(
    'venue capabilities are resolved even when the organisation has a broader plan',
    () async {
      final adapter = Adapter(),
          dio = Dio(BaseOptions(baseUrl: 'http://test/api/v1'))
            ..httpClientAdapter = Adapter();
      dio.httpClientAdapter = adapter;
      final container = ProviderContainer(
        overrides: [
          offlineCountSyncProvider
              .overrideWith((ref) => testCountSync(ref.read(dioProvider))),
          authProvider.overrideWith(SignedIn.new),
          dioProvider.overrideWithValue(dio),
        ],
      );
      addTearDown(container.dispose);
      await container.read(authProvider.future);
      final access = await container.read(monitoringAccessProvider.future);
      expect(access, isNotNull);
      expect(access!.shift, isTrue);
      expect(access.continuous, isFalse);
      expect(container.read(venueScopeProvider).venueId, venue);
    },
  );
  test(
    'repository uses stocktake endpoints and never includes device secrets',
    () async {
      final adapter = Adapter(),
          dio = Dio(BaseOptions(baseUrl: 'http://test/api/v1'));
      dio.httpClientAdapter = adapter;
      final repo = StocktakeRepository(dio);
      await repo.start('location-1', 'station-1', 'Evening');
      await repo.command('sessions/session-1/accept', {
        'placementId': 'placement-1',
      });
      await repo.assign('bottle-1', 'location-1', 400);
      await repo.createTestStation(venue);
      expect(adapter.requests.map((r) => r.path), [
        '/stocktakes/shifts',
        '/stocktakes/sessions/session-1/accept',
        '/stocktakes/bottles/bottle-1/location',
        '/stocktakes/test-station',
      ]);
      expect(adapter.requests.first.data['deviceId'], 'station-1');
      expect(jsonDecode(adapter.requests.last.data as String), venue);
      expect(
        adapter.requests.every((r) => !r.headers.containsKey('X-Device-Key')),
        isTrue,
      );
    },
  );
  test('only continuous screens require the continuous entitlement', () {
    expect(requiresContinuous('/alerts/config'), isTrue);
    expect(requiresContinuous('/dashboard'), isTrue);
    expect(requiresContinuous('/inventory/register-bottle'), isFalse);
    expect(requiresContinuous('/shifts/one'), isFalse);
  });
  test(
    'CSV preview handles quoted references and refuses invalid or duplicate lines',
    () {
      final rows = parseMappedSalesCsv(
        'reference,productId,quantity,servingMl\r\n"receipt,1",$venue,2,25',
      );
      expect(rows.single['reference'], 'receipt,1');
      expect(rows.single['quantity'], 2);
      expect(
        () => parseMappedSalesCsv(
          'reference,productId,quantity,servingMl\na,$venue,1,25\na,$venue,1,25',
        ),
        throwsFormatException,
      );
      expect(
        () => parseMappedSalesCsv(
          'reference,productId,quantity,servingMl\na,unmapped,1,25',
        ),
        throwsFormatException,
      );
    },
  );
  for (final continuous in [false, true]) {
    testWidgets('mobile navigation reflects continuous=$continuous', (
      tester,
    ) async {
      final router = GoRouter(
        initialLocation: '/shifts',
        routes: [
          ShellRoute(
            builder: (c, s, child) => MainShell(child: child),
            routes: [
              GoRoute(path: '/shifts', builder: (c, s) => const SizedBox()),
            ],
          ),
        ],
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authProvider.overrideWith(SignedIn.new),
            offlineCountSyncProvider
                .overrideWith((ref) => testCountSync(ref.read(dioProvider))),
            monitoringAccessProvider.overrideWith(
              (ref) async => MonitoringAccess(
                plan: continuous ? 'Continuous' : 'Shift',
                venueId: venue,
                continuous: continuous,
                shift: true,
                venues: [],
              ),
            ),
          ],
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Shifts'), findsOneWidget);
      expect(find.text('Stock'), findsOneWidget);
      expect(find.text('Live'), continuous ? findsOneWidget : findsNothing);
      await tester.pumpWidget(const SizedBox());
      router.dispose();
    });
  }
  testWidgets(
    'stable scans vibrate once, reveal acceptance and wait for removal',
    (tester) async {
      final repo = CountRepository();
      final haptics = <Object?>[];
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'HapticFeedback.vibrate') {
          expect(find.text('Accept & Next'), findsNothing);
          haptics.add(call.arguments);
        }
        return null;
      });
      addTearDown(() {
        messenger.setMockMethodCallHandler(SystemChannels.platform, null);
      });
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authProvider.overrideWith(SignedIn.new),
            offlineCountSyncProvider
                .overrideWith((ref) => testCountSync(ref.read(dioProvider))),
            stocktakeRepositoryProvider.overrideWithValue(repo)
          ],
          child: const MaterialApp(home: ShiftDetailScreen(shiftId: 'shift-1')),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Accept & Next'), findsNothing);
      expect(haptics, isEmpty);
      repo.stable = true;
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();
      expect(find.text('Stable reading ready'), findsOneWidget);
      expect(haptics, ['HapticFeedbackType.mediumImpact']);
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();
      expect(haptics, hasLength(1));
      expect(find.text('Estimated remaining: 700.0 ml'), findsOneWidget);
      await tester.tap(find.text('Accept & Next'));
      await tester.pumpAndSettle();
      expect(repo.commands, ['sessions/session-1/accept']);
      expect(find.text('Remove bottle'), findsOneWidget);
      expect(find.text('Accept & Next'), findsNothing);
      final finalise = tester.widget<FilledButton>(
        find.widgetWithText(FilledButton, 'Review & finalise count'),
      );
      expect(finalise.onPressed, isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );
}
