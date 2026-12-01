import 'dart:convert';
import 'package:dio/dio.dart';
import 'package:pour_metrics_mobile_app/features/stocktaking/data/offline_count_sync.dart';

class MemoryCounts implements CountPersistence {
  final values = <String, String>{};
  bool failWrites = false;
  @override
  Future<dynamic> read(String key) async =>
      values[key] == null ? null : jsonDecode(values[key]!);
  @override
  Future<void> write(String key, dynamic data) async {
    if (failWrites) throw StateError('Disk full');
    values[key] = jsonEncode(data);
  }
}

OfflineCountSync testCountSync([Dio? dio]) =>
    OfflineCountSync(dio ?? Dio(), MemoryCounts(), () async => 'test-owner',
        automatic: false);
