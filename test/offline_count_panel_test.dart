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
  Future<Map<String, dynamic>> prepare(String session,
          {bool refresh = false}) async =>
      prepared;
}

void main() {
  testWidgets(
      'prepared QR count exposes scanning and genuine conflicts without routine save messages',
      (tester) async {
    final scale = TestScale(),
        sync = PreparedSync(context(DateTime.now().toUtc()));
    await tester.runAsync(() async {
      await sync.saveAccepted(
          'session', {'commandId': 'conflict', 'bottleId': 'bottle'}, 500);
      // A real deterministic server rejection produces the visible review state.
      sync.dio.interceptors.add(InterceptorsWrapper(
          onRequest: (options, handler) => handler.reject(DioException(
              requestOptions: options,
              response: Response(
                  requestOptions: options,
                  statusCode: 409,
                  data: {'title': 'Bottle calibration changed.'})))));
      await sync.removed('conflict', {'weightG': 0});
      await sync.sync();
    });
    scale.emit(0, DateTime.now());
    await tester.pumpWidget(ProviderScope(
        overrides: [
          lefuScaleProvider.overrideWith((ref) => scale),
          offlineCountSyncProvider.overrideWith((ref) => sync)
        ],
        child: MaterialApp(
            home: Scaffold(
                body: SingleChildScrollView(
                    child: BluetoothCountPanel(
                        session: const {'id': 'session', 'entries': []},
                        identifier: 'SCALE-1',
                        paused: false,
                        onRefresh: () async {}))))));
    await tester.pumpAndSettle();
    expect(find.text('Scan bottle QR'), findsOneWidget);
    expect(find.text('Refresh checklist and calibration'), findsOneWidget);
    expect(find.text('Accepted reading needs review'), findsOneWidget);
    expect(find.textContaining('Bottle calibration changed.'), findsOneWidget);
    expect(find.textContaining('Saved on phone'), findsNothing);
    expect(find.text('Accept & Next'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });
}
