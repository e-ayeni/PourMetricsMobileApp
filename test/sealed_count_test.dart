import 'dart:convert';
import 'dart:typed_data';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pour_metrics_mobile_app/features/stocktaking/data/offline_count_sync.dart';
import 'package:pour_metrics_mobile_app/features/stocktaking/presentation/sealed_count_sheet.dart';

class _MemPersistence implements CountPersistence {
  final _store = <String, dynamic>{};
  @override
  Future<dynamic> read(String key) async => _store[key];
  @override
  Future<void> write(String key, dynamic data) async {
    _store[key] = jsonDecode(jsonEncode(data));
  }
}

// 1x1 transparent PNG so Image.memory decodes cleanly in widget tests.
final _tinyPng = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
);

void main() {
  test(
    'OfflineCountSync queues sealed count with shelf photo offline, overlays it, and syncs when online',
    () async {
      var online = false;
      final posted = <Map<String, dynamic>>[];
      final dio = Dio(BaseOptions(baseUrl: 'https://api.example.test/api/v1'));
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            if (!online) {
              handler.reject(
                DioException(
                  requestOptions: options,
                  type: DioExceptionType.connectionError,
                ),
              );
              return;
            }
            posted.add({
              'path': options.path,
              'data': Map<String, dynamic>.from(options.data as Map),
            });
            handler.resolve(
              Response(requestOptions: options, statusCode: 200, data: {}),
            );
          },
        ),
      );

      final sync = OfflineCountSync(
        dio,
        _MemPersistence(),
        () async => 'actor-1',
        automatic: false,
      );

      await sync.saveSealedCount(
        sessionId: 'sess-1',
        productId: 'prod-1',
        productName: 'Tennessee Honey 70cl',
        bottleVolumeMl: 700,
        quantity: 6,
        reason: 'Back storeroom',
        photoBase64: base64Encode(_tinyPng),
        photoContentType: 'image/jpeg',
      );

      expect(await sync.hasUnsettled('sess-1'), isTrue);
      expect(posted, isEmpty);

      final overlaid = await sync.overlay({
        'sessions': [
          {
            'id': 'sess-1',
            'entries': [
              {
                'id': 'placeholder-1',
                'bottleId': null,
                'productId': 'prod-1',
                'productName': 'Tennessee Honey 70cl',
                'quantityMl': null,
                'entryKind': 'WeighedBottle',
                'expectedQuantityMl': 4200.0,
                'expectedSealedQuantity': 6,
                'expectedOpenCount': 0,
              },
            ],
          },
        ],
      });

      final entries = (overlaid['sessions'] as List).first['entries'] as List;
      expect(entries, hasLength(1));
      final entry = entries.first as Map;
      expect(entry['entryKind'], 'SealedCount');
      expect(entry['sealedQuantity'], 6);
      expect(entry['quantityMl'], 4200.0);
      expect(entry['source'], 'SealedCountOffline');
      expect(entry['hasPhoto'], isTrue);
      expect(entry['expectedSealedQuantity'], 6);

      // Update while still offline collapses to one latest queued command
      await sync.saveSealedCount(
        sessionId: 'sess-1',
        productId: 'prod-1',
        productName: 'Tennessee Honey 70cl',
        bottleVolumeMl: 700,
        quantity: 8,
        photoBase64: base64Encode(_tinyPng),
        photoContentType: 'image/jpeg',
      );
      expect(await sync.commands('sess-1'), hasLength(1));

      // Come back online and sync
      online = true;
      await sync.sync();
      expect(await sync.hasUnsettled('sess-1'), isFalse);
      expect(posted, hasLength(1));
      expect(posted.first['path'], '/stocktakes/sessions/sess-1/sealed');
      expect(posted.first['data']['quantity'], 8);
      expect(posted.first['data']['photoBase64'], base64Encode(_tinyPng));

      sync.dispose();
    },
  );

  testWidgets(
    'SealedCountSheet supports steppers, +6 case chip, and attaching a shelf photo',
    (tester) async {
      SealedCountResult? saved;
      final products = [
        {
          'id': 'p1',
          'name': 'Tennessee Honey 70cl',
          'barcode': '5099873001234',
          'bottleVolumeMl': 700,
        },
      ];

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () async {
                  saved = await showSealedCountSheet(
                    context,
                    products: products,
                    initialProduct: products.first,
                    expectedQuantity: 2,
                    photoPicker: (_) async => Uint8List.fromList(_tinyPng),
                  );
                },
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      // Pre-filled with expected quantity 2 -> +6 chip -> 8 bottles -> +1 stepper -> 9
      expect(find.text('Save 2 sealed bottles'), findsOneWidget);
      await tester.tap(find.text('+6 (half case)'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Increase by 1'));
      await tester.pumpAndSettle();
      expect(find.text('Save 9 sealed bottles'), findsOneWidget);
      expect(find.text('Total sealed volume: 6300 ml'), findsOneWidget);

      // Attach shelf photo
      await tester.ensureVisible(find.text('Take photo'));
      await tester.tap(find.text('Take photo'));
      await tester.pumpAndSettle();
      expect(find.text('Shelf photo attached'), findsOneWidget);

      // Save
      await tester.ensureVisible(find.text('Save 9 sealed bottles'));
      await tester.tap(find.text('Save 9 sealed bottles'));
      await tester.pumpAndSettle();

      expect(saved, isNotNull);
      expect(saved!.productId, 'p1');
      expect(saved!.quantity, 9);
      expect(saved!.photoBase64, base64Encode(_tinyPng));
      expect(saved!.clearPhoto, isFalse);
    },
  );
}
