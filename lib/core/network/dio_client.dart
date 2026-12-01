import 'package:dio/dio.dart';
import '../constants/api_constants.dart';
import '../storage/secure_storage.dart';
import '../../features/auth/domain/session_policy.dart';

Dio createDioClient() {
  final dio = Dio(
    BaseOptions(
      baseUrl: ApiConstants.baseUrl,
      connectTimeout: const Duration(seconds: 15),
      receiveTimeout: const Duration(seconds: 30),
      headers: {
        'Content-Type': 'application/json',
        'X-PourMetrics-Client': 'mobile',
      },
    ),
  );
  dio.interceptors.add(_AuthInterceptor());
  return dio;
}

class _AuthInterceptor extends QueuedInterceptorsWrapper {
  final Dio _plain = Dio(
    BaseOptions(
      baseUrl: ApiConstants.baseUrl,
      connectTimeout: const Duration(seconds: 10),
      receiveTimeout: const Duration(seconds: 10),
      headers: {'X-PourMetrics-Client': 'mobile'},
    ),
  );
  bool authPath(String path) => [
    ApiConstants.login,
    ApiConstants.refresh,
    ApiConstants.logout,
  ].contains(path);
  @override
  Future<void> onRequest(
    RequestOptions options,
    RequestInterceptorHandler handler,
  ) async {
    if (!authPath(options.path) && SessionPolicy.instance.expired) {
      handler.reject(
        DioException(
          requestOptions: options,
          response: Response(requestOptions: options, statusCode: 401),
          type: DioExceptionType.badResponse,
        ),
      );
      return;
    }
    final token = await SecureStorage.instance.getAccessToken();
    if (token != null) options.headers['Authorization'] = 'Bearer $token';
    handler.next(options);
  }

  @override
  Future<void> onError(
    DioException error,
    ErrorInterceptorHandler handler,
  ) async {
    if (error.response?.statusCode != 401 ||
        authPath(error.requestOptions.path)) {
      handler.next(error);
      return;
    }
    if (SessionPolicy.instance.expired) {
      handler.next(error);
      return;
    }
    final refresh = await SecureStorage.instance.getRefreshToken();
    if (refresh == null) {
      SessionPolicy.instance.expire();
      handler.next(error);
      return;
    }
    try {
      var access = await SecureStorage.instance.getAccessToken();
      // Queued failures may already have been refreshed by the previous request.
      if (error.requestOptions.headers['Authorization'] == 'Bearer $access') {
        final response = await _plain.post(
          ApiConstants.refresh,
          data: {'refreshToken': refresh},
        );
        if (await SecureStorage.instance.getRefreshToken() != refresh) {
          handler.next(error);
          return;
        }
        final data = Map<String, dynamic>.from(response.data as Map);
        access = data['accessToken'] as String;
        final role = await SecureStorage.instance.getRole() ?? 'Viewer';
        await SecureStorage.instance.saveTokens(
          accessToken: access,
          refreshToken: data['refreshToken'] as String,
          role: role,
        );
        await SecureStorage.instance.saveSession(
          Map<String, dynamic>.from(data['session'] as Map),
        );
      }
      final request = error.requestOptions;
      request.headers['Authorization'] = 'Bearer $access';
      // A plain transport prevents recursive refresh/retry loops on another 401.
      handler.resolve(await _plain.fetch(request));
    } on DioException catch (failure) {
      // Network failure is not logout: queued stock evidence stays intact.
      if ([401, 403].contains(failure.response?.statusCode)) {
        SessionPolicy.instance.expire();
      }
      handler.next(error);
    } catch (_) {
      SessionPolicy.instance.expire();
      handler.next(error);
    }
  }
}
