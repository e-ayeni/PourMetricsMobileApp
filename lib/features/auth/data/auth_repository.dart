import '../../../core/utils/token_role.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/constants/api_constants.dart';
import '../../../core/providers/dio_provider.dart';
import '../../../core/storage/secure_storage.dart';

class AuthRepository {
  AuthRepository(this._dio);

  final Dio _dio;

  Future<void> login(String email, String password) async {
    final response = await _dio.post(
      ApiConstants.login,
      data: {'email': email, 'password': password},
    );
    final data = response.data as Map<String, dynamic>;
    await SecureStorage.instance.saveSession(
      Map<String, dynamic>.from(data['session'] as Map),
    );
    final role = _extractRole(data['accessToken'] as String);
    await SecureStorage.instance.saveTokens(
      accessToken: data['accessToken'] as String,
      refreshToken: data['refreshToken'] as String,
      role: role,
    );
  }

  Future<void> logout() async {
    final token = await SecureStorage.instance.getRefreshToken();
    await SecureStorage.instance.clear();
    try {
      await _dio.post(ApiConstants.logout, data: {'refreshToken': token});
    } catch (_) {
      // Best-effort — clear storage regardless
    } finally {
      await SecureStorage.instance.clear();
    }
  }

  String _extractRole(String token) => tokenRole(token);
}

final authRepositoryProvider = Provider<AuthRepository>(
  (ref) => AuthRepository(ref.watch(dioProvider)),
);
