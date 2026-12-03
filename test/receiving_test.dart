import 'dart:convert';
import 'dart:typed_data';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pour_metrics_mobile_app/core/services/cache_store.dart';
import 'package:pour_metrics_mobile_app/features/receiving/data/receiving_repository.dart';
import 'package:pour_metrics_mobile_app/features/receiving/presentation/receive_stock_screen.dart';
import 'package:pour_metrics_mobile_app/features/receiving/presentation/receiving_permissions_screen.dart';
import 'package:pour_metrics_mobile_app/features/stocktaking/providers/monitoring_provider.dart';

class MemoryCache extends Fake implements CacheStore {
  final values = <String, dynamic>{};
  bool failWrite = false;
  @override
  Future<dynamic> read(String key) async => values[key];
  @override
  Future<void> write(String key, dynamic value) async {
    if (failWrite) throw StateError('Disk full');
    values[key] = jsonDecode(jsonEncode(value));
  }

  @override
  Future<void> delete(String key) async {
    values.remove(key);
  }
}

class ReceivingAdapter implements HttpClientAdapter {
  final commands = <Map<String, dynamic>>[];
  int? reject;
  bool failConnection = false;
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    commands.add(Map<String, dynamic>.from(options.data as Map));
    if (failConnection)
      throw DioException(
        requestOptions: options,
        type: DioExceptionType.connectionError,
      );
    return ResponseBody.fromString(
      jsonEncode({'id': options.data['id']}),
      reject ?? 200,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

class ReceivingFake extends ReceivingRepository {
  ReceivingFake() : super(Dio(), MemoryCache());
  bool allowed = true, management = false, delegate = false;
  int validated = 0;
  Map<String, dynamic>? resumed;
  final commands = <Map<String, dynamic>>[];
  final grants = <List<dynamic>>[];
  @override
  Future<List<Map<String, dynamic>>> deliveries(String venue) async => [
    {
      'id': 'delivery-1',
      'reference': 'PO-1',
      'supplier': 'Supplier',
      'status': 'Approved',
      'approvedBy': 'purchaser',
      'lines': <dynamic>[],
      'received': <String, dynamic>{},
    },
  ];
  @override
  Future<Map<String, dynamic>?> pending(String user, String venue) async =>
      resumed;
  @override
  Future<String> currentUserId() async => 'user-1';
  @override
  Future<Map<String, dynamic>> access(String venue) async => {
    'canReceive': allowed,
    'canManagePermissions': management,
    'canDelegateManagement': delegate,
    'qrTracking': true,
  };
  @override
  Future<List<Map<String, dynamic>>> locations(String venue) async => [
    {'id': 'store-1', 'name': 'Stockroom'},
  ];
  @override
  Future<List<Map<String, dynamic>>> products(
    String venue, {
    String? barcode,
    String? search,
  }) async => [
    {'id': 'whisky-700', 'name': 'Whisky', 'bottleVolumeMl': 700},
  ];
  @override
  Future<void> label(String venue, String code) async {
    validated++;
  }

  @override
  Future<Map<String, dynamic>> confirm(
    String user,
    Map<String, dynamic> request,
  ) async {
    commands.add(request);
    return {
      ...request,
      'receivedAt': '2026-11-20T12:00:00Z',
      'bottles': (request['lines'] as List)
          .map(
            (l) => {
              ...l as Map,
              'productName': 'Whisky',
              'bottleVolumeMl': 700,
            },
          )
          .toList(),
    };
  }

  @override
  Future<List<Map<String, dynamic>>> users(String venue) async => [
    {
      'userId': 'manager',
      'name': 'Manager',
      'email': 'manager@test',
      'role': 'Manager',
      'canReceive': true,
      'canManagePermissions': true,
    },
    {
      'userId': 'viewer',
      'name': 'Staff',
      'email': 'staff@test',
      'role': 'Viewer',
      'canReceive': false,
      'canManagePermissions': false,
    },
  ];
  @override
  Future<void> permission(
    String venue,
    String user,
    bool receive,
    bool manage,
  ) async {
    grants.add([venue, user, receive, manage]);
  }
}

Widget app(
  ReceivingFake repo,
  Widget screen, {
  Future<String?> Function(BuildContext, bool)? scanner,
}) => ProviderScope(
  overrides: [
    receivingRepositoryProvider.overrideWithValue(repo),
    monitoringAccessProvider.overrideWith(
      (ref) async => const MonitoringAccess(
        plan: 'Shift',
        venueId: 'venue-1',
        continuous: false,
        shift: true,
        venues: [
          {'id': 'venue-1', 'name': 'Venue One'},
        ],
      ),
    ),
    if (scanner != null) receivingScannerProvider.overrideWithValue(scanner),
  ],
  child: MaterialApp(home: screen),
);
void main() {
  test(
    'Uncertain exception submission retries the same reserved receipt and never reports received bottles',
    () async {
      final adapter = ReceivingAdapter()..failConnection = true;
      final cache = MemoryCache();
      final repo = ReceivingRepository(
        Dio()..httpClientAdapter = adapter,
        cache,
      );
      final command = <String, dynamic>{
        'id': 'immutable',
        'venueId': 'venue',
        'locationId': 'store',
        'deliveryId': null,
        'reference': 'EXTRA',
        'lines': [
          {'productId': 'whisky', 'qrCode': 'PM-EXTRA'},
        ],
        '_operation': 'exception',
        '_exceptionReason': 'Unexpected delivery',
      };
      await expectLater(
        repo.confirm('receiver', command),
        throwsA(isA<DioException>()),
      );
      expect((await repo.pending('receiver', 'venue'))!['id'], 'immutable');
      adapter.failConnection = false;
      final result = await repo.confirm('receiver', {
        ...command,
        'id': 'DO-NOT-USE',
      });
      expect(adapter.commands.last['receipt']['id'], 'immutable');
      expect(adapter.commands.last['reason'], 'Unexpected delivery');
      expect(result['pendingApproval'], true);
      expect(result['bottles'], isEmpty);
      expect(await repo.pending('receiver', 'venue'), isNull);
    },
  );

  test(
    'receipt survives timeout and retries the exact payload after repository recreation',
    () async {
      final cache = MemoryCache(),
          adapter = ReceivingAdapter()..failConnection = true;
      final dio = Dio()..httpClientAdapter = adapter;
      final repo = ReceivingRepository(dio, cache);
      final request = {
        'id': 'receipt-1',
        'venueId': 'venue-1',
        'reference': 'invoice',
        'lines': [
          {'qrCode': 'PM-ONE'},
        ],
      };
      await expectLater(
        repo.confirm('user-1', request),
        throwsA(isA<DioException>()),
      );
      expect(await repo.pending('user-1', 'venue-1'), request);
      expect(await repo.pending('other-user', 'venue-1'), isNull);
      expect(await repo.pending('user-1', 'other-venue'), isNull);
      adapter.failConnection = false;
      final restarted = ReceivingRepository(dio, cache);
      final result = await restarted.confirm('user-1', {
        ...request,
        'id': 'accidentally-new-id',
      });
      expect(result['id'], 'receipt-1');
      expect(adapter.commands[0], adapter.commands[1]);
      expect(await restarted.pending('user-1', 'venue-1'), isNull);
    },
  );
  test(
    'a failed durable write prevents sending and server rejection permits correction',
    () async {
      final cache = MemoryCache()..failWrite = true,
          adapter = ReceivingAdapter();
      final repo = ReceivingRepository(
        Dio()..httpClientAdapter = adapter,
        cache,
      );
      final request = {'id': 'receipt-1', 'venueId': 'venue-1'};
      await expectLater(repo.confirm('user-1', request), throwsStateError);
      expect(adapter.commands, isEmpty);
      cache.failWrite = false;
      adapter.reject = 409;
      await expectLater(
        repo.confirm('user-1', request),
        throwsA(isA<DioException>()),
      );
      expect(await repo.pending('user-1', 'venue-1'), isNull);
    },
  );
  testWidgets(
    'denied operators cannot scan or confirm through a direct route',
    (tester) async {
      await tester.pumpWidget(
        app(ReceivingFake()..allowed = false, const ReceiveStockScreen()),
      );
      await tester.pumpAndSettle();
      expect(
        find.textContaining('You do not have receiving permission'),
        findsOneWidget,
      );
      expect(find.text('Scan bottle barcode'), findsNothing);
      expect(find.text('Confirm receipt'), findsNothing);
    },
  );
  testWidgets(
    'manufacturer product confirmation and unique QR linking submit the reviewed receipt',
    (tester) async {
      final repo = ReceivingFake();
      await tester.pumpWidget(
        app(
          repo,
          const ReceiveStockScreen(),
          scanner: (_, qr) async => qr ? 'PM-TEST-LABEL' : '0123456789012',
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Unplanned stock — needs approval'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('PO-1 · Supplier · Approved').last);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextField, 'Delivery / invoice reference'),
        'INV-42',
      );
      await tester.tap(find.text('Scan bottle barcode'));
      await tester.pumpAndSettle();
      expect(find.text('Confirm product and bottle size'), findsOneWidget);
      await tester.tap(find.text('Whisky'));
      await tester.pump();
      await tester.tap(find.text('Use this product'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Scan bottle QR'),
        180,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(find.text('Scan bottle QR'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Scan bottle QR'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Scan bottle QR'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Scan bottle QR'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('This sticker is already in this receipt'),
        findsWidgets,
      );
      expect(repo.validated, 1);
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Confirm receipt'),
        180,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('Confirm receipt'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Confirm receipt').last);
      await tester.pumpAndSettle();
      expect(find.text('Stock received'), findsOneWidget);
      expect(repo.commands, hasLength(1));
      final request = repo.commands.single;
      expect(request['reference'], 'INV-42');
      expect(request['locationId'], 'store-1');
      expect((request['lines'] as List).single, {
        'productId': 'whisky-700',
        'qrCode': 'PM-TEST-LABEL',
        'manufacturerBarcode': '0123456789012',
        'manualSelectionReason': null,
      });
    },
  );
  testWidgets(
    'reopening an uncertain receipt locks edits and retries its original identity',
    (tester) async {
      final repo = ReceivingFake()
        ..resumed = {
          'id': 'original-receipt',
          'venueId': 'venue-1',
          'locationId': 'store-1',
          'reference': 'INV-OLD',
          'lines': [
            {
              'productId': 'whisky-700',
              'qrCode': 'PM-EXISTING',
              'manufacturerBarcode': '0123456789012',
              'manualSelectionReason': null,
            },
          ],
        };
      await tester.pumpWidget(app(repo, const ReceiveStockScreen()));
      await tester.pumpAndSettle();
      expect(find.text('Retry receipt confirmation'), findsOneWidget);
      expect(find.text('Scan bottle barcode'), findsNothing);
      await tester.tap(find.text('Retry receipt confirmation'));
      await tester.pumpAndSettle();
      expect(find.text('Stock received'), findsOneWidget);
      expect(repo.commands.single['id'], 'original-receipt');
    },
  );
  testWidgets(
    'manual selection requires an explanation before product acceptance',
    (tester) async {
      await tester.pumpWidget(app(ReceivingFake(), const ReceiveStockScreen()));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('More options'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Select product manually'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Whisky'));
      await tester.pump();
      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Use this product'),
            )
            .onPressed,
        isNull,
      );
      await tester.enterText(
        find.widgetWithText(TextField, 'Reason for manual product selection'),
        'Damaged label; checked whisky and 700 ml size',
      );
      await tester.pump();
      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Use this product'),
            )
            .onPressed,
        isNotNull,
      );
    },
  );
  testWidgets(
    'venue managers may authorize staff but cannot delegate management',
    (tester) async {
      final repo = ReceivingFake()..management = true;
      await tester.pumpWidget(app(repo, const ReceivingPermissionsScreen()));
      await tester.pumpAndSettle();
      final switches = tester
          .widgetList<SwitchListTile>(find.byType(SwitchListTile))
          .toList();
      expect(switches[0].onChanged, isNull);
      expect(switches[1].onChanged, isNull);
      expect(switches[2].onChanged, isNotNull);
      switches[2].onChanged!(true);
      await tester.pumpAndSettle();
      expect(repo.grants.single, ['venue-1', 'viewer', true, false]);
    },
  );
}
