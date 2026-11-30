import 'dart:convert';
import 'dart:math';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/providers/dio_provider.dart';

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
      return 'Connection lost. Your accepted readings are saved on the server. Reconnect and refresh before continuing.';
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
  StocktakeRepository(this.dio);
  final Dio dio;
  Future<List<Map<String, dynamic>>> locations(String venue) async => objects(
    (await dio.get(
      '/stocktakes/locations',
      queryParameters: {'venueId': venue},
    )).data,
  );
  Future<List<Map<String, dynamic>>> shifts(String venue) async => objects(
    (await dio.get(
      '/stocktakes/shifts',
      queryParameters: {'venueId': venue},
    )).data,
  );
  Future<Map<String, dynamic>> detail(String id) async =>
      object((await dio.get('/stocktakes/shifts/$id')).data);
  Future<List<Map<String, dynamic>>> devices(String venue) async => objects(
    (await dio.get('/devices')).data,
  ).where((d) => d['venueId'] == venue).toList();
  Future<List<Map<String, dynamic>>> bottles(String venue) async => objects(
    (await dio.get('/bottles', queryParameters: {'venueId': venue})).data,
  );
  Future<List<Map<String, dynamic>>> products() async =>
      objects((await dio.get('/products')).data);
  Future<String> start(String location, String device, String name) async =>
      (await dio.post(
            '/stocktakes/shifts',
            data: {'locationId': location, 'deviceId': device, 'name': name},
          )).data['id']
          as String;
  Future<bool> simulatorAvailable() async =>
      (await dio.get('/stocktakes/capabilities')).data['simulator'] == true;

  Future<void> registerBluetoothStation(
    String venue,
    String identifier,
    String name,
  ) => command('bluetooth-stations', {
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

  Future<void> assign(String bottleId, String location, double? tare) async {
    await dio.put(
      '/stocktakes/bottles/$bottleId/location',
      data: {'locationId': location, 'tareWeightG': tare},
    );
  }

  Future<void> deviceKind(String id, String kind) async {
    await dio.put('/devices/$id/kind', data: {'kind': kind});
  }
}

final stocktakeRepositoryProvider = Provider(
  (ref) => StocktakeRepository(ref.watch(dioProvider)),
);
