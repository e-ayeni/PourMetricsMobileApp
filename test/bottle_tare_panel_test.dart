import 'package:dio/dio.dart';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pour_metrics_mobile_app/features/scales/bottle_tare_panel.dart';
import 'package:pour_metrics_mobile_app/features/scales/lefu_scale_controller.dart';
import 'package:pour_metrics_mobile_app/features/stocktaking/data/stocktake_repository.dart';
import 'bluetooth_scale_test.dart' show TestScale;

class TareRepository extends StocktakeRepository {
  TareRepository() : super(Dio());
  final commands = <Map<String, dynamic>>[];
  bool failOnce = false;
  @override
  Future<List<Map<String, dynamic>>> tareHistory(String bottleId) async => [];
  @override
  Future<void> recordTare(String bottleId, Map<String, dynamic> payload) async {
    commands.add(payload);
    if (failOnce) {
      failOnce = false;
      throw DioException(
          requestOptions: RequestOptions(path: '/tare'),
          type: DioExceptionType.connectionError);
    }
  }
}

void main() {
  testWidgets(
      'QR capture vibrates once when stable and retries the identical acceptance after a network interruption',
      (tester) async {
    final scale = TestScale(), repo = TareRepository()..failOnce = true;
    var selected = '';
    var haptics = 0;
    tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'HapticFeedback.vibrate') haptics++;
      return null;
    });
    scale.emit(0, DateTime.now());
    await tester.pumpWidget(ProviderScope(
        overrides: [
          lefuScaleProvider.overrideWith((ref) => scale),
          stocktakeRepositoryProvider.overrideWithValue(repo),
        ],
        child: MaterialApp(
            home: Scaffold(
                body: SingleChildScrollView(
                    child: BottleTarePanel(
          bottles: const [
            {
              'id': 'bottle',
              'rfidTag': 'PM-1',
              'productName': 'Spirit',
              'tareWeightG': 400
            }
          ],
          bottleId: 'bottle',
          onSelected: (id) => selected = id,
          onSaved: () async {},
          scanQr: () async => {'value': 'PM-1', 'method': 'QrScan'},
        ))))));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Scan empty bottle QR'));
    await tester.pump();
    expect(selected, 'bottle');
    expect(find.text('Save empty bottle weight'), findsNothing);
    // BLE observations span real time; pump() alone does not advance DateTime.now.
    await tester.runAsync(() async {
      for (var n = 0; n < 4; n++) {
        await Future<void>.delayed(const Duration(milliseconds: 410));
        scale.emit(420, DateTime.now());
      }
    });
    await tester.pump();
    expect(find.text('Ready to save'), findsOneWidget);
    expect(haptics, 1);
    await tester.ensureVisible(find.byKey(const ValueKey('tare-accessories')));
    await tester.tap(find.byKey(const ValueKey('tare-accessories')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pourer fitted').last);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byType(CheckboxListTile));
    await tester.tap(find.byType(CheckboxListTile));
    await tester.pump();
    await tester.ensureVisible(find.text('Save empty bottle weight'));
    await tester.tap(find.text('Save empty bottle weight'));
    await tester.pumpAndSettle();
    expect(repo.commands.length, 1);
    final encoded = jsonEncode(repo.commands.single);
    expect(repo.commands.single['source'], 'Bluetooth');
    expect(repo.commands.single['identificationMethod'], 'QrScan');
    expect(find.text('Retry saving weight'), findsOneWidget);
    await tester.tap(find.text('Retry saving weight'));
    await tester.pumpAndSettle();
    expect(repo.commands.length, 2);
    expect(jsonEncode(repo.commands.last), encoded);
    expect(haptics, 1);
    await tester.pumpWidget(const SizedBox());
    tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null);
  });

  testWidgets(
      'Bluetooth is the primary path and manual fallback requires a reason before saving',
      (tester) async {
    final scale = TestScale(), repo = TareRepository();
    scale.emit(0, DateTime.now());
    await tester.pumpWidget(ProviderScope(
        overrides: [
          lefuScaleProvider.overrideWith((ref) => scale),
          stocktakeRepositoryProvider.overrideWithValue(repo),
        ],
        child: MaterialApp(
            home: Scaffold(
                body: SingleChildScrollView(
                    child: BottleTarePanel(
          bottles: const [
            {
              'id': 'bottle',
              'rfidTag': 'PM-1',
              'productName': 'Spirit',
              'tareWeightG': 400
            }
          ],
          bottleId: 'bottle',
          onSelected: (_) {},
          onSaved: () async {},
        ))))));
    await tester.pumpAndSettle();
    expect(find.text('Scan empty bottle QR'), findsOneWidget);
    expect(find.text('Empty bottle weight (g)'), findsNothing);
    expect(find.text('Save empty bottle weight'), findsNothing);
    await tester.tap(find.byTooltip('More options'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Enter weight manually'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('tare-accessories')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pourer fitted').last);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byType(CheckboxListTile));
    await tester.tap(find.byType(CheckboxListTile));
    await tester.pumpAndSettle();
    await tester.enterText(
        find.widgetWithText(TextField, 'Empty bottle weight (g)'),
        '420');
    await tester.ensureVisible(find.text('Save empty bottle weight'));
    await tester.tap(find.text('Save empty bottle weight'));
    await tester.pumpAndSettle();
    expect(repo.commands, isEmpty);
    await tester.enterText(
        find.widgetWithText(TextField, 'Reason for manual entry'),
        'Bluetooth unavailable');
    await tester.ensureVisible(find.text('Save empty bottle weight'));
    await tester.tap(find.text('Save empty bottle weight'));
    await tester.pumpAndSettle();
    expect(repo.commands.single['source'], 'Manual');
    expect(repo.commands.single['manualWeightG'], 420);
    expect(repo.commands.single['reason'], 'Bluetooth unavailable');
    expect(repo.commands.single['samples'], isNull);
    await tester.pumpWidget(const SizedBox());
  });
}
