import 'dart:convert';
import 'dart:io' show Platform;
import 'dart:ui';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import '../config/firebase_config.dart';

// ── Background message handler (top-level, required by FCM) ──────────────────

/// Must be a top-level function — FCM runs it in a background isolate.
@pragma('vm:entry-point')
Future<void> firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  final options = FirebaseConfig.currentPlatform;
  if (Firebase.apps.isEmpty && options != null) {
    await Firebase.initializeApp(options: options);
  }
  // When `message.notification` is present, Android/iOS display it automatically
  // in the system tray while backgrounded. Only show a local notification for
  // data-only pushes so we don't duplicate alerts.
  if (message.notification == null && message.data.isNotEmpty) {
    await NotificationService.instance.showLocal(
      title: message.data['title']?.toString() ?? 'PourMetrics Alert',
      body: message.data['body']?.toString() ?? '',
      payload: jsonEncode(message.data),
    );
  }
}

// ── Notification channel ──────────────────────────────────────────────────────

const _alertChannel = AndroidNotificationChannel(
  'pourmetrics_alerts',
  'PourMetrics Alerts',
  description: 'Oversize pours, after-hours events, and device warnings.',
  importance: Importance.high,
  playSound: true,
);

// ── Service ───────────────────────────────────────────────────────────────────

class NotificationService {
  NotificationService._();
  static final NotificationService instance = NotificationService._();

  final _localNotifications = FlutterLocalNotificationsPlugin();
  bool _initialised = false;

  /// The most recent FCM token, available after [initialise].
  String? latestToken;

  void Function(String token)? _onToken;

  /// Call once from main() after Firebase.initializeApp().
  Future<void> initialise({
    /// Called when the user taps a notification while the app is open or
    /// in the background. Use [payload] to navigate to the relevant screen.
    void Function(String? payload)? onTap,

    /// Called with the FCM token on first acquisition and on every refresh.
    /// Wire this to POST the token to the backend once authenticated.
    void Function(String token)? onToken,
  }) async {
    if (_initialised) return;
    _initialised = true;
    _onToken = onToken;

    // ── Local notifications setup ─────────────────────────────────────────
    const android = AndroidInitializationSettings('@drawable/ic_notification');
    const iOS = DarwinInitializationSettings(
      requestAlertPermission: true,
      requestBadgePermission: true,
      requestSoundPermission: true,
    );
    await _localNotifications.initialize(
      const InitializationSettings(android: android, iOS: iOS),
      onDidReceiveNotificationResponse: (details) =>
          onTap?.call(details.payload),
    );

    // Create high-importance channel on Android
    await _localNotifications
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >()
        ?.createNotificationChannel(_alertChannel);

    // ── FCM setup ─────────────────────────────────────────────────────────
    final messaging = FirebaseMessaging.instance;

    // Request permission (iOS + Android 13+)
    final settings = await messaging.requestPermission(
      alert: true,
      badge: true,
      sound: true,
    );
    if (settings.authorizationStatus == AuthorizationStatus.denied) {
      debugPrint('[Notifications] Permission denied');
      return;
    }

    if (Platform.isIOS) {
      await messaging.setForegroundNotificationPresentationOptions(
        alert: true,
        badge: true,
        sound: true,
      );
    }

    // Foreground messages — on iOS, setForegroundNotificationPresentationOptions
    // displays notification payloads natively; on Android, show via local plugin.
    FirebaseMessaging.onMessage.listen((message) {
      if (Platform.isIOS && message.notification != null) return;
      showLocal(
        title:
            message.notification?.title ??
            message.data['title']?.toString() ??
            'PourMetrics Alert',
        body:
            message.notification?.body ??
            message.data['body']?.toString() ??
            '',
        payload: jsonEncode(message.data),
      );
    });

    // Notification tap while app is backgrounded
    FirebaseMessaging.onMessageOpenedApp.listen((message) {
      onTap?.call(jsonEncode(message.data));
    });

    // Notification tap that launched the app from terminated state
    final initialMessage = await messaging.getInitialMessage();
    if (initialMessage != null) {
      onTap?.call(jsonEncode(initialMessage.data));
    }

    // Re-register whenever FCM rotates the token.
    messaging.onTokenRefresh.listen((t) {
      latestToken = t;
      _onToken?.call(t);
    });

    // Acquire the token and surface it for backend registration.
    try {
      if (Platform.isIOS && await messaging.getAPNSToken() == null) {
        // APNs token can lag slightly behind permission grant on first launch.
        await Future<void>.delayed(const Duration(seconds: 2));
      }
      final token = await messaging.getToken();
      if (token != null) {
        latestToken = token;
        _onToken?.call(token);
      }
    } catch (e) {
      debugPrint('[Notifications] FCM token fetch failed: $e');
    }
  }

  /// Shows an immediate local notification (used for foreground + data-only pushes).
  Future<void> showLocal({
    required String title,
    required String body,
    String? payload,
    int id = 0,
  }) async {
    await _localNotifications.show(
      id,
      title,
      body,
      NotificationDetails(
        android: AndroidNotificationDetails(
          _alertChannel.id,
          _alertChannel.name,
          channelDescription: _alertChannel.description,
          importance: Importance.high,
          priority: Priority.high,
          icon: '@drawable/ic_notification',
          color: const Color(0xFFC17D2B),
        ),
        iOS: const DarwinNotificationDetails(
          presentAlert: true,
          presentBadge: true,
          presentSound: true,
        ),
      ),
      payload: payload,
    );
  }
}
