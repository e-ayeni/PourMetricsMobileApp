import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';

/// Firebase settings passed at build time via `--dart-define-from-file=firebase.env.json`
/// so no platform config files (`google-services.json` / `GoogleService-Info.plist`)
/// are required at build time.
///
/// Without these defines (e.g. unit tests or local dev), [currentPlatform]
/// returns null and push notifications stay disabled cleanly.
class FirebaseConfig {
  static const projectId = String.fromEnvironment('FIREBASE_PROJECT_ID');
  static const senderId = String.fromEnvironment('FIREBASE_SENDER_ID');
  static const storageBucket = String.fromEnvironment('FIREBASE_STORAGE_BUCKET');
  static const androidAppId = String.fromEnvironment('FIREBASE_ANDROID_APP_ID');
  static const androidApiKey = String.fromEnvironment('FIREBASE_ANDROID_API_KEY');
  static const iosAppId = String.fromEnvironment('FIREBASE_IOS_APP_ID');
  static const iosApiKey = String.fromEnvironment('FIREBASE_IOS_API_KEY');
  static const iosBundleId = String.fromEnvironment(
    'FIREBASE_IOS_BUNDLE_ID',
    defaultValue: 'uk.pourmetrics.app',
  );

  /// Options for this platform, or null when push isn't configured for it.
  static FirebaseOptions? get currentPlatform {
    if (kIsWeb || projectId.isEmpty || senderId.isEmpty) return null;
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        if (androidAppId.isEmpty || androidApiKey.isEmpty) return null;
        return const FirebaseOptions(
          apiKey: androidApiKey,
          appId: androidAppId,
          messagingSenderId: senderId,
          projectId: projectId,
          storageBucket: storageBucket,
        );
      case TargetPlatform.iOS:
        if (iosAppId.isEmpty || iosApiKey.isEmpty) return null;
        return const FirebaseOptions(
          apiKey: iosApiKey,
          appId: iosAppId,
          messagingSenderId: senderId,
          projectId: projectId,
          storageBucket: storageBucket,
          iosBundleId: iosBundleId,
        );
      default:
        return null;
    }
  }
}
