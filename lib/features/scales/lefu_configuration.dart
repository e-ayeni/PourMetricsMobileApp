import 'package:flutter/foundation.dart';
import 'dart:convert';
import '../../core/storage/secure_storage.dart';
import '../stocktaking/data/offline_count_sync.dart';
import 'package:dio/dio.dart';

class LefuConfiguration {
  const LefuConfiguration({
    required this.appKey,
    required this.appSecret,
    required this.configContent,
  });
  final String appKey, appSecret, configContent;

  @override
  String toString() => 'LeFu configuration [redacted]';
}

Future<LefuConfiguration> fetchLefuConfiguration(
  Dio dio,
  String venueId, {
  Future<LefuConfiguration?> Function()? offlineFallback,
  Future<void> Function(LefuConfiguration)? onLoaded,
}) async {
  if (Uri.parse(dio.options.baseUrl).scheme != 'https') {
    throw StateError(
      'A secure HTTPS connection is required to connect your scale.',
    );
  }
  try {
    final response = await dio.get(
      '/stocktakes/bluetooth-configuration',
      queryParameters: {'venueId': venueId},
      options: Options(
        followRedirects: false,
        headers: {'Cache-Control': 'no-store'},
      ),
    );
    final data = response.data;
    if (data is! Map ||
        data['appKey'] is! String ||
        data['appSecret'] is! String ||
        data['configContent'] is! String ||
        (data['appKey'] as String).isEmpty ||
        (data['appSecret'] as String).isEmpty ||
        (data['configContent'] as String).isEmpty) {
      throw const FormatException();
    }
    final loaded = LefuConfiguration(
      appKey: data['appKey'] as String,
      appSecret: data['appSecret'] as String,
      configContent: data['configContent'] as String,
    );
    if (onLoaded != null) await onLoaded(loaded);
    return loaded;
  } on DioException catch (error) {
    if (error.response == null && offlineFallback != null) {
      final cached = await offlineFallback();
      if (cached != null) return cached;
    }
    if ([401, 403].contains(error.response?.statusCode)) {
      throw StateError(
        'Sign in with an account that can count stock at this venue.',
      );
    }
    if (error.response?.statusCode == 503) {
      throw StateError(
        'Scale setup is incomplete: your administrator must add the LeFu keys and the downloaded device configuration covering this scale.',
      );
    }
    throw StateError(
      'Could not retrieve scale configuration. Check your connection and try again.',
    );
  } catch (_) {
    // Never display or log a response body containing the SDK credentials.
    throw StateError(
      'The scale configuration could not be loaded. Contact your administrator.',
    );
  }
}

LefuConfiguration? debugLefuConfiguration({
  required bool debug,
  required bool enabled,
  required String appKey,
  required String appSecret,
  required String configContent,
}) {
  if (!debug || !enabled) return null;
  if (appKey.isEmpty || appSecret.isEmpty || configContent.isEmpty) {
    throw StateError('Complete the local LeFu test configuration.');
  }
  return LefuConfiguration(
    appKey: appKey,
    appSecret: appSecret,
    configContent: configContent,
  );
}

Future<LefuConfiguration> loadLefuConfiguration(Dio dio, String venue) async {
  if (kDebugMode) {
    final local = debugLefuConfiguration(
      debug: kDebugMode,
      enabled: const bool.fromEnvironment('LEFU_LOCAL_TEST'),
      appKey: const String.fromEnvironment('LEFU_APP_KEY'),
      appSecret: const String.fromEnvironment('LEFU_APP_SECRET'),
      configContent: const String.fromEnvironment('LEFU_CONFIG_CONTENT'),
    );
    if (local != null) return local;
  }
  final token = await SecureStorage.instance.getAccessToken();
  final owner = offlineActorScope(dio.options.baseUrl, token);
  if (owner == null) throw StateError('Sign in before connecting the scale.');
  final key = 'lefu-count:$owner:$venue';
  return fetchLefuConfiguration(
    dio,
    venue,
    onLoaded: (loaded) async {
      await SecureStorage.instance.writeScaleSecret(
        key,
        jsonEncode({
          'appKey': loaded.appKey,
          'appSecret': loaded.appSecret,
          'configContent': loaded.configContent,
          'expiresAt': DateTime.now()
              .toUtc()
              .add(const Duration(hours: 72))
              .toIso8601String(),
        }),
      );
    },
    offlineFallback: () async {
      try {
        final raw = await SecureStorage.instance.readScaleSecret(key);
        if (raw == null) return null;
        final data = jsonDecode(raw) as Map;
        if (!DateTime.now().toUtc().isBefore(
          DateTime.parse(data['expiresAt'] as String),
        )) {
          return null;
        }
        return LefuConfiguration(
          appKey: data['appKey'] as String,
          appSecret: data['appSecret'] as String,
          configContent: data['configContent'] as String,
        );
      } catch (_) {
        return null;
      }
    },
  );
}
