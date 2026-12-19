import 'features/auth/presentation/session_guard.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'core/config/firebase_config.dart';
import 'core/db/app_database.dart';
import 'core/router/app_router.dart';
import 'core/providers/theme_mode_provider.dart';
import 'core/theme/app_theme.dart';
import 'core/notifications/notification_controller.dart';
import 'core/notifications/notification_service.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  _registerFontLicences();

  // Eagerly open SQLite so the first cache read is fast.
  await AppDatabase.instance.pendingCount();

  // Initialise Firebase + push notifications from compile-time defines
  // (`--dart-define-from-file=firebase.env.json`). Guarded so builds without
  // Firebase config still launch cleanly with push disabled.
  var notificationsReady = false;
  final firebaseOptions = FirebaseConfig.currentPlatform;
  if (firebaseOptions != null) {
    try {
      await Firebase.initializeApp(options: firebaseOptions);
      FirebaseMessaging.onBackgroundMessage(firebaseMessagingBackgroundHandler);
      notificationsReady = true;
    } catch (e) {
      debugPrint('[Startup] Firebase init failed; notifications disabled: $e');
    }
  } else {
    debugPrint('[Startup] Firebase not configured; notifications disabled.');
  }

  runApp(
    ProviderScope(
      child: PourMetricsApp(notificationsReady: notificationsReady),
    ),
  );
}

class PourMetricsApp extends ConsumerStatefulWidget {
  const PourMetricsApp({super.key, this.notificationsReady = false});

  final bool notificationsReady;

  @override
  ConsumerState<PourMetricsApp> createState() => _PourMetricsAppState();
}

class _PourMetricsAppState extends ConsumerState<PourMetricsApp> {
  @override
  void initState() {
    super.initState();
    if (widget.notificationsReady) {
      // Fire-and-forget; the controller handles auth timing + token refresh.
      ref.read(notificationControllerProvider).init();
    }
  }

  @override
  Widget build(BuildContext context) {
    final router = ref.watch(routerProvider);
    return MaterialApp.router(
      title: 'PourMetrics',
      builder: (context, child) =>
          SessionGuard(child: child ?? const SizedBox.shrink()),
      theme: AppTheme.light,
      darkTheme: AppTheme.dark,
      themeMode: ref.watch(themeModeProvider),
      routerConfig: router,
      debugShowCheckedModeBanner: false,
    );
  }
}

/// The bundled fonts are under the SIL Open Font License; list them on the
/// app's licence page.
void _registerFontLicences() {
  const fonts = {
    'DM Sans': 'dmsans',
    'Space Grotesk': 'spacegrotesk',
    'Cormorant Garamond': 'cormorantgaramond',
  };
  LicenseRegistry.addLicense(() async* {
    for (final entry in fonts.entries) {
      final text = await rootBundle
          .loadString('assets/fonts/licenses/${entry.value}-OFL.txt');
      yield LicenseEntryWithLineBreaks([entry.key], text);
    }
  });
}
