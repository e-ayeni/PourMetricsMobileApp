import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/providers/dio_provider.dart';
import 'offline_count_sync.dart';

Map<String, dynamic> object(dynamic value) =>
    Map<String, dynamic>.from(value as Map);
List<Map<String, dynamic>> objects(dynamic value) =>
    (value as List? ?? []).map(object).toList();
String stocktakeError(Object error) {
  if (error is DioException) {
    final body = error.response?.data;
    if (body is Map) {
      return (body['detail'] ??
              body['title'] ??
              body['message'] ??
              'The request could not be completed.')
          .toString();
    }
    if (error.response == null) {
      return 'Connection unavailable. Reconnect to load or reconcile this count.';
    }
  }
  return error.toString();
}

String newStocktakeId() {
  final bytes = List.generate(16, (_) => Random.secure().nextInt(256));
  bytes[6] = (bytes[6] & 15) | 64;
  bytes[8] = (bytes[8] & 63) | 128;
  final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
}

class StocktakeRepository {
  StocktakeRepository(this.dio, [this.offline]);
  final OfflineCountSync? offline;
  Future<dynamic> read(String path, {Map<String, dynamic>? query}) async =>
      offline != null
          ? offline!.cachedGet(path, query: query)
          : (await dio.get(path, queryParameters: query)).data;
  final Dio dio;
  Future<List<Map<String, dynamic>>> locations(String venue) async =>
      objects(await read('/stocktakes/locations', query: {'venueId': venue}));
  Future<Map<String, dynamic>> expectedStock(String locationId) async =>
      object(await read('/stocktakes/expected', query: {'locationId': locationId}));
  Future<List<Map<String, dynamic>>> stockOnHand(String venueId) async =>
      objects(
        await read('/stocktakes/stock-on-hand', query: {'venueId': venueId}),
      );
  Future<List<Map<String, dynamic>>> shiftTemplates(String venue) async =>
      objects(
        await read('/stocktakes/shift-templates', query: {'venueId': venue}),
      );
  Future<List<Map<String, dynamic>>> shifts(String venue) async =>
      objects(await read('/stocktakes/shifts', query: {'venueId': venue}));
  Future<Map<String, dynamic>> detail(String id) async =>
      object(await read('/stocktakes/shifts/$id'));
  Future<List<Map<String, dynamic>>> devices(String venue) async => objects(
        await read('/devices'),
      ).where((d) => d['venueId'] == venue).toList();
  Future<List<Map<String, dynamic>>> bottles(String venue) async =>
      objects(await read('/bottles', query: {'venueId': venue}));
  Future<List<Map<String, dynamic>>> products() async =>
      objects(await read('/products'));
  Future<String> start(
    String location,
    String device,
    String name, {
    String? shiftTemplateId,
  }) async =>
      (await dio.post(
        '/stocktakes/shifts',
        data: {
          'locationId': location,
          'deviceId': device,
          'name': name,
          if (shiftTemplateId != null) 'shiftTemplateId': shiftTemplateId,
        },
      ))
          .data['id'] as String;
  Future<bool> simulatorAvailable() async =>
      (await dio.get('/stocktakes/capabilities')).data['simulator'] == true;

  Future<void> registerBluetoothStation(
    String venue,
    String identifier,
    String name,
  ) =>
      command('bluetooth-stations', {
        'venueId': venue,
        'bluetoothIdentifier': identifier,
        'name': name,
      });

  Future<void> createTestStation(String venue) =>
      command('test-station', venue);

  Future<void> command(String path, [dynamic body]) async {
    await dio.post(
      '/stocktakes/$path',
      data: body is String ? jsonEncode(body) : body ?? <String, dynamic>{},
    );
  }

  Future<void> assign(String bottleId, String location, double? tare,
      {bool preserveTare = false}) async {
    await dio.put(
      '/stocktakes/bottles/$bottleId/location',
      data: {
        'locationId': location,
        'tareWeightG': tare,
        'preserveTare': preserveTare
      },
    );
  }

  Future<List<Map<String, dynamic>>> tareHistory(String bottleId) async =>
      objects(
          (await dio.get('/stocktakes/bottles/$bottleId/tare-history')).data);

  Future<void> recordTare(String bottleId, Map<String, dynamic> payload) async {
    await dio.post('/stocktakes/bottles/$bottleId/tare', data: payload);
  }

  Future<void> recordProductTare(
    String productId,
    Map<String, dynamic> payload,
  ) async {
    await dio.post('/stocktakes/products/$productId/tare', data: payload);
  }

  Future<void> recordSealedCount(
    String sessionId,
    String productId,
    int quantity, {
    String? reason,
    String? photoBase64,
    String? photoContentType,
    bool clearPhoto = false,
  }) async {
    await dio.post(
      '/stocktakes/sessions/$sessionId/sealed',
      data: {
        'productId': productId,
        'quantity': quantity,
        if (reason != null && reason.trim().isNotEmpty) 'reason': reason.trim(),
        if (photoBase64 != null && photoBase64.isNotEmpty)
          'photoBase64': photoBase64,
        if (photoContentType != null && photoContentType.isNotEmpty)
          'photoContentType': photoContentType,
        if (clearPhoto) 'clearPhoto': true,
      },
    );
  }

  Future<Uint8List> entryPhoto(String entryId) async {
    final res = await dio.get<List<int>>(
      '/stocktakes/entries/$entryId/photo',
      options: Options(responseType: ResponseType.bytes),
    );
    return Uint8List.fromList(res.data ?? const <int>[]);
  }

  Future<void> confirmProductEmpty(
    String sessionId,
    String productId, {
    String? reason,
  }) async {
    await dio.post(
      '/stocktakes/sessions/$sessionId/confirm-empty',
      data: {'productId': productId, if (reason != null) 'reason': reason},
    );
  }

  Future<void> recordProductManualWeight(
    String sessionId,
    String productId,
    double weightG,
    String reason, {
    double accessoryOffsetG = 0,
  }) async {
    await dio.post(
      '/stocktakes/sessions/$sessionId/product-manual',
      data: {
        'productId': productId,
        'weightG': weightG,
        'reason': reason,
        'accessoryOffsetG': accessoryOffsetG,
      },
    );
  }

  Future<void> deleteProductEntry(String sessionId, String entryId) async {
    await dio.delete('/stocktakes/sessions/$sessionId/entries/$entryId');
  }

  Future<void> deviceKind(String id, String kind) async {
    await dio.put('/devices/$id/kind', data: {'kind': kind});
  }
}

final stocktakeRepositoryProvider = Provider(
  (ref) => StocktakeRepository(
    ref.watch(dioProvider),
    ref.watch(offlineCountSyncProvider.notifier),
  ),
);
