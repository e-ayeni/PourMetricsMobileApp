import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pp_bluetooth_kit_flutter/channel/pp_bluetooth_kit_flutter_platform_interface.dart';
import 'package:pp_bluetooth_kit_flutter/enums/pp_scale_enums.dart';
import 'package:pp_bluetooth_kit_flutter/model/pp_body_base_model.dart';
import 'package:pp_bluetooth_kit_flutter/model/pp_device_model.dart';
import 'package:pour_metrics_mobile_app/features/scales/lefu_configuration.dart';
import 'package:pour_metrics_mobile_app/features/scales/lefu_scale_controller.dart';

class BroadcastPlatform extends PPBluetoothKitFlutterPlatform {
  int scans = 0, stops = 0, receives = 0, unreceives = 0, connections = 0;
  bool subscriptionSucceeds = true;
  late Function(PPDeviceModel) found;
  late Function(PPMeasurementDataState, PPBodyBaseModel, PPDeviceModel)
  measured;
  @override
  Future<void> initSDK(String key, String secret, String config) async {}
  @override
  Future<void> loggerListener(Function(String) callback) async {}
  @override
  Future<void> blePermissionListener({
    required Function(PPBlePermissionState) callBack,
  }) async {
    callBack(PPBlePermissionState.on);
  }

  @override
  Future<void> addKitchenMeasurementListener({
    required Function(PPMeasurementDataState, PPBodyBaseModel, PPDeviceModel)
    callBack,
  }) async {
    measured = callBack;
  }

  @override
  Future<void> startScan(Function(PPDeviceModel) callback) async {
    scans++;
    found = callback;
  }

  @override
  Future<void> stopScan() async {
    stops++;
  }

  @override
  Future<bool> receiveBroadcastData(PPDeviceModel device, int type) async {
    expect(type, PPDevicePeripheralType.hamburger.value);
    receives++;
    return subscriptionSucceeds;
  }

  @override
  Future<bool> unReceiveBroadcastData(PPDeviceModel device, int type) async {
    unreceives++;
    return true;
  }

  @override
  Future<void> connectDevice(
    PPDeviceModel device, {
    required Function(PPDeviceConnectionState) callBack,
  }) async {
    connections++;
    throw StateError('Broadcast scale must not use GATT');
  }

  @override
  Future<void> disconnect() async {}
  void weight(
    PPDeviceModel model,
    int raw, {
    PPUnitType? unit = PPUnitType.UnitG,
  }) {
    measured(
      PPMeasurementDataState.processData,
      PPBodyBaseModel()
        ..weight = raw
        ..unit = unit,
      model,
    );
  }
}

PPDeviceModel hamburger() => PPDeviceModel('LFSc', 'CA:E8:02:29:03:83')
  ..deviceType = PPDeviceType.ca
  ..peripheralType = PPDevicePeripheralType.hamburger.value
  ..deviceAccuracyType = PPDeviceAccuracyType.point01G;

void broadcastTest(
  String name,
  void Function(
    FakeAsync,
    LefuScaleController,
    BroadcastPlatform,
    PPDeviceModel,
  )
  body, {
  TargetPlatform targetPlatform = TargetPlatform.android,
}) {
  test(name, () {
    final binding = TestWidgetsFlutterBinding.ensureInitialized();
    final old = PPBluetoothKitFlutterPlatform.instance;
    final platform = BroadcastPlatform();
    PPBluetoothKitFlutterPlatform.instance = platform;
    debugDefaultTargetPlatformOverride = targetPlatform;
    const channel = MethodChannel('flutter.baseflow.com/permissions/methods');
    binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) {
      return SynchronousFuture<Object?>(
        call.method == 'requestPermissions'
            ? {for (final id in call.arguments as List) id: 1}
            : 1,
      );
    });
    try {
      fakeAsync((clock) {
        final scale = LefuScaleController(
          loadConfiguration: () async => const LefuConfiguration(
            appKey: 'test',
            appSecret: 'test',
            configContent: 'test',
          ),
        );
        try {
          unawaited(scale.scan());
          clock.flushMicrotasks();
          expect(platform.scans, 1);
          final model = hamburger();
          platform.found(model);
          body(clock, scale, platform, model);
        } finally {
          scale.dispose();
          clock.flushMicrotasks();
        }
      });
    } finally {
      binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, null);
      PPBluetoothKitFlutterPlatform.instance = old;
      debugDefaultTargetPlatformOverride = null;
    }
  });
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  broadcastTest(
    'Hamburger forwards a firmware locked reading immediately without four repeated observations',
    (clock, scale, platform, model) {
      unawaited(scale.connect(model.deviceMac!));
      clock.flushMicrotasks();
      final observations = <ScaleReading>[];
      final listener = scale.readings.listen(observations.add);
      platform.weight(model, 8227);
      expect(scale.lastReading!.completed, false);
      clock.elapse(const Duration(milliseconds: 200));
      platform.measured(
        PPMeasurementDataState.completed,
        PPBodyBaseModel()..weight = 8227..unit = PPUnitType.UnitG,
        model,
      );
      expect(observations, hasLength(2));
      expect(observations.last.completed, true);
      expect(observations.last.grams, closeTo(822.7, .001));
      expect(observations.last.fresh, true);
      expect(observations.last.receivedAt.difference(observations.first.receivedAt),
          lessThan(const Duration(seconds: 1)));
      unawaited(listener.cancel());
      clock.flushMicrotasks();
    },
  );
  broadcastTest(
    'Hamburger keeps scanning after selection and receives only selected gram readings',
    (clock, scale, platform, model) {
      expect(scale.devices.single.name, 'LFSc');
      unawaited(scale.connect(model.deviceMac!));
      clock.flushMicrotasks();
      expect(scale.connected, true);
      expect(scale.usesBroadcast, true);
      expect(platform.receives, 1);
      expect(platform.connections, 0);
      expect(platform.stops, 0);
      final received = <ScaleReading>[];
      final listener = scale.readings.listen(received.add);
      platform.weight(model, 12345);
      expect(scale.lastReading!.grams, 1234.5);
      platform.weight(hamburger()..deviceMac = 'OTHER', 20000);
      expect(scale.lastReading!.grams, 1234.5);
      expect(received.length, 1);
      platform.weight(model, 100, unit: PPUnitType.UnitOZ);
      expect(scale.lastReading, isNull);
      expect(scale.error, contains('select g'));
      expect(received.length, 1);
      platform.weight(model, 100, unit: null);
      expect(scale.lastReading, isNull);
      platform.weight(model, 0);
      expect(scale.lastReading!.platformEmpty, true);
      unawaited(listener.cancel());
      clock.flushMicrotasks();
    },
  );
  broadcastTest(
    'Hamburger uses physical zero and unsubscribes on backgrounding',
    (clock, scale, platform, model) {
      unawaited(scale.connect(model.deviceMac!));
      clock.flushMicrotasks();
      platform.weight(model, 0);
      expect(scale.supportsRemoteZero, false);
      unawaited(scale.zero());
      clock.flushMicrotasks();
      expect(scale.lastReading, isNull);
      expect(scale.error, contains('scale button'));
      scale.didChangeAppLifecycleState(AppLifecycleState.paused);
      clock.flushMicrotasks();
      expect(scale.connected, false);
      expect(platform.unreceives, 1);
      expect(platform.stops, 1);
      platform.weight(model, 10000);
      expect(scale.lastReading, isNull);
    },
  );
  broadcastTest('Hamburger reconnects selected scale after discovery timeout', (
    clock,
    scale,
    platform,
    model,
  ) {
    clock.elapse(const Duration(seconds: 16));
    expect(platform.stops, 1);
    unawaited(scale.connect(model.deviceMac!));
    clock.flushMicrotasks();
    expect(scale.connected, true);
    expect(platform.scans, 2);
    expect(platform.receives, 1);
  });
  broadcastTest(
    'Hamburger renews native search before its five-minute expiry',
    (clock, scale, platform, model) {
      unawaited(scale.connect(model.deviceMac!));
      clock.flushMicrotasks();
      clock.elapse(const Duration(minutes: 4));
      expect(platform.stops, 1);
      expect(platform.scans, 2);
      expect(scale.connected, true);
      platform.weight(model, 11000);
      expect(scale.lastReading!.grams, 1100);
    },
  );
  broadcastTest('Rejected broadcast subscription never enables acceptance', (
    clock,
    scale,
    platform,
    model,
  ) {
    platform.subscriptionSucceeds = false;
    unawaited(scale.connect(model.deviceMac!));
    clock.flushMicrotasks();
    expect(scale.connected, false);
    expect(scale.lastReading, isNull);
    expect(scale.error, contains('Could not receive scale broadcasts'));
  });
  broadcastTest(
    'iOS Hamburger receives broadcasts without restarting discovery scan',
    (clock, scale, platform, model) {
      clock.elapse(const Duration(seconds: 16));
      expect(platform.stops, 1);
      unawaited(scale.connect(model.deviceMac!));
      clock.flushMicrotasks();
      expect(scale.connected, true);
      expect(platform.receives, 1);
      expect(platform.scans, 1);
      clock.elapse(const Duration(minutes: 5));
      expect(platform.stops, 1);
      expect(platform.scans, 1);
      platform.weight(model, 8455);
      expect(scale.lastReading!.grams, closeTo(845.5, .001));
    },
    targetPlatform: TargetPlatform.iOS,
  );
}
