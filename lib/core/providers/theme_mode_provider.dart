import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../db/app_database.dart';
import '../services/cache_store.dart';

/// Light, dark or follow the phone. Kept on the device (not in secure
/// storage, which is wiped at sign-out) so the choice survives a new login.
class ThemeModeNotifier extends Notifier<ThemeMode> {
  static const _key = 'pref.theme_mode';

  @override
  ThemeMode build() {
    _restore();
    return ThemeMode.system;
  }

  Future<void> _restore() async {
    try {
      final saved = await CacheStore.of(AppDatabase.instance).read(_key);
      final mode = ThemeMode.values.where((m) => m.name == saved).firstOrNull;
      if (mode != null && mode != state) state = mode;
    } catch (_) {
      // No local database (tests, first launch failure): follow the phone.
    }
  }

  Future<void> set(ThemeMode mode) async {
    state = mode;
    try {
      await CacheStore.of(AppDatabase.instance).write(_key, mode.name);
    } catch (_) {}
  }
}

final themeModeProvider =
    NotifierProvider<ThemeModeNotifier, ThemeMode>(ThemeModeNotifier.new);
