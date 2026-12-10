import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:permission_handler/permission_handler.dart';
import '../../core/providers/dio_provider.dart';
import '../auth/providers/auth_provider.dart';
import '../stocktaking/providers/monitoring_provider.dart';
import 'lefu_configuration.dart';
import 'package:pp_bluetooth_kit_flutter/ble/pp_bluetooth_kit_manager.dart';
import 'package:pp_bluetooth_kit_flutter/ble/pp_peripheral_egg.dart';
import 'package:pp_bluetooth_kit_flutter/ble/pp_peripheral_fish.dart';
import 'package:pp_bluetooth_kit_flutter/ble/pp_peripheral_hamburger.dart';
import 'package:pp_bluetooth_kit_flutter/channel/pp_bluetooth_kit_flutter_platform_interface.dart';
import 'package:pp_bluetooth_kit_flutter/enums/pp_scale_enums.dart';
import 'package:pp_bluetooth_kit_flutter/model/pp_body_base_model.dart';
import 'package:pp_bluetooth_kit_flutter/model/pp_device_model.dart';
import 'package:pp_bluetooth_kit_flutter/utils/pp_bluetooth_kit_logger.dart';

class ScaleDevice {
  const ScaleDevice(this.id, this.name);
  final String id, name;
}

class ScaleReading {
  const ScaleReading({
    required this.grams,
    required this.receivedAt,
    required this.completed,
    required this.overloaded,
  });
  final double grams;
  final DateTime receivedAt;
  final bool completed, overloaded;
  bool get fresh =>
      DateTime.now().difference(receivedAt) < const Duration(seconds: 3);
  bool get platformEmpty => fresh && !overloaded && grams.abs() <= 5;
}

// LeFu's kitchen callbacks encode tenths of a gram for point01G, whole grams
// for pointG. Other device precisions need their own verified conversion.
double kitchenGrams(
  int rawWeight,
  PPDeviceAccuracyType? accuracy,
  bool positive,
) {
  final divisor = switch (accuracy) {
    PPDeviceAccuracyType.point01G => 10.0,
    PPDeviceAccuracyType.pointG => 1.0,
    _ => throw StateError('This scale resolution has not been verified.'),
  };
  return rawWeight.abs() / divisor * (positive ? 1 : -1);
}

class LefuScaleController extends ChangeNotifier with WidgetsBindingObserver {
  final Future<LefuConfiguration> Function() _loadConfiguration;
  final _devices = <String, PPDeviceModel>{};
  final _readings = StreamController<ScaleReading>.broadcast(sync: true);
  Stream<ScaleReading> get readings => _readings.stream;
  List<ScaleDevice> get devices => _devices.entries
      .map((e) => ScaleDevice(e.key, e.value.deviceName ?? 'LeFu scale'))
      .toList();
  ScaleDevice? connectedDevice;
  ScaleReading? lastReading;
  String? error;
  String? scanStatus;
  bool scanning = false, connecting = false;
  bool _initialized = false, _disposed = false;
  int _connectionGeneration = 0, _scanGeneration = 0;
  Timer? _scanTimeout, _connectionTimeout;
  PPDeviceModel? _connectedModel;
  Timer? _broadcastRefresh;
  Future<void> _transportCleanup = Future<void>.value();
  bool get usesBroadcast =>
      _connectedModel?.getDevicePeripheralType() ==
      PPDevicePeripheralType.hamburger;
  bool get supportsRemoteZero => !usesBroadcast;
  bool get connected => connectedDevice != null && !connecting;

  LefuScaleController({
    required Future<LefuConfiguration> Function() loadConfiguration,
  }) : _loadConfiguration = loadConfiguration {
    WidgetsBinding.instance.addObserver(this);
  }

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  Future<void> _initialize(int generation) async {
    if (kIsWeb ||
        ![
          TargetPlatform.android,
          TargetPlatform.iOS,
        ].contains(defaultTargetPlatform)) {
      throw StateError('Bluetooth scales require the Android or iPhone app.');
    }
    final configuration = await _loadConfiguration().timeout(
      const Duration(seconds: 15),
    );
    if (_disposed || !scanning || generation != _scanGeneration) return;
    scanStatus = 'Initialising Bluetooth scale…';
    _changed();
    PPBluetoothKitLogger.addListener(isDebug: false, callBack: (_) {});
    await PPBluetoothKitFlutterPlatform.instance
        .initSDK(
          configuration.appKey,
          configuration.appSecret,
          configuration.configContent,
        )
        .timeout(const Duration(seconds: 15));
    if (_disposed || generation != _scanGeneration) return;
    PPBluetoothKitManager.addBlePermissionListener(
      callBack: (state) {
        if (_disposed) return;
        if (state == PPBlePermissionState.on) {
          error = null;
          _changed();
          return;
        }
        if (state == PPBlePermissionState.off ||
            state == PPBlePermissionState.unauthorized) {
          if (connected || connecting) disconnect();
          error = state == PPBlePermissionState.off
              ? 'Turn on Bluetooth to connect the scale.'
              : 'Allow Bluetooth access in your phone settings.';
          _changed();
        }
      },
    );
    PPBluetoothKitManager.addKitchenMeasurementListener(callBack: _measurement);
    _initialized = true;
  }

  Future<void> scan() async {
    if (scanning || connecting || connected) return;
    final generation = ++_scanGeneration;
    error = null;
    scanning = true;
    scanStatus = 'Loading scale configuration…';
    _devices.clear();
    _changed();
    try {
      await _transportCleanup;
      if (_disposed || !scanning || generation != _scanGeneration) return;
      // Request Android permissions before native SDK initialisation, which
      // registers Bluetooth state listeners and can require CONNECT permission.
      if (defaultTargetPlatform == TargetPlatform.android) {
        scanStatus = 'Checking nearby-device permissions…';
        _changed();
        // Android ignores permissions that are inapplicable to its OS version.
        final permissions = await [
          Permission.bluetoothScan,
          Permission.bluetoothConnect,
          Permission.bluetoothAdvertise,
          Permission.locationWhenInUse,
        ].request();
        final nearbyGranted =
            permissions[Permission.bluetoothScan]?.isGranted == true &&
            permissions[Permission.bluetoothConnect]?.isGranted == true &&
            permissions[Permission.bluetoothAdvertise]?.isGranted == true;
        final legacyGranted =
            permissions[Permission.locationWhenInUse]?.isGranted == true;
        if (!nearbyGranted && !legacyGranted) {
          throw StateError(
            'Allow nearby devices access, or location access on older Android phones, to find your scale.',
          );
        }
      }
      if (_disposed || !scanning || generation != _scanGeneration) return;
      await _initialize(generation);
      if (_disposed || !scanning || generation != _scanGeneration) return;
      scanStatus = 'Searching for nearby scales…';
      _changed();
      await PPBluetoothKitManager.startScan((device) {
        if (_disposed ||
            !scanning ||
            generation != _scanGeneration ||
            device.deviceType != PPDeviceType.ca) {
          return;
        }
        final id = device.deviceMac?.trim().toUpperCase();
        if (id == null || id.isEmpty) return;
        _devices[id] = device;
        _changed();
      });
      _scanTimeout = Timer(
        const Duration(seconds: 15),
        () => unawaited(stopScan()),
      );
    } catch (e) {
      if (_disposed || generation != _scanGeneration) return;
      error = e is StateError
          ? e.message.toString()
          : e is TimeoutException
          ? 'Scale setup timed out. Check your internet connection and try again.'
          : e is PlatformException
          ? scalePlatformError(e.code)
          : 'Bluetooth scanning could not start. Close and reopen the app, then retry.';
      await stopScan();
    }
  }

  Future<void> stopScan() async {
    _scanGeneration++;
    _scanTimeout?.cancel();
    scanning = false;
    scanStatus = null;
    if (_initialized) {
      try {
        await PPBluetoothKitManager.stopScan();
      } catch (_) {
        /* Status remains stopped. */
      }
    }
    if (_devices.isEmpty && error == null) {
      error =
          'No configured kitchen scale found. Wake the scale and check the LeFu device configuration.';
    }
    _changed();
  }

  Future<void> connect(String id) async {
    final model = _devices[id];
    if (model == null || connecting || connected) return;
    if (model.getDevicePeripheralType() == PPDevicePeripheralType.hamburger) {
      await _connectBroadcast(model);
      return;
    }
    if (![
      PPDevicePeripheralType.egg,
      PPDevicePeripheralType.fish,
    ].contains(model.getDevicePeripheralType())) {
      error =
          'This kitchen scale protocol is not supported by this integration.';
      _changed();
      return;
    }
    await stopScan();
    error = null;
    connecting = true;
    _changed();
    final generation = ++_connectionGeneration;
    _connectionTimeout = Timer(const Duration(seconds: 15), () {
      if (_disposed || generation != _connectionGeneration || !connecting) {
        return;
      }
      disconnect();
      error = 'Scale connection timed out. Wake the scale and try again.';
      _changed();
    });
    try {
      await PPBluetoothKitFlutterPlatform.instance.connectDevice(
        model,
        callBack: (state) {
          if (_disposed || generation != _connectionGeneration) return;
          _connectionTimeout?.cancel();
          connecting = false;
          lastReading = null;
          if (state == PPDeviceConnectionState.connected) {
            error = null;
            _connectedModel = model;
            connectedDevice = ScaleDevice(id, model.deviceName ?? 'LeFu scale');
            connecting = true;
            unawaited(_setGrams(model, generation));
          } else {
            _connectedModel = null;
            connectedDevice = null;
            error = 'Scale disconnected. Reconnect before continuing.';
          }
          _changed();
        },
      );
    } catch (_) {
      disconnect();
      error = 'Could not connect to this scale.';
      _changed();
    }
  }

  // Hamburger is a receive-only broadcast scale. Keep the native search alive:
  // stopping it after selection would also stop all weight observations.
  Future<void> _connectBroadcast(PPDeviceModel model) async {
    final wasScanning = scanning;
    _scanGeneration++;
    _scanTimeout?.cancel();
    scanning = false;
    scanStatus = null;
    connecting = true;
    error = null;
    lastReading = null;
    _connectedModel = model;
    connectedDevice = ScaleDevice(
      model.deviceMac!.trim().toUpperCase(),
      model.deviceName ?? 'LeFu scale',
    );
    final generation = ++_connectionGeneration;
    _changed();
    try {
      final subscribed = await PPPeripheralHamburger.receiveDeviceData(
        model,
      ).timeout(const Duration(seconds: 10));
      if (_disposed || generation != _connectionGeneration) return;
      if (!subscribed) throw StateError('Could not receive scale broadcasts.');
      if (defaultTargetPlatform == TargetPlatform.android) {
        // Android feeds broadcast packets from the shared SDK scan, which also
        // expires after five minutes. On iOS, PPBluetoothPeripheralHamburger
        // runs its own CBCentralManager scan and calling startScan() calls
        // disconnect(), clearing hamburgerControl.
        if (!wasScanning) {
          await PPBluetoothKitManager.startScan((_) {});
          if (_disposed || generation != _connectionGeneration) return;
        }
        _broadcastRefresh = Timer.periodic(
          const Duration(minutes: 4),
          (_) => unawaited(_renewBroadcastSearch(generation)),
        );
      }
      connecting = false;
      _changed();
    } catch (_) {
      if (_disposed || generation != _connectionGeneration) return;
      disconnect();
      error =
          'Could not receive scale broadcasts. Wake the scale and try again.';
      _changed();
    }
  }

  Future<void> _renewBroadcastSearch(int generation) async {
    if (_disposed || generation != _connectionGeneration || !usesBroadcast) {
      return;
    }
    try {
      await PPBluetoothKitManager.stopScan();
      if (_disposed || generation != _connectionGeneration) return;
      await PPBluetoothKitManager.startScan((_) {});
    } catch (_) {
      if (_disposed || generation != _connectionGeneration) return;
      disconnect();
      error = 'Scale search stopped. Reconnect before continuing.';
      _changed();
    }
  }

  Future<void> _setGrams(PPDeviceModel model, int generation) async {
    try {
      final result = await (switch (model.getDevicePeripheralType()) {
        PPDevicePeripheralType.egg => PPPeripheralEgg.syncUnit(
          PPUnitType.UnitG,
        ),
        PPDevicePeripheralType.fish => PPPeripheralFish.syncUnit(
          PPUnitType.UnitG,
        ),
        _ => Future<bool?>.value(false),
      }).timeout(const Duration(seconds: 5));
      if (_disposed || generation != _connectionGeneration) return;
      if (result != true) throw StateError('Could not set scale to grams.');
      connecting = false;
    } catch (_) {
      if (_disposed || generation != _connectionGeneration) return;
      disconnect();
      error =
          'Could not set the scale to grams. Reconnect and check the scale display.';
    }
    _changed();
  }

  void _measurement(
    PPMeasurementDataState state,
    PPBodyBaseModel data,
    PPDeviceModel device,
  ) {
    if (_disposed ||
        !connected ||
        device.deviceMac?.trim().toUpperCase() != connectedDevice!.id) {
      return;
    }
    try {
      if (usesBroadcast && data.unit != PPUnitType.UnitG) {
        throw StateError(
          'Use the scale unit button to select g (grams). Readings in other units cannot be accepted.',
        );
      }
      final grams = kitchenGrams(
        data.weight,
        device.deviceAccuracyType,
        data.isPlus,
      );
      final reading = ScaleReading(
        grams: grams,
        receivedAt: DateTime.now().toUtc(),
        completed: state == PPMeasurementDataState.completed,
        overloaded: data.isOverload || grams.abs() > 5000,
      );
      lastReading = reading;
      error = null;
      _readings.add(reading);
    } on StateError catch (e) {
      lastReading = null;
      error = e.message.toString();
    }
    _changed();
  }

  Future<void> zero() async {
    if (!connected) return;
    if (!supportsRemoteZero) {
      lastReading = null;
      error =
          'Remove all bottles and use the scale button to zero the empty platform. Wait for a fresh 0 g reading.';
      _changed();
      return;
    }
    try {
      final result = await (switch (_connectedModel!
          .getDevicePeripheralType()) {
        PPDevicePeripheralType.egg => PPPeripheralEgg.toZero(),
        PPDevicePeripheralType.fish => PPPeripheralFish.toZero(),
        _ => Future.value(false),
      }).timeout(const Duration(seconds: 5));
      if (!result) throw StateError('The scale did not confirm zeroing.');
      lastReading = null;
    } catch (_) {
      error =
          'Could not zero the platform. Use the scale button and check the display.';
    }
    _changed();
  }

  void disconnect() {
    _scanGeneration++;
    _connectionGeneration++;
    _connectionTimeout?.cancel();
    _scanTimeout?.cancel();
    _broadcastRefresh?.cancel();
    final broadcastModel = usesBroadcast ? _connectedModel : null;
    scanning = false;
    scanStatus = null;
    connecting = false;
    connectedDevice = null;
    _connectedModel = null;
    lastReading = null;
    if (_initialized) {
      _transportCleanup = _transportCleanup.then((_) async {
        if (broadcastModel != null) {
          try {
            await PPPeripheralHamburger.unReceiveDeviceData(
              broadcastModel,
            ).timeout(const Duration(seconds: 2));
          } catch (_) {}
        }
        try {
          await PPBluetoothKitManager.stopScan();
        } catch (_) {}
        try {
          await PPBluetoothKitFlutterPlatform.instance.disconnect();
        } catch (_) {}
      });
    }
    _changed();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      disconnect();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    WidgetsBinding.instance.removeObserver(this);
    disconnect();
    unawaited(_readings.close());
    super.dispose();
  }
}

final lefuScaleProvider = ChangeNotifierProvider.autoDispose((ref) {
  // Drop the connection when the operator or selected venue changes.
  ref.watch(authProvider.select((state) => state.valueOrNull?.status));
  ref.watch(selectedVenueProvider);
  return LefuScaleController(
    loadConfiguration: () async {
      final access = await ref.read(monitoringAccessProvider.future);
      final venueId = access?.venueId;
      if (venueId == null || access?.shift != true) {
        throw StateError(
          'Select a venue with shift counting before connecting your scale.',
        );
      }
      return loadLefuConfiguration(ref.read(dioProvider), venueId);
    },
  );
});

// Never expose native messages/details: a vendor error may contain SDK secrets.
String scalePlatformError(String code) => switch (code) {
  'LEFU_CONFIGURATION_INVALID' =>
    'The scale configuration is incomplete. Contact your administrator.',
  'LEFU_PERMISSION_DENIED' =>
    'Bluetooth permission was denied. Allow Nearby devices in your phone settings, then retry.',
  'LEFU_INITIALIZATION_FAILED' =>
    'LeFu scale initialisation failed. Contact support with reference LEFU_INITIALIZATION_FAILED.',
  _ =>
    'The phone could not start the Bluetooth scale service. Close and reopen the app, then retry.',
};
