import '../utils/token_role.dart';
import 'dart:convert';
import '../../features/auth/domain/session_policy.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

class SecureStorage {
  SecureStorage._()
    : _storage = const FlutterSecureStorage(
        iOptions: IOSOptions(
          accessibility: KeychainAccessibility.unlocked_this_device,
        ),
      );
  static final SecureStorage instance = SecureStorage._();

  final FlutterSecureStorage _storage;

  static const _accessTokenKey = 'access_token';
  static const _refreshTokenKey = 'refresh_token';
  static const _roleKey = 'role';

  Future<void> saveTokens({
    required String accessToken,
    required String refreshToken,
    required String role,
  }) async {
    await Future.wait([
      _storage.write(key: _accessTokenKey, value: accessToken),
      _storage.write(key: _refreshTokenKey, value: refreshToken),
      _storage.write(key: _roleKey, value: role),
    ]);
  }

  Future<void> saveSession(Map<String, dynamic> data) async {
    SessionPolicy.instance.apply(data);
    await _storage.write(
      key: 'session_limits',
      value: jsonEncode(SessionPolicy.instance.snapshot),
    );
  }

  Future<void> persistSessionActivity() => _storage.write(
    key: 'session_limits',
    value: jsonEncode(SessionPolicy.instance.snapshot),
  );

  Future<bool> restoreSession() async {
    try {
      final raw = await _storage.read(key: 'session_limits');
      if (raw == null) return false;
      SessionPolicy.instance.apply(
        Map<String, dynamic>.from(jsonDecode(raw) as Map),
        restored: true,
      );
      return SessionPolicy.instance.active;
    } catch (_) {
      return false;
    }
  }

  Future<String?> getAccessToken() => _storage.read(key: _accessTokenKey);
  Future<String?> getRefreshToken() => _storage.read(key: _refreshTokenKey);
  Future<String?> getRole() => _storage.read(key: _roleKey);

  // Synchronous role cache — populated at startup for router redirect guard
  String? _cachedRole;

  String? get cachedRole => _cachedRole;

  Future<void> loadCache() async {
    final token = await _storage.read(key: _accessTokenKey);
    _cachedRole = token == null ? null : tokenRole(token);
    if (_cachedRole != null)
      await _storage.write(key: _roleKey, value: _cachedRole);
  }

  Future<void> updateAccessToken(String token) async {
    await _storage.write(key: _accessTokenKey, value: token);
  }

  Future<String?> readScaleSecret(String key) => _storage.read(key: key);
  Future<void> writeScaleSecret(String key, String value) =>
      _storage.write(key: key, value: value);

  Future<void> clear() async {
    _cachedRole = null;
    SessionPolicy.instance.clear();
    await _storage.deleteAll();
  }
}
