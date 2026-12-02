import 'dart:async';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:pp_bluetooth_kit_flutter/channel/pp_bluetooth_kit_flutter_platform_interface.dart';
import 'package:pp_bluetooth_kit_flutter/model/pp_body_base_model.dart';
import 'package:pp_bluetooth_kit_flutter/model/pp_device_model.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pp_bluetooth_kit_flutter/enums/pp_scale_enums.dart';
import 'package:pour_metrics_mobile_app/features/scales/lefu_scale_controller.dart';
import 'package:pour_metrics_mobile_app/features/scales/lefu_configuration.dart';
import 'package:pour_metrics_mobile_app/features/scales/bluetooth_count_capture.dart';
import 'package:pour_metrics_mobile_app/features/stocktaking/data/stocktake_repository.dart';

class TestScale extends LefuScaleController {
  final events = StreamController<ScaleReading>.broadcast(sync: true);
  @override
  Stream<ScaleReading> get readings => events.stream;
  TestScale()
    : super(
        loadConfiguration: () async => const LefuConfiguration(
          appKey: 'test-key',
          appSecret: 'test-secret',
          configContent: 'test-config',
        ),
      ) {
    connectedDevice = const ScaleDevice('SCALE-1', 'CK809BLE');
  }
  void emit(
    double grams,
    DateTime at, {
    bool overload = false,
    bool completed = false,
  }) {
    final reading = ScaleReading(
      grams: grams,
      receivedAt: at,
      completed: completed,
      overloaded: overload,
    );
    lastReading = reading;
    events.add(reading);
    notifyListeners();
  }

  @override
  void dispose() {
    unawaited(events.close());
    super.dispose();
  }
}

class CaptureRepository extends StocktakeRepository {
  CaptureRepository() : super(Dio());
  final calls = <(String, Map<String, dynamic>)>[];
  bool failNext = false;
  @override
  Future<void> command(String path, [dynamic body]) async {
    calls.add((path, Map<String, dynamic>.from(body as Map)));
    if (failNext) {
      failNext = false;
      throw StateError('Connection interrupted');
    }
  }
}

class PermissionPlatform extends PPBluetoothKitFlutterPlatform {
  int scanCalls = 0;
  void Function()? onInitialize;
  PlatformException? initFailure;
  final initializedKeys = <String>[];
  late void Function(PPBlePermissionState) permissionChanged;
  @override
  Future<void> initSDK(String key, String secret, String config) async {
    onInitialize?.call();
    if (initFailure != null) throw initFailure!;
    initializedKeys.add(key);
  }

  @override
  Future<void> loggerListener(Function(String) callBack) async {}
  @override
  Future<void> blePermissionListener({
    required Function(PPBlePermissionState) callBack,
  }) async {
    permissionChanged = callBack;
    callBack(PPBlePermissionState.unauthorized);
  }

  @override
  Future<void> addKitchenMeasurementListener({
    required Function(PPMeasurementDataState, PPBodyBaseModel, PPDeviceModel)
    callBack,
  }) async {}
  @override
  Future<void> startScan(Function(PPDeviceModel) callBack) async {
    scanCalls++;
  }

  @override
  Future<void> stopScan() async {}
  @override
  Future<void> disconnect() async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'Android requests Bluetooth access before native initialisation and scanning',
    () async {
      final previous = PPBluetoothKitFlutterPlatform.instance;
      final platform = PermissionPlatform();
      final requested = <int>[];
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      const channel = MethodChannel('flutter.baseflow.com/permissions/methods');
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'requestPermissions') {
          requested.addAll(List<int>.from(call.arguments as List));
          return {for (final value in requested) value: 1};
        }
        return null;
      });
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      PPBluetoothKitFlutterPlatform.instance = platform;
      platform.onInitialize = () {
        expect(
          requested,
          containsAll([
            Permission.bluetoothScan.value,
            Permission.bluetoothConnect.value,
            Permission.bluetoothAdvertise.value,
          ]),
        );
      };
      final scale = LefuScaleController(
        loadConfiguration: () async => const LefuConfiguration(
          appKey: 'test',
          appSecret: 'secret',
          configContent: 'configuration',
        ),
      );
      try {
        await scale.scan();
        expect(platform.scanCalls, 1);
        expect(platform.initializedKeys, ['test']);
      } finally {
        scale.dispose();
        PPBluetoothKitFlutterPlatform.instance = previous;
        debugDefaultTargetPlatformOverride = null;
        messenger.setMockMethodCallHandler(channel, null);
      }
    },
  );
  test(
    'Native initialisation failure is actionable and never reveals secret details',
    () async {
      final previous = PPBluetoothKitFlutterPlatform.instance;
      final platform = PermissionPlatform()
        ..initFailure = PlatformException(
          code: 'LEFU_INITIALIZATION_FAILED',
          message: 'SECRET-KEY',
          details: 'PRIVATE-CONFIG',
        );
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      PPBluetoothKitFlutterPlatform.instance = platform;
      final scale = LefuScaleController(
        loadConfiguration: () async => const LefuConfiguration(
          appKey: 'test',
          appSecret: 'secret',
          configContent: 'configuration',
        ),
      );
      try {
        await scale.scan();
        expect(scale.scanning, false);
        expect(platform.scanCalls, 0);
        expect(scale.error, contains('LEFU_INITIALIZATION_FAILED'));
        expect(scale.error, isNot(contains('SECRET-KEY')));
        expect(scale.error, isNot(contains('PRIVATE-CONFIG')));
      } finally {
        scale.dispose();
        PPBluetoothKitFlutterPlatform.instance = previous;
        debugDefaultTargetPlatformOverride = null;
      }
    },
  );
  test(
    'initial Bluetooth permission notification does not cancel the permission flow',
    () async {
      final previous = PPBluetoothKitFlutterPlatform.instance;
      final platform = PermissionPlatform();
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      PPBluetoothKitFlutterPlatform.instance = platform;
      final scale = LefuScaleController(
        loadConfiguration: () async => const LefuConfiguration(
          appKey: 'test-key',
          appSecret: 'test-secret',
          configContent: 'test-config',
        ),
      );
      addTearDown(() {
        scale.dispose();
        PPBluetoothKitFlutterPlatform.instance = previous;
        debugDefaultTargetPlatformOverride = null;
      });
      await scale.scan();
      expect(platform.scanCalls, 1);
      expect(scale.scanning, true);
      scale.didChangeAppLifecycleState(AppLifecycleState.inactive);
      expect(scale.scanning, true);
      platform.permissionChanged(PPBlePermissionState.on);
      expect(scale.error, isNull);
      scale.didChangeAppLifecycleState(AppLifecycleState.paused);
      expect(scale.scanning, false);
    },
  );
  testWidgets(
    'configuration timeout ends setup without starting Bluetooth discovery',
    (tester) async {
      final previous = PPBluetoothKitFlutterPlatform.instance;
      final platform = PermissionPlatform();
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      PPBluetoothKitFlutterPlatform.instance = platform;
      final scale = LefuScaleController(
        loadConfiguration: () => Completer<LefuConfiguration>().future,
      );
      try {
        final scan = scale.scan();
        expect(scale.scanStatus, 'Loading scale configuration…');
        await tester.pump(const Duration(seconds: 16));
        await scan;
        expect(scale.scanning, false);
        expect(scale.scanStatus, isNull);
        expect(scale.error, contains('timed out'));
        expect(platform.scanCalls, 0);
      } finally {
        scale.dispose();
        PPBluetoothKitFlutterPlatform.instance = previous;
        debugDefaultTargetPlatformOverride = null;
      }
    },
  );
  for (final oldRequestFails in [false, true]) {
    test(
      'cancelled configuration retrieval cannot replace or stop a newer scan ($oldRequestFails)',
      () async {
        final previous = PPBluetoothKitFlutterPlatform.instance;
        final platform = PermissionPlatform();
        debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
        PPBluetoothKitFlutterPlatform.instance = platform;
        final requests = <Completer<LefuConfiguration>>[];
        final scale = LefuScaleController(
          loadConfiguration: () {
            final request = Completer<LefuConfiguration>();
            requests.add(request);
            return request.future;
          },
        );
        addTearDown(() {
          scale.dispose();
          PPBluetoothKitFlutterPlatform.instance = previous;
          debugDefaultTargetPlatformOverride = null;
        });
        final oldScan = scale.scan();
        await Future<void>.delayed(Duration.zero);
        await scale.stopScan();
        final newScan = scale.scan();
        await Future<void>.delayed(Duration.zero);
        requests.last.complete(
          const LefuConfiguration(
            appKey: 'current-key',
            appSecret: 'current-secret',
            configContent: 'current-config',
          ),
        );
        await newScan;
        if (oldRequestFails) {
          requests.first.completeError(StateError('Old request failed'));
        } else {
          requests.first.complete(
            const LefuConfiguration(
              appKey: 'old-key',
              appSecret: 'old-secret',
              configContent: 'old-config',
            ),
          );
        }
        await oldScan;
        expect(platform.initializedKeys, ['current-key']);
        expect(platform.scanCalls, 1);
        expect(scale.scanning, true);
      },
    );
  }
  test(
    'kitchen weight conversion preserves tenths, whole grams and negative tare',
    () {
      expect(kitchenGrams(12345, PPDeviceAccuracyType.point01G, true), 1234.5);
      expect(kitchenGrams(1234, PPDeviceAccuracyType.pointG, true), 1234);
      expect(kitchenGrams(12, PPDeviceAccuracyType.point01G, false), -1.2);
      expect(
        () => kitchenGrams(1234, PPDeviceAccuracyType.point01, true),
        throwsStateError,
      );
    },
  );
  test(
    'BLE capture uses actual samples, freezes retry identity and waits for removal',
    () async {
      final scale = TestScale(), repo = CaptureRepository();
      final capture = BluetoothCountCapture(
        sessionId: 'session',
        identifier: 'SCALE-1',
        scale: scale,
        repository: repo,
      );
      addTearDown(() {
        capture.dispose();
        scale.dispose();
      });
      capture.updateSession({
        'candidate': {'state': 'Idle'},
      });
      final at = DateTime.now().toUtc().subtract(const Duration(seconds: 2));
      scale.emit(0, at);
      capture.begin('BOTTLE-1');
      repo.failNext = true;
      scale.emit(1100, at.add(const Duration(milliseconds: 400)));
      await Future<void>.delayed(Duration.zero);
      expect(capture.hasPending, true);
      expect(capture.canAccept, false);
      scale.emit(1099, at.add(const Duration(milliseconds: 800)));
      expect(repo.calls, hasLength(1));
      await capture.retry();
      expect(repo.calls[0].$2, repo.calls[1].$2);
      expect(capture.hasPending, false);
      final firstSample = repo.calls.first.$2['sample'] as Map;
      expect(firstSample['tag'], 'BOTTLE-1');
      capture.updateSession({
        'candidate': {
          'state': 'ReadyToAccept',
          'placementId': firstSample['placementId'],
          'tag': 'BOTTLE-1',
        },
      });
      await capture.accept();
      expect(repo.calls.last.$1, 'sessions/session/accept');
      scale.emit(1100, DateTime.now().toUtc());
      await Future<void>.delayed(Duration.zero);
      expect(repo.calls, hasLength(3));
      scale.emit(0, DateTime.now().toUtc());
      await Future<void>.delayed(Duration.zero);
      expect((repo.calls.last.$2['sample'] as Map)['removed'], true);
      expect(capture.hasPlacement, false);
      // An older polling response must not restore the placement just removed.
      capture.updateSession({
        'candidate': {
          'state': 'AcceptedAwaitingRemoval',
          'placementId': firstSample['placementId'],
          'tag': 'BOTTLE-1',
        },
      });
      expect(capture.hasPlacement, false);
      capture.begin('BOTTLE-2');
      expect(capture.armed, true);
    },
  );
  test(
    'disconnect requires physical removal before another bottle can be weighed',
    () async {
      final scale = TestScale(), repo = CaptureRepository();
      final capture = BluetoothCountCapture(
        sessionId: 'session',
        identifier: 'SCALE-1',
        scale: scale,
        repository: repo,
      );
      addTearDown(() {
        capture.dispose();
        scale.dispose();
      });
      scale.emit(0, DateTime.now().toUtc());
      capture.begin('BOTTLE-1');
      scale.emit(1100, DateTime.now().toUtc());
      await Future<void>.delayed(Duration.zero);
      scale.disconnect();
      expect(capture.armed, false);
      scale.connectedDevice = const ScaleDevice('SCALE-1', 'CK809BLE');
      scale.emit(900, DateTime.now().toUtc());
      await Future<void>.delayed(Duration.zero);
      expect(repo.calls, hasLength(1));
      expect(capture.canAccept, false);
      scale.emit(0, DateTime.now().toUtc());
      await Future<void>.delayed(Duration.zero);
      expect(capture.hasPlacement, false);
      capture.begin('BOTTLE-2');
      scale.emit(6000, DateTime.now().toUtc(), overload: true);
      await Future<void>.delayed(Duration.zero);
      expect(repo.calls, hasLength(2));
    },
  );
}
