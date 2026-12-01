import 'dart:async';
import '../domain/session_policy.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/storage/secure_storage.dart';
import '../data/auth_repository.dart';
import '../domain/auth_state.dart';

class AuthNotifier extends AsyncNotifier<AuthState> {
  @override
  Future<AuthState> build() async {
    void changed() {
      if (SessionPolicy.instance.expired &&
          state.valueOrNull?.isAuthenticated == true) {
        state = const AsyncData(AuthState(status: AuthStatus.unauthenticated));
        unawaited(ref.read(authRepositoryProvider).logout());
      }
    }

    SessionPolicy.instance.addListener(changed);
    ref.onDispose(() => SessionPolicy.instance.removeListener(changed));
    await SecureStorage.instance.loadCache();
    final role = SecureStorage.instance.cachedRole;
    if (role != null && await SecureStorage.instance.restoreSession()) {
      return AuthState(status: AuthStatus.authenticated, role: role);
    }
    await SecureStorage.instance.clear();
    return const AuthState(status: AuthStatus.unauthenticated);
  }

  Future<void> login(String email, String password) async {
    state = const AsyncLoading();
    state = await AsyncValue.guard(() async {
      await ref.read(authRepositoryProvider).login(email, password);
      await SecureStorage.instance.loadCache();
      final role = SecureStorage.instance.cachedRole ?? 'Viewer';
      return AuthState(status: AuthStatus.authenticated, role: role);
    });
  }

  Future<void> logout() async {
    final repository = ref.read(authRepositoryProvider);
    state = const AsyncData(AuthState(status: AuthStatus.unauthenticated));
    await repository.logout();
  }
}

final authProvider = AsyncNotifierProvider<AuthNotifier, AuthState>(
  AuthNotifier.new,
);
