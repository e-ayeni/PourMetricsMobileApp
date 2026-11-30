import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../network/dio_client.dart';
import 'venue_scope_provider.dart';

final dioProvider = Provider<Dio>((ref) {
  final dio = createDioClient();
  final scope = ref.watch(venueScopeProvider);
  dio.interceptors.add(
    InterceptorsWrapper(
      onRequest: (request, handler) {
        if (scope.venueId != null &&
            !request.queryParameters.containsKey('venueId') &&
            [
              '/analytics',
              '/reports',
              '/pours',
              '/alerts',
            ].any((p) => request.path == p || request.path.startsWith('$p/'))) {
          request.queryParameters['venueId'] = scope.venueId;
        }
        handler.next(request);
      },
    ),
  );
  return dio;
});
