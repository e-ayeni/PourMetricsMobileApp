import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/providers/dio_provider.dart';
import '../../../core/db/db_provider.dart';
import '../../../core/services/cache_store.dart';
import '../../auth/providers/auth_provider.dart';
import '../../auth/domain/auth_state.dart';
import '../../stocktaking/providers/monitoring_provider.dart';
import '../../stocktaking/data/stocktake_repository.dart';

String receivingError(Object error) {
  if (error is DioException) {
    final body = error.response?.data;
    if (body is Map) {
      return (body['detail'] ??
              body['title'] ??
              body['message'] ??
              'Unable to complete receiving.')
          .toString();
    }
    if (error.response == null) {
      return 'Connection interrupted. Retry confirmation to check the receipt safely.';
    }
  }
  return 'Unable to complete receiving. Please try again.';
}

class ReceivingRepository {
  ReceivingRepository(this.dio, this.cache);
  final Dio dio;
  final CacheStore cache;
  Future<String> currentUserId() async =>
      (await dio.get('/users/me')).data['id'] as String;
  Future<Map<String, dynamic>> access(String venue) async => object(
        (await dio.get(
          '/receiving/access',
          queryParameters: {'venueId': venue},
        ))
            .data,
      );
  Future<List<Map<String, dynamic>>> locations(String venue) async => objects(
        (await dio.get(
          '/receiving/locations',
          queryParameters: {'venueId': venue},
        ))
            .data,
      );
  Future<List<Map<String, dynamic>>> products(
    String venue, {
    String? barcode,
    String? search,
  }) async =>
      objects(
        (await dio.get(
          '/receiving/products',
          queryParameters: {
            'venueId': venue,
            if (barcode != null) 'barcode': barcode,
            if (search != null) 'search': search,
          },
        ))
            .data,
      );
  Future<void> label(String venue, String code) async {
    await dio.get(
      '/receiving/label',
      queryParameters: {'venueId': venue, 'code': code},
    );
  }

  Future<List<Map<String, dynamic>>> deliveries(String venue) async => objects(
        (await dio.get(
          '/receiving/deliveries',
          queryParameters: {'venueId': venue},
        ))
            .data,
      );
  Future<List<Map<String, dynamic>>> users(String venue) async => objects(
        (await dio.get(
          '/receiving/users',
          queryParameters: {'venueId': venue},
        ))
            .data,
      );
  Future<void> permission(
    String venue,
    String user,
    bool receive,
    bool manage,
  ) async {
    await dio.put(
      '/receiving/venues/$venue/users/$user',
      data: {'canReceive': receive, 'canManagePermissions': manage},
    );
  }

  String _key(String user, String venue) => 'receiving:pending:$user:$venue';
  Future<Map<String, dynamic>?> pending(String user, String venue) async {
    final data = await cache.read(_key(user, venue));
    return data == null ? null : object(data);
  }

  Future<Map<String, dynamic>> confirm(
    String user,
    Map<String, dynamic> request,
  ) async {
    final venue = request['venueId'] as String;
    // Persist the exact command and identity before sending. A timeout or app restart
    // must never issue a second receipt identity for an uncertain submission.
    final existing = await pending(user, venue);
    final command = existing ?? request;
    await cache.write(_key(user, venue), command);
    try {
      final result = command['_operation'] == 'exception'
          ? await (() async {
              final e = object(
                (await dio.post(
                  '/receiving/exceptions',
                  data: {
                    'receipt': command,
                    'reason': command['_exceptionReason'],
                  },
                ))
                    .data,
              );
              return <String, dynamic>{
                'id': e['id'],
                'reference': command['reference'],
                'pendingApproval': true,
                'status': e['status'],
                'bottles': <dynamic>[],
              };
            })()
          : object((await dio.post('/receiving/receipts', data: command)).data);
      await cache.delete(_key(user, venue));
      return result;
    } on DioException catch (error) {
      // These responses guarantee that this attempt was rejected atomically.
      // Network errors and server errors retain the command for an identical retry.
      if ([400, 403, 409, 422].contains(error.response?.statusCode)) {
        await cache.delete(_key(user, venue));
      }
      rethrow;
    }
  }
}

final receivingRepositoryProvider = Provider(
  (ref) => ReceivingRepository(
    ref.watch(dioProvider),
    CacheStore.of(ref.watch(dbProvider)),
  ),
);
final receivingAccessProvider = FutureProvider<Map<String, dynamic>?>((
  ref,
) async {
  final auth = ref.watch(authProvider).valueOrNull;
  if (auth?.status != AuthStatus.authenticated) return null;
  final monitoring = await ref.watch(monitoringAccessProvider.future);
  if (monitoring?.venueId == null) return null;
  return ref.watch(receivingRepositoryProvider).access(monitoring!.venueId!);
});
