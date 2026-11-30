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
  String venueId,
) async {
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
    return LefuConfiguration(
      appKey: data['appKey'] as String,
      appSecret: data['appSecret'] as String,
      configContent: data['configContent'] as String,
    );
  } on DioException catch (error) {
    if ([401, 403].contains(error.response?.statusCode)) {
      throw StateError(
        'Sign in with an account that can count stock at this venue.',
      );
    }
    if (error.response?.statusCode == 503) {
      throw StateError(
        'Scale connection is awaiting backend configuration. Contact your administrator.',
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
