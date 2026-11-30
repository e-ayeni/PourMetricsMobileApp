import 'dart:async';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pp_bluetooth_kit_flutter/channel/pp_bluetooth_kit_flutter_method_channel.dart';
import 'package:pp_bluetooth_kit_flutter/channel/pp_bluetooth_kit_flutter_platform_interface.dart';
import 'package:pp_bluetooth_kit_flutter/utils/pp_bluetooth_kit_logger.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'SDK initialization and configuration preserve inputs without logging them',
    () async {
      const key = 'sentinel-app-key-123';
      const secret = 'sentinel-app-secret-456';
      const config = 'sentinel-encrypted-device-configuration-789';
      const replacement = 'sentinel-replacement-device-configuration-987';
      final logs = <String>[];
      final calls = <MethodCall>[];
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final previous = PPBluetoothKitFlutterPlatform.instance;
      final platform = MethodChannelPpBluetoothKitFlutter();
      PPBluetoothKitFlutterPlatform.instance = platform;
      messenger.setMockMethodCallHandler(
        const MethodChannel('pp_logger_streams'),
        (_) async => null,
      );
      messenger.setMockMethodCallHandler(
        const MethodChannel('pp_ble_channel'),
        (call) async {
          calls.add(call);
          return null;
        },
      );
      addTearDown(() {
        PPBluetoothKitLogger.addListener(isDebug: false, callBack: (_) {});
        PPBluetoothKitFlutterPlatform.instance = previous;
        messenger.setMockMethodCallHandler(
          const MethodChannel('pp_ble_channel'),
          null,
        );
        messenger.setMockMethodCallHandler(
          const MethodChannel('pp_logger_streams'),
          null,
        );
      });
      await runZoned(
        () async {
          // Exercise the dependency with debug output explicitly enabled as well.
          PPBluetoothKitLogger.addListener(isDebug: true, callBack: logs.add);
          await platform.initSDK(key, secret, config);
          await platform.setDeviceSetting(replacement);
        },
        zoneSpecification: ZoneSpecification(
          print: (_, _, _, line) => logs.add(line),
        ),
      );
      expect(calls.map((c) => c.method), ['initSDK', 'setDeviceSetting']);
      expect(calls.first.arguments, {
        'appKey': key,
        'appSecret': secret,
        'deviceContent': config,
      });
      expect(calls.last.arguments, {'deviceContent': replacement});
      expect(logs, isNotEmpty);
      for (final value in [key, secret, config, replacement]) {
        expect(logs.any((line) => line.contains(value)), false);
      }
    },
  );
}
