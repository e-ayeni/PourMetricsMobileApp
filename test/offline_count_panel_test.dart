import 'package:flutter/services.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pour_metrics_mobile_app/features/scales/bluetooth_count_panel.dart';
import 'package:pour_metrics_mobile_app/features/scales/lefu_scale_controller.dart';
import 'package:pour_metrics_mobile_app/features/stocktaking/data/offline_count_sync.dart';
import 'bluetooth_scale_test.dart' show TestScale;
import 'helpers/count_support.dart';
import 'offline_count_test.dart' show context;

class PreparedSync extends OfflineCountSync {
  PreparedSync(this.prepared)
    : super(Dio(), MemoryCounts(), () async => 'owner', automatic: false);
  final Map<String, dynamic> prepared;
  @override
  Future<Map<String, dynamic>> prepare(
    String session, {
    bool refresh = false,
    bool? expectedQrTracking,
  }) async => prepared;
}

void main() {
  testWidgets(
    'one native stable reading vibrates before acceptance and the clean screen saves only on tap',
    (tester) async {
      final scale = TestScale();
      final sync = PreparedSync(context(DateTime.now().toUtc()));
      var haptics = 0;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          // The stable buzz is a medium impact; a scan gives a light tap.
          if (call.method == 'HapticFeedback.vibrate' &&
              call.arguments == 'HapticFeedbackType.mediumImpact') {
            haptics++;
            expect(find.text('Accept and next'), findsNothing);
          }
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
      scale.emit(0, DateTime.now().toUtc(), completed: true);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            lefuScaleProvider.overrideWith((ref) => scale),
            offlineCountSyncProvider.overrideWith((ref) => sync),
            countScannerProvider.overrideWithValue(
              (_) async => {'value': 'PM-TEST-1', 'method': 'QrScan'},
            ),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: BluetoothCountPanel(
                  session: const {'id': 'session', 'entries': []},
                  identifier: 'SCALE-1',
                  paused: false,
                  onRefresh: () async {},
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('Select g (grams)'), findsNothing);
      await tester.tap(find.text('Scan QR sticker'));
      await tester.pumpAndSettle();
      scale.emit(822.7, DateTime.now().toUtc(), completed: true);
      await tester.pump();
      expect(haptics, 1);
      expect(find.text('Accept and next'), findsOneWidget);
      expect(find.text('823 g'), findsOneWidget);
      expect(await sync.commands('session'), isEmpty);
      await tester.tap(find.text('Accept and next'));
      await tester.pumpAndSettle();
      expect(
        (await sync.commands('session')).single['payload']['stabilityMethod'],
        'ScaleLocked',
      );
      expect(find.text('Lift the bottle off'), findsOneWidget);
      expect(find.text('Accept and next'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'saved QR grant retains its mode despite a barcode screen hint and exposes genuine conflicts',
    (tester) async {
      final scale = TestScale(),
          sync = PreparedSync(context(DateTime.now().toUtc()));
      await tester.runAsync(() async {
        await sync.saveAccepted('session', {
          'commandId': 'conflict',
          'bottleId': 'bottle',
        }, 500);
        // A real deterministic server rejection produces the visible review state.
        sync.dio.interceptors.add(
          InterceptorsWrapper(
            onRequest: (options, handler) => handler.reject(
              DioException(
                requestOptions: options,
                response: Response(
                  requestOptions: options,
                  statusCode: 409,
                  data: {'title': 'Bottle calibration changed.'},
                ),
              ),
            ),
          ),
        );
        await sync.removed('conflict', {'weightG': 0});
        await sync.sync();
      });
      scale.emit(0, DateTime.now());
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            lefuScaleProvider.overrideWith((ref) => scale),
            offlineCountSyncProvider.overrideWith((ref) => sync),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: BluetoothCountPanel(
                  session: const {'id': 'session', 'entries': []},
                  identifier: 'SCALE-1',
                  qrTracking: false,
                  paused: false,
                  onRefresh: () async {},
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Scan QR sticker'), findsOneWidget);
      expect(find.byTooltip('Scale help'), findsOneWidget);
      expect(find.text('Refresh checklist and calibration'), findsNothing);
      expect(find.text('Accepted reading needs review'), findsOneWidget);
      expect(
        find.textContaining('Bottle calibration changed.'),
        findsOneWidget,
      );
      expect(find.textContaining('Saved on phone'), findsNothing);
      expect(find.text('Accept and next'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'barcode count mode shows Scan bottle barcode, Pick product, and Sealed count instead of QR',
    (tester) async {
      final scale = TestScale();
      final now = DateTime.now().toUtc();
      final barcodeCtx = {
        'token': 'token',
        'sessionId': 'session',
        'bluetoothIdentifier': 'SCALE-1',
        'serverTime': now.toIso8601String(),
        'expiresAt': now.add(const Duration(hours: 72)).toIso8601String(),
        'qrTrackingEnabled': false,
        'bottles': <dynamic>[],
        'products': [
          {
            'productId': 'prod-1',
            'name': 'Jameson 700ml',
            'barcode': '5011007003234',
            'tareG': 480.0,
            'density': 0.94,
            'bottleVolumeMl': 700.0,
            'standardPourMl': 25.0,
          },
        ],
      };
      final sync = PreparedSync(barcodeCtx);
      scale.emit(0, now, completed: true);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            lefuScaleProvider.overrideWith((ref) => scale),
            offlineCountSyncProvider.overrideWith((ref) => sync),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: BluetoothCountPanel(
                  session: const {'id': 'session', 'entries': []},
                  identifier: 'SCALE-1',
                  paused: false,
                  qrTracking: false,
                  onRecordSealed: ([_]) async {},
                  onRefresh: () async {},
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Scan barcode'), findsOneWidget);
      expect(find.text('Find product'), findsOneWidget);
      expect(find.text('Count sealed'), findsOneWidget);
      expect(find.text('Scan QR sticker'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    },
  );

  test(
    'OfflineCountSync.prepare invalidates stale cached context missing qrTrackingEnabled',
    () async {
      final now = DateTime.now().toUtc();
      final store = MemoryCounts();
      // Pre-populate stale pre-update cache (no qrTrackingEnabled / no products)
      await store.write('count-context:owner:session', {
        'token': 'old-token',
        'sessionId': 'session',
        'bluetoothIdentifier': 'SCALE-1',
        'serverTime': now.toIso8601String(),
        'expiresAt': now.add(const Duration(hours: 72)).toIso8601String(),
        'bottles': <dynamic>[],
      });
      var fetched = 0;
      final dio = Dio();
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            fetched++;
            handler.resolve(
              Response(
                requestOptions: options,
                statusCode: 200,
                data: {
                  'token': 'fresh-token',
                  'sessionId': 'session',
                  'bluetoothIdentifier': 'SCALE-1',
                  'serverTime': now.toIso8601String(),
                  'expiresAt': now
                      .add(const Duration(hours: 72))
                      .toIso8601String(),
                  'qrTrackingEnabled': false,
                  'bottles': <dynamic>[],
                  'products': [
                    {
                      'productId': 'prod-1',
                      'name': 'Jameson 700ml',
                      'barcode': '5011007003234',
                      'tareG': 480.0,
                      'density': 0.94,
                      'bottleVolumeMl': 700.0,
                      'standardPourMl': 25.0,
                    },
                  ],
                },
              ),
            );
          },
        ),
      );
      final sync = OfflineCountSync(
        dio,
        store,
        () async => 'owner',
        automatic: false,
      );
      final prepared = await sync.prepare('session', expectedQrTracking: false);
      expect(fetched, 1);
      expect(prepared['qrTrackingEnabled'], false);
      expect(prepared['token'], 'fresh-token');
      expect((prepared['products'] as List).length, 1);
    },
  );
  test(
    'pending acceptance preserves the grant when a mode refresh is requested',
    () async {
      final store = MemoryCounts();
      final cached = context(DateTime.now().toUtc());
      await store.write('count-context:owner:session', cached);
      final dio = Dio();
      var fetched = 0;
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (_, handler) {
            fetched++;
            handler.reject(
              DioException(requestOptions: RequestOptions(path: '/unexpected')),
            );
          },
        ),
      );
      final sync = OfflineCountSync(
        dio,
        store,
        () async => 'owner',
        automatic: false,
      );
      await sync.saveAccepted('session', {
        'commandId': 'pending',
        'bottleId': 'bottle',
      }, 500);
      final prepared = await sync.prepare(
        'session',
        refresh: true,
        expectedQrTracking: false,
      );
      expect(fetched, 0);
      expect(prepared['token'], cached['token']);
      expect(prepared['qrTrackingEnabled'] != false, isTrue);
      expect(await sync.hasUnsettled('session'), isTrue);
    },
  );
}
