import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/providers/dio_provider.dart';
import '../../stocktaking/data/stocktake_repository.dart';

class CatalogueRepository {
  CatalogueRepository(this.dio);
  final Dio dio;
  Future<Map<String, dynamic>> search(String term, {int page = 1}) async =>
      object((await dio.get('/catalogue',
              queryParameters: {'search': term, 'page': page}))
          .data);
  Future<Map<String, dynamic>> get(String id) async =>
      object((await dio.get('/catalogue/$id')).data);
  Future<Map<String, dynamic>?> barcode(String code) async {
    try {
      return object(
          (await dio.get('/catalogue/barcode/${Uri.encodeComponent(code)}'))
              .data);
    } on DioException catch (e) {
      if (e.response?.statusCode == 404) return null;
      rethrow;
    }
  }

  Future<String> role() async =>
      (await dio.get('/users/me')).data['role'] as String;
}

final catalogueRepositoryProvider =
    Provider((ref) => CatalogueRepository(ref.watch(dioProvider)));
