import 'dart:convert';
import 'dart:typed_data';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pour_metrics_mobile_app/features/scales/lefu_configuration.dart';

class ConfigurationAdapter implements HttpClientAdapter {
  final requests = <RequestOptions>[];
  int status = 200;
  bool offline = false;
  dynamic payload = {
    'appKey': 'sdk-key',
    'appSecret': 'sdk-secret',
    'configContent': 'sdk-config',
  };
  @override
  Future<ResponseBody> fetch(
    RequestOptions request,
    Stream<Uint8List>? stream,
    Future<void>? cancel,
  ) async {
    requests.add(request);
    if (offline)
      throw DioException(
          requestOptions: request, type: DioExceptionType.connectionError);
    return ResponseBody.fromString(
      jsonEncode(payload),
      status,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  test(
    'configuration retrieval uses the authenticated client, venue and no-cache request',
    () async {
      final adapter = ConfigurationAdapter();
      final dio = Dio(
        BaseOptions(
          baseUrl: 'https://api.test/api/v1',
          headers: {'Authorization': 'Bearer test-user-token'},
        ),
      )..httpClientAdapter = adapter;
      final result = await fetchLefuConfiguration(dio, 'venue-1');
      expect(result.appSecret, 'sdk-secret');
      expect(result.configContent, 'sdk-config');
      final request = adapter.requests.single;
      expect(request.path, '/stocktakes/bluetooth-configuration');
      expect(request.queryParameters, {'venueId': 'venue-1'});
      expect(request.headers['Authorization'], 'Bearer test-user-token');
      expect(request.headers['Cache-Control'], 'no-store');
      expect(request.followRedirects, false);
      expect(result.toString().contains(result.appSecret), false);
    },
  );
  test(
    'configuration retrieval refuses cleartext HTTP before sending a request',
    () async {
      final adapter = ConfigurationAdapter();
      final dio = Dio(BaseOptions(baseUrl: 'http://api.test/api/v1'))
        ..httpClientAdapter = adapter;
      await expectLater(
        fetchLefuConfiguration(dio, 'venue-1'),
        throwsStateError,
      );
      expect(adapter.requests, isEmpty);
    },
  );
  test(
    'errors and malformed responses never expose configuration content',
    () async {
      final adapter = ConfigurationAdapter();
      final dio = Dio(BaseOptions(baseUrl: 'https://api.test/api/v1'))
        ..httpClientAdapter = adapter;
      for (final status in [200, 401, 403, 503, 500, 302]) {
        adapter.status = status;
        adapter.payload = {'appSecret': 'sensitive-response-content'};
        await expectLater(
          fetchLefuConfiguration(dio, 'venue-1'),
          throwsA(
            isA<StateError>().having(
              (e) => e.toString().contains('sensitive-response-content'),
              'credential text in error',
              false,
            ),
          ),
        );
      }
    },
  );
  test(
      'cached SDK configuration is only a network fallback, never an authorization bypass',
      () async {
    final adapter = ConfigurationAdapter()..offline = true;
    final dio = Dio(BaseOptions(baseUrl: 'https://api.test/api/v1'))
      ..httpClientAdapter = adapter;
    var reads = 0;
    Future<LefuConfiguration?> cached() async {
      reads++;
      return const LefuConfiguration(
          appKey: 'cached-key',
          appSecret: 'cached-secret',
          configContent: 'cached-config');
    }

    final result =
        await fetchLefuConfiguration(dio, 'venue', offlineFallback: cached);
    expect(result.appKey, 'cached-key');
    expect(reads, 1);
    adapter.offline = false;
    adapter.status = 403;
    await expectLater(
        fetchLefuConfiguration(dio, 'venue', offlineFallback: cached),
        throwsStateError);
    expect(reads, 1);
  });
}
