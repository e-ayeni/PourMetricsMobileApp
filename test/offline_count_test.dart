import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:pour_metrics_mobile_app/core/db/app_database.dart';
import 'package:pour_metrics_mobile_app/core/services/cache_store.dart';
import 'package:pour_metrics_mobile_app/features/stocktaking/data/offline_count_sync.dart';
import 'package:pour_metrics_mobile_app/features/scales/offline_bluetooth_capture.dart';
import 'package:pour_metrics_mobile_app/features/scales/lefu_configuration.dart';
import 'bluetooth_scale_test.dart' show TestScale;
import 'helpers/count_support.dart';

class CountAdapter implements HttpClientAdapter {
  bool offline = true;
  int status = 200;
  final calls = <RequestOptions>[];
  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<Uint8List>? stream,
      Future<void>? cancel) async {
    calls.add(options);
    if (offline) {
      throw DioException(
          requestOptions: options, type: DioExceptionType.connectionError);
    }
    return ResponseBody.fromString('{}', status, headers: {
      Headers.contentTypeHeader: ['application/json']
    });
  }

  @override
  void close({bool force = false}) {}
}

Map<String, dynamic> context(DateTime at) => {
      'sessionId': 'session',
      'token': 'signed-context',
      'bluetoothIdentifier': 'SCALE-1',
      'serverTime': at.toIso8601String(),
      'expiresAt': at.add(const Duration(hours: 72)).toIso8601String(),
      '_clockOffsetMs': 0,
      '_ownerScope': 'owner',
      'bottles': [
        {
          'bottleId': 'bottle',
          'tag': 'PM-TEST-1',
          'productName': 'Test spirit',
          'tareG': 400,
          'density': 1,
          'bottleVolumeMl': 700
        }
      ]
    };
Map<String, dynamic> payload(String id) => {
      'commandId': id,
      'contextToken': 'context',
      'bottleId': 'bottle',
      'samples': []
    };

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
      'acceptance is durable before advancing; restart restores removal and retry preserves command',
      () async {
    final adapter = CountAdapter(), store = MemoryCounts();
    final dio = Dio(BaseOptions(baseUrl: 'https://test'))
      ..httpClientAdapter = adapter;
    final sync =
        OfflineCountSync(dio, store, () async => 'owner', automatic: false);
    final scale = TestScale();
    var clock = DateTime.now().toUtc();
    final prepared = context(clock);
    final capture = OfflineBluetoothCapture(
        context: prepared, scale: scale, sync: sync, clock: () => clock);
    scale.emit(0, clock);
    capture.begin(' pm-test-1 ');
    for (var i = 0; i < 4; i++) {
      clock = clock.add(const Duration(milliseconds: 500));
      scale.emit(900 + i * .1, clock);
    }
    expect(capture.canAccept, true);
    await capture.accept();
    expect(capture.awaitingRemoval, true);
    final first = (await sync.commands('session')).single;
    expect(first['status'], 'awaitingRemoval');
    expect(adapter.calls, isEmpty);
    capture.dispose();
    sync.dispose();
    final reopened =
        OfflineCountSync(dio, store, () async => 'owner', automatic: false);
    final restored = OfflineBluetoothCapture(
        context: prepared, scale: scale, sync: reopened, clock: () => clock);
    await restored.restore();
    expect(restored.awaitingRemoval, true);
    expect(() => restored.begin('PM-TEST-1'), throwsStateError);
    clock = clock.add(const Duration(milliseconds: 500));
    scale.lastReading = null;
    scale.emit(0, clock);
    await restored.confirmRemoval();
    await Future<void>.delayed(Duration.zero);
    await reopened.sync();
    final pending = (await reopened.commands('session')).single;
    expect(pending['payload']['commandId'], first['payload']['commandId']);
    expect(pending['payload']['samples'], first['payload']['samples']);
    expect(pending['payload']['emptyAfter'], isNotNull);
    adapter.offline = false;
    await reopened.sync();
    expect((await reopened.commands('session')).single['status'], 'synced');
    expect(await reopened.hasUnsettled('session'), false);
    restored.dispose();
    reopened.dispose();
    scale.dispose();
  });
  test(
      'unknown QR and no empty platform cannot arm; instability/overload and stale samples block acceptance',
      () async {
    final sync = testCountSync(), scale = TestScale();
    var now = DateTime.now().toUtc();
    final c = OfflineBluetoothCapture(
        context: context(now), scale: scale, sync: sync, clock: () => now);
    expect(() => c.begin('PM-TEST-1'), throwsStateError);
    scale.emit(0, now);
    expect(() => c.begin('5012345678901'), throwsStateError);
    c.begin('PM-TEST-1');
    for (final weight in [900.0, 901.0, 910.0, 900.0]) {
      now = now.add(const Duration(milliseconds: 500));
      scale.emit(weight, now);
    }
    expect(c.canAccept, false);
    scale.emit(900, now, overload: true);
    expect(c.canAccept, false);
    for (var i = 0; i < 4; i++) {
      now = now.add(const Duration(milliseconds: 500));
      scale.emit(900, now);
    }
    expect(c.canAccept, true);
    now = now.add(const Duration(seconds: 4));
    expect(c.canAccept, false);
    c.dispose();
    sync.dispose();
    scale.dispose();
  });
  test(
      'disk failure never acknowledges acceptance and account scopes do not leak commands',
      () async {
    final store = MemoryCounts();
    var actor = 'owner';
    final sync =
        OfflineCountSync(Dio(), store, () async => actor, automatic: false);
    store.failWrites = true;
    await expectLater(
        sync.saveAccepted('session', payload('id'), 500), throwsStateError);
    store.failWrites = false;
    expect(await sync.commands('session'), isEmpty);
    await sync.saveAccepted('session', payload('id'), 500,
        expectedOwner: 'owner');
    actor = 'other';
    expect(await sync.commands('session'), isEmpty);
    await expectLater(
        sync.saveAccepted('session', payload('wrong'), 500,
            expectedOwner: 'owner'),
        throwsStateError);
    actor = 'owner';
    expect((await sync.commands('session')).length, 1);
    sync.dispose();
  });
  test(
      'server conflict is retained and explicit keep-server review is durable and audited by endpoint',
      () async {
    final adapter = CountAdapter()
          ..offline = false
          ..status = 409,
        store = MemoryCounts();
    final dio = Dio(BaseOptions(baseUrl: 'https://test'))
      ..httpClientAdapter = adapter;
    final sync =
        OfflineCountSync(dio, store, () async => 'owner', automatic: false);
    await sync.saveAccepted('session', payload('id'), 500);
    await sync.removed('id', {'weightG': 0});
    await sync.sync();
    expect((await sync.commands('session')).single['status'], 'blocked');
    expect(await sync.hasUnsettled('session'), true);
    adapter.status = 200;
    await sync.reviewKeepingServer('id', 'Retain the corrected server count');
    expect((await sync.commands('session')).single['status'], 'discarded');
    expect(await sync.hasUnsettled('session'), false);
    expect(adapter.calls.last.path, endsWith('/offline-review'));
    expect(
        adapter.calls.last.data['reason'], 'Retain the corrected server count');
    sync.dispose();
  });
  test(
      'SQLite close and reopen preserves acceptance evidence before any upload',
      () async {
    sqfliteFfiInit();
    final directory = await Directory.systemTemp.createTemp('pm-count-test');
    final path = '${directory.path}/counts.db';
    var db = await databaseFactoryFfi.openDatabase(path);
    await db.execute(
        'CREATE TABLE response_cache(cache_key TEXT PRIMARY KEY,data_json TEXT NOT NULL,cached_at INTEGER NOT NULL)');
    var sync = OfflineCountSync(
        Dio(),
        SqliteCountPersistence(CacheStore.of(AppDatabase.forTesting(db))),
        () async => 'owner',
        automatic: false);
    await sync.saveAccepted('session', payload('durable-id'), 500);
    sync.dispose();
    await db.close();
    db = await databaseFactoryFfi.openDatabase(path);
    sync = OfflineCountSync(
        Dio(),
        SqliteCountPersistence(CacheStore.of(AppDatabase.forTesting(db))),
        () async => 'owner',
        automatic: false);
    final restored = (await sync.commands('session')).single;
    expect(restored['payload']['commandId'], 'durable-id');
    expect(restored['status'], 'awaitingRemoval');
    expect(restored['quantityMl'], 500);
    sync.dispose();
    await db.close();
    await directory.delete(recursive: true);
  });
  test(
      'debug credential override is opt-in and disabled for release; scope survives token refresh but isolates tenants',
      () {
    expect(
        debugLefuConfiguration(
            debug: false,
            enabled: true,
            appKey: 'key',
            appSecret: 'secret',
            configContent: 'config'),
        isNull);
    expect(
        debugLefuConfiguration(
            debug: true,
            enabled: false,
            appKey: '',
            appSecret: '',
            configContent: ''),
        isNull);
    expect(
        debugLefuConfiguration(
                debug: true,
                enabled: true,
                appKey: 'key',
                appSecret: 'secret',
                configContent: 'config')!
            .toString(),
        isNot(contains('secret')));
    String token(Map<String, dynamic> claims) =>
        'header.${base64Url.encode(utf8.encode(jsonEncode(claims)))}.signature';
    final first = offlineActorScope(
        'https://test', token({'sub': 'a', 'orgId': '1', 'exp': 1}));
    expect(
        offlineActorScope(
            'https://test', token({'sub': 'a', 'orgId': '1', 'exp': 2})),
        first);
    expect(offlineActorScope('https://test', token({'sub': 'a', 'orgId': '2'})),
        isNot(first));
  });
}
