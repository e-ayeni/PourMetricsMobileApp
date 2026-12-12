import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:dio/dio.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/providers/dio_provider.dart';
import '../../../core/db/db_provider.dart';
import '../../../core/services/cache_store.dart';
import '../../../core/storage/secure_storage.dart';

bool transientCountError(Object error) =>
    error is DioException &&
    (error.response == null ||
        (error.response?.statusCode ?? 0) >= 500 ||
        [408, 429].contains(error.response?.statusCode));

String? offlineActorScope(String baseUrl, String? token) {
  if (token == null) return null;
  try {
    final claims =
        jsonDecode(
              utf8.decode(
                base64Url.decode(base64Url.normalize(token.split('.')[1])),
              ),
            )
            as Map;
    if (claims['sub'] == null || claims['orgId'] == null) return null;
    return base64Url.encode(
      utf8.encode(
        jsonEncode([
          baseUrl,
          claims['sub'],
          claims['orgId'],
          claims['act'],
          claims['imp'],
        ]),
      ),
    );
  } catch (_) {
    return null;
  }
}

abstract class CountPersistence {
  Future<dynamic> read(String key);
  Future<void> write(String key, dynamic data);
}

class SqliteCountPersistence implements CountPersistence {
  SqliteCountPersistence(this.cache);
  final CacheStore cache;
  @override
  Future<dynamic> read(String key) => cache.read(key);
  @override
  Future<void> write(String key, dynamic data) => cache.write(key, data);
}

/// One atomic SQLite document per authenticated principal. No credentials are persisted here.
class OfflineCountSync extends ChangeNotifier with WidgetsBindingObserver {
  OfflineCountSync(this.dio, this.store, this.actor, {bool automatic = true}) {
    if (automatic) {
      WidgetsBinding.instance.addObserver(this);
      _timer = Timer.periodic(
        const Duration(seconds: 10),
        (_) => unawaited(sync()),
      );
      unawaited(sync());
    }
  }
  final Dio dio;
  final CountPersistence store;
  final Future<String?> Function() actor;
  Timer? _timer;
  bool _syncing = false, _disposed = false;
  Future<void> _writes = Future.value();
  Future<T> _serial<T>(Future<T> Function() work) {
    final result = _writes.then((_) => work());
    _writes = result.then<void>((_) {}, onError: (Object _, StackTrace __) {});
    return result;
  }

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  Future<String> _scope() async =>
      await actor() ?? (throw StateError('Sign in to continue this count.'));
  Future<Map<String, dynamic>> _state(String scope) async =>
      Map<String, dynamic>.from(
        await store.read('count-queue:$scope') as Map? ??
            {'commands': <dynamic>[]},
      );
  Future<List<Map<String, dynamic>>> commands(String session) async {
    final s = await _state(await _scope());
    return (s['commands'] as List)
        .map((r) => Map<String, dynamic>.from(r as Map))
        .where((r) => r['sessionId'] == session)
        .toList();
  }

  Future<bool> hasUnsettled(String session) async => (await commands(
    session,
  )).any((r) => !['synced', 'discarded'].contains(r['status']));
  Future<void> saveAccepted(
    String session,
    Map<String, dynamic> payload,
    double quantityMl, {
    String? expectedOwner,
  }) => _serial(() async {
    final scope = await _scope();
    if (expectedOwner != null && expectedOwner != scope) {
      throw StateError('The operator changed. Reopen this count.');
    }
    final s = await _state(scope);
    final rows = List<dynamic>.from(s['commands'] as List);
    if (rows.any((r) => r['payload']['commandId'] == payload['commandId'])) {
      return;
    }
    rows.add({
      'sessionId': session,
      'payload': payload,
      'quantityMl': quantityMl,
      'status': 'awaitingRemoval',
    });
    s['commands'] = rows;
    await store.write(
      'count-queue:$scope',
      s,
    ); // Acceptance becomes visible only after this commit.
    _changed();
  });
  String _newId() {
    final bytes = List.generate(16, (_) => Random.secure().nextInt(256));
    bytes[6] = (bytes[6] & 15) | 64;
    bytes[8] = (bytes[8] & 63) | 128;
    final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
  }

  Future<void> saveSealedCount({
    required String sessionId,
    required String productId,
    required String productName,
    required double bottleVolumeMl,
    required int quantity,
    String? reason,
    String? photoBase64,
    String? photoContentType,
    bool clearPhoto = false,
  }) async {
    await _serial(() async {
      final scope = await _scope();
      final s = await _state(scope);
      final rows = List<dynamic>.from(s['commands'] as List);
      rows.removeWhere(
        (r) =>
            r['kind'] == 'sealed' &&
            r['sessionId'] == sessionId &&
            (r['payload'] as Map?)?['productId'] == productId &&
            r['status'] != 'synced',
      );
      rows.add({
        'kind': 'sealed',
        'sessionId': sessionId,
        'payload': {
          'commandId': _newId(),
          'productId': productId,
          'productName': productName,
          'quantity': quantity,
          if (reason != null && reason.trim().isNotEmpty)
            'reason': reason.trim(),
          if (photoBase64 != null && photoBase64.isNotEmpty)
            'photoBase64': photoBase64,
          if (photoContentType != null && photoContentType.isNotEmpty)
            'photoContentType': photoContentType,
          if (clearPhoto) 'clearPhoto': true,
        },
        'quantityMl': quantity * bottleVolumeMl,
        'status': 'pending',
      });
      s['commands'] = rows;
      await store.write('count-queue:$scope', s);
      _changed();
    });
    await sync();
  }

  Future<void> removed(String command, Map<String, dynamic> sample) =>
      _serial(() async {
        final scope = await _scope();
        final s = await _state(scope);
        for (final row in s['commands'] as List) {
          if (row['payload']['commandId'] == command &&
              row['status'] == 'awaitingRemoval') {
            row['payload']['emptyAfter'] = sample;
            row['status'] = 'pending';
          }
        }
        await store.write('count-queue:$scope', s);
        _changed();
      });
  Future<void> reviewKeepingServer(String commandId, String reason) async {
    if (reason.trim().isEmpty) throw StateError('An explanation is required.');
    await _serial(() async {
      final scope = await _scope();
      final state = await _state(scope);
      for (final row in state['commands'] as List) {
        if (row['payload']['commandId'] == commandId &&
            row['status'] == 'blocked') {
          row['status'] = 'reviewPending';
          row['reviewReason'] = reason.trim();
        }
      }
      await store.write('count-queue:$scope', state);
      _changed();
    });
    await sync();
  }

  Future<void> retryBlocked(String commandId) async {
    await _serial(() async {
      final scope = await _scope();
      final state = await _state(scope);
      for (final row in state['commands'] as List) {
        if (row['payload']['commandId'] == commandId &&
            row['status'] == 'blocked') {
          row['status'] = 'pending';
        }
      }
      await store.write('count-queue:$scope', state);
      _changed();
    });
    await sync();
  }

  Future<void>? _syncWork;
  Future<void> sync() =>
      _syncWork ??= _drain().whenComplete(() => _syncWork = null);
  Future<void> _drain() async {
    if (_syncing || _disposed) return;
    _syncing = true;
    try {
      final scope = await actor();
      if (scope == null) return;
      final s = await _state(scope);
      final blockedBottles = <String>{};
      for (final raw in s['commands'] as List) {
        final row = Map<String, dynamic>.from(raw as Map),
            payload = Map<String, dynamic>.from(row['payload'] as Map);
        final isSealed = row['kind'] == 'sealed';
        final isProductMode =
            !isSealed &&
            payload['productId'] != null &&
            payload['bottleId'] == '00000000-0000-0000-0000-000000000000';
        final bottle = isSealed
            ? '${row['sessionId']}:sealed:${payload['productId']}'
            : isProductMode
            ? '${row['sessionId']}:cmd:${payload['commandId']}'
            : '${row['sessionId']}:${payload['bottleId']}';
        if (row['status'] == 'blocked' || row['status'] == 'awaitingRemoval') {
          blockedBottles.add(bottle);
        }
        if (!['pending', 'reviewPending'].contains(row['status']) ||
            blockedBottles.contains(bottle)) {
          continue;
        }
        if (await actor() != scope) return;
        final review = row['status'] == 'reviewPending';
        String status = review ? 'discarded' : 'synced';
        String? issue;
        try {
          if (isSealed) {
            await dio.post(
              '/stocktakes/sessions/${row['sessionId']}/sealed',
              data: {
                'productId': payload['productId'],
                'quantity': payload['quantity'],
                if (payload['reason'] != null) 'reason': payload['reason'],
                if (payload['photoBase64'] != null)
                  'photoBase64': payload['photoBase64'],
                if (payload['photoContentType'] != null)
                  'photoContentType': payload['photoContentType'],
                if (payload['clearPhoto'] == true) 'clearPhoto': true,
              },
            );
          } else {
            await dio.post(
              '/stocktakes/sessions/${row['sessionId']}/${review ? 'offline-review' : 'offline-accept'}',
              data: review
                  ? {'command': payload, 'reason': row['reviewReason']}
                  : payload,
            );
          }
        } catch (e) {
          if (transientCountError(e)) return;
          if (e is DioException &&
              [401, 403].contains(e.response?.statusCode)) {
            return;
          }
          status = 'blocked';
          blockedBottles.add(bottle);
          final body = e is DioException ? e.response?.data : null;
          issue = body is Map
              ? (body['title'] ??
                        body['detail'] ??
                        'This reading needs review.')
                    .toString()
              : 'This reading needs review before the count can be finalised.';
        }
        await _serial(() async {
          final current = await _state(scope);
          for (final r in current['commands'] as List) {
            if (r['payload']['commandId'] == payload['commandId']) {
              r['status'] = status;
              r['issue'] = issue;
            }
          }
          await store.write('count-queue:$scope', current);
          _changed();
        });
      }
    } catch (_) {
      // Preserve durable evidence on storage/auth/network failures and retry later.
    } finally {
      _syncing = false;
    }
  }

  DateTime? _retryReadsAfter;
  Future<dynamic> cachedGet(String path, {Map<String, dynamic>? query}) async {
    final scope = await _scope();
    final key = 'count-cache:$scope:$path:${jsonEncode(query ?? {})}';
    final cached = await store.read(key);
    if (cached != null &&
        _retryReadsAfter != null &&
        DateTime.now().isBefore(_retryReadsAfter!)) {
      return cached is Map ? {...cached, '_countOfflineCache': true} : cached;
    }
    final cancel = CancelToken();
    final timeout = Timer(
      const Duration(seconds: 3),
      () => cancel.cancel('Cache refresh timed out'),
    );
    try {
      final data = (await dio.get(
        path,
        queryParameters: query,
        cancelToken: cancel,
      )).data;
      await store.write(key, data);
      _retryReadsAfter = null;
      return data;
    } catch (e) {
      if (!transientCountError(e)) rethrow;
      _retryReadsAfter = DateTime.now().add(const Duration(seconds: 10));
      final data = cached;
      if (data == null) rethrow;
      return data is Map ? {...data, '_countOfflineCache': true} : data;
    } finally {
      timeout.cancel();
    }
  }

  Future<Map<String, dynamic>> prepare(
    String session, {
    bool refresh = false,
    bool? expectedQrTracking,
  }) async {
    final scope = await _scope(), key = 'count-context:$scope:$session';
    // Preserve the grant/base revisions while any accepted command still awaits reconciliation.
    final cached = await store.read(key);
    final cachedMap = cached is Map ? Map<String, dynamic>.from(cached) : null;
    final schemaStale =
        cachedMap != null &&
        (!cachedMap.containsKey('qrTrackingEnabled') ||
            (expectedQrTracking != null &&
                cachedMap['qrTrackingEnabled'] != expectedQrTracking) ||
            (cachedMap['qrTrackingEnabled'] == false &&
                cachedMap['products'] == null));
    if (cachedMap != null &&
        (await hasUnsettled(session) ||
            (!refresh &&
                !schemaStale &&
                DateTime.now().toUtc().isBefore(
                  DateTime.parse(cachedMap['expiresAt'] as String),
                )))) {
      return cachedMap;
    }
    try {
      final result = Map<String, dynamic>.from(
        (await dio.get('/stocktakes/sessions/$session/offline-context')).data
            as Map,
      );
      result['_ownerScope'] = scope;
      result['_clockOffsetMs'] = DateTime.parse(
        result['serverTime'] as String,
      ).difference(DateTime.now().toUtc()).inMilliseconds;
      await store.write(key, result);
      return result;
    } catch (e) {
      if (!transientCountError(e) || cached == null) rethrow;
      return Map<String, dynamic>.from(cached as Map);
    }
  }

  Future<Map<String, dynamic>> overlay(Map<String, dynamic> detail) async {
    final copy = Map<String, dynamic>.from(
      jsonDecode(jsonEncode(detail)) as Map,
    );
    for (final session in copy['sessions'] as List) {
      final rows = await commands(session['id'] as String);
      for (final command in rows.where(
        (r) =>
            r['status'] != 'discarded' &&
            (copy['_countOfflineCache'] == true || r['status'] != 'synced'),
      )) {
        final payload = command['payload'] as Map;
        if (command['kind'] == 'sealed') {
          final entries = session['entries'] as List;
          final productId = payload['productId'];
          final qty = (payload['quantity'] as num?)?.toInt() ?? 0;
          final existingSealed = entries
              .where(
                (e) =>
                    e['productId'] == productId &&
                    e['entryKind'] == 'SealedCount',
              )
              .firstOrNull;
          if (qty == 0) {
            if (existingSealed != null) entries.remove(existingSealed);
            continue;
          }
          final placeholders = entries
              .where(
                (e) =>
                    e['productId'] == productId &&
                    e['bottleId'] == null &&
                    (e['quantityMl'] == null ||
                        e['entryKind'] == 'ConfirmedEmpty') &&
                    (existingSealed == null ||
                        e['id'] != existingSealed['id']),
              )
              .toList();
          final expMl = placeholders
              .map((p) => p['expectedQuantityMl'])
              .where((v) => v != null)
              .firstOrNull;
          final expSealed = placeholders
              .map((p) => p['expectedSealedQuantity'])
              .where((v) => v != null)
              .firstOrNull;
          final expOpen = placeholders
              .map((p) => p['expectedOpenCount'])
              .where((v) => v != null)
              .firstOrNull;
          for (final p in placeholders) {
            entries.remove(p);
          }
          final nextHasPhoto = payload['photoBase64'] != null
              ? true
              : payload['clearPhoto'] == true
              ? false
              : (existingSealed?['hasPhoto'] == true);
          if (existingSealed != null) {
            existingSealed['sealedQuantity'] = qty;
            existingSealed['quantityMl'] = command['quantityMl'];
            existingSealed['source'] = 'SealedCountOffline';
            existingSealed['hasPhoto'] = nextHasPhoto;
            if (payload['reason'] != null) {
              existingSealed['exceptionReason'] = payload['reason'];
            }
            if (payload['photoBase64'] != null) {
              existingSealed['_localPhotoBase64'] = payload['photoBase64'];
            } else if (payload['clearPhoto'] == true) {
              existingSealed.remove('_localPhotoBase64');
            }
          } else {
            entries.add({
              'id': payload['commandId'],
              'bottleId': null,
              'productId': productId,
              'productName': payload['productName'] ?? 'Product',
              'tag': '',
              'quantityMl': command['quantityMl'],
              'source': 'SealedCountOffline',
              'entryKind': 'SealedCount',
              'sealedQuantity': qty,
              'unitSequence': 0,
              'expectedQuantityMl': expMl,
              'expectedSealedQuantity': expSealed,
              'expectedOpenCount': expOpen,
              'hasPhoto': nextHasPhoto,
              if (payload['reason'] != null)
                'exceptionReason': payload['reason'],
              if (payload['photoBase64'] != null)
                '_localPhotoBase64': payload['photoBase64'],
            });
          }
          continue;
        }
        final isProductMode =
            payload['productId'] != null &&
            payload['bottleId'] == '00000000-0000-0000-0000-000000000000';
        if (isProductMode) {
          final entries = session['entries'] as List;
          final placeholder = entries
              .where(
                (e) =>
                    e['productId'] == payload['productId'] &&
                    e['quantityMl'] == null,
              )
              .firstOrNull;
          if (placeholder != null) {
            placeholder['quantityMl'] = command['quantityMl'];
            placeholder['source'] = 'MobileBluetoothOffline';
            placeholder['entryKind'] = 'WeighedBottle';
          } else {
            entries.add({
              'id': payload['commandId'],
              'bottleId': null,
              'productId': payload['productId'],
              'productName': payload['productName'] ?? 'Product',
              'tag': '',
              'quantityMl': command['quantityMl'],
              'source': 'MobileBluetoothOffline',
              'entryKind': 'WeighedBottle',
              'unitSequence':
                  entries
                      .where(
                        (e) =>
                            e['productId'] == payload['productId'] &&
                            e['entryKind'] == 'WeighedBottle',
                      )
                      .length +
                  1,
            });
          }
        } else {
          for (final entry in session['entries'] as List) {
            if (entry['bottleId'] == payload['bottleId']) {
              entry['quantityMl'] = command['quantityMl'];
              entry['source'] = 'MobileBluetoothOffline';
            }
          }
        }
      }
    }
    return copy;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(sync());
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }
}

final offlineCountSyncProvider = ChangeNotifierProvider<OfflineCountSync>((
  ref,
) {
  final dio = ref.watch(dioProvider);
  final service = OfflineCountSync(
    dio,
    SqliteCountPersistence(CacheStore.of(ref.watch(dbProvider))),
    () async => offlineActorScope(
      dio.options.baseUrl,
      await SecureStorage.instance.getAccessToken(),
    ),
  );
  return service;
});
