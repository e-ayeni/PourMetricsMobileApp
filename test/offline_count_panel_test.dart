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
          if (call.method == 'HapticFeedback.vibrate') {
            haptics++;
            expect(find.text('Accept & Next'), findsNothing);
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
      await tester.tap(find.text('Scan bottle QR'));
      await tester.pumpAndSettle();
      scale.emit(822.7, DateTime.now().toUtc(), completed: true);
      await tester.pump();
      expect(haptics, 1);
      expect(find.text('Accept & Next'), findsOneWidget);
      expect(find.text('822.7 g'), findsOneWidget);
      expect(await sync.commands('session'), isEmpty);
      await tester.tap(find.text('Accept & Next'));
      await tester.pumpAndSettle();
      expect(
        (await sync.commands('session')).single['payload']['stabilityMethod'],
        'ScaleLocked',
      );
      expect(find.text('Remove bottle'), findsOneWidget);
      expect(find.text('Accept & Next'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'prepared QR count exposes scanning and genuine conflicts without routine save messages',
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
                  paused: false,
                  onRefresh: () async {},
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Scan bottle QR'), findsOneWidget);
      expect(find.byTooltip('Scale help'), findsOneWidget);
      expect(find.text('Refresh checklist and calibration'), findsNothing);
      expect(find.text('Accepted reading needs review'), findsOneWidget);
      expect(
        find.textContaining('Bottle calibration changed.'),
        findsOneWidget,
      );
      expect(find.textContaining('Saved on phone'), findsNothing);
      expect(find.text('Accept & Next'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    },
  );
}
