import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../core/ui/ui.dart';
import '../features/auth/domain/auth_state.dart';
import '../features/auth/providers/auth_provider.dart';
import '../features/scales/bluetooth_count_panel.dart';
import '../features/scales/lefu_configuration.dart';
import '../features/scales/lefu_scale_controller.dart';
import '../features/stocktaking/data/offline_count_sync.dart';
import '../features/stocktaking/data/stocktake_repository.dart';
import '../features/stocktaking/presentation/shift_detail_screen.dart';
import '../features/stocktaking/presentation/shifts_screen.dart';
import '../features/stocktaking/providers/monitoring_provider.dart';

const _venue = 'venue-1';

/// Gallery home: every screen opens in its own ProviderScope with demo data.
class GalleryHome extends StatelessWidget {
  const GalleryHome(
      {super.key, required this.dark, required this.onToggleDark});
  final bool dark;
  final VoidCallback onToggleDark;

  @override
  Widget build(BuildContext context) {
    void open(Widget screen) => Navigator.of(context).push(MaterialPageRoute(
        builder: (_) =>
            ProviderScope(overrides: demoOverrides(), child: screen)));
    return Scaffold(
      appBar: AppBar(
        title: const Text('PourMetrics gallery'),
        actions: [
          IconButton(
            tooltip: dark ? 'Light theme' : 'Dark theme',
            icon: Icon(
                dark ? Icons.light_mode_outlined : Icons.dark_mode_outlined),
            onPressed: onToggleDark,
          ),
        ],
      ),
      body: ListView(
        padding: PmSpace.gutter,
        children: [
          PmListGroup(children: [
            PmListRow(
              title: 'Components',
              subtitle: 'Buttons, chips, banners, rows, stepper, dock',
              onTap: () => Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => const ComponentSheet())),
            ),
            PmListRow(
              title: 'Shifts home',
              subtitle: 'Start a shift',
              onTap: () => open(const _DemoScaleHost(child: ShiftsScreen())),
            ),
            PmListRow(
              title: 'Opening count',
              subtitle: 'Bluetooth scale, barcode mode',
              onTap: () => open(const _DemoScaleHost(
                  child: ShiftDetailScreen(shiftId: 'shift-1'))),
            ),
          ]),
        ],
      ),
    );
  }
}

/// Opens one gallery screen directly (for headless screenshots).
Widget galleryScreen(String name) => switch (name) {
      'components' => const ComponentSheet(),
      'shifts' => ProviderScope(
          overrides: demoOverrides(),
          child: const _DemoScaleHost(child: ShiftsScreen())),
      _ => _scripted(name == 'count-stable'),
    };

Widget _scripted(bool autoBottle) {
  final scale = DemoScale();
  if (autoBottle) scale.scriptScanAndPlace();
  return ProviderScope(
    overrides: demoOverrides(scale: scale),
    child: _DemoScaleHost(
      child: ShiftDetailScreen(
          shiftId: 'shift-1', weighRequest: scale.pendingWeigh),
    ),
  );
}

List<Override> demoOverrides({DemoScale? scale}) {
  scale ??= DemoScale();
  return [
    authProvider.overrideWith(_DemoAuth.new),
    stocktakeRepositoryProvider.overrideWithValue(DemoRepository()),
    offlineCountSyncProvider.overrideWith((ref) => DemoSync()),
    lefuScaleProvider.overrideWith((ref) => scale!),
    barcodeCountScannerProvider.overrideWithValue(
        (_) async => {'value': '5011007003005', 'method': 'BarcodeScan'}),
    monitoringAccessProvider.overrideWith((_) async => const MonitoringAccess(
          plan: 'Shift',
          venueId: _venue,
          shift: true,
          continuous: false,
          qrTracking: false,
          venues: [],
        )),
  ];
}

class _DemoAuth extends AuthNotifier {
  @override
  Future<AuthState> build() async =>
      const AuthState(status: AuthStatus.authenticated, role: 'Admin');
}

/// A floating control to put a bottle on, or lift it off, the demo scale.
class _DemoScaleHost extends ConsumerWidget {
  const _DemoScaleHost({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scale = ref.watch(lefuScaleProvider);
    final demo = scale is DemoScale ? scale : null;
    return Stack(children: [
      child,
      if (demo != null)
        Positioned(
          right: 8,
          top: MediaQuery.paddingOf(context).top + 60,
          child: Material(
            color: Colors.black54,
            borderRadius: PmRadius.fullAll,
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              IconButton(
                tooltip: 'Put bottle on scale',
                color: Colors.white,
                icon: const Icon(Icons.download),
                onPressed: () => demo.place(1012),
              ),
              IconButton(
                tooltip: 'Lift bottle off',
                color: Colors.white,
                icon: const Icon(Icons.upload),
                onPressed: demo.lift,
              ),
              IconButton(
                tooltip: 'Drop the connection',
                color: Colors.white,
                icon: const Icon(Icons.bluetooth_disabled),
                onPressed: demo.toggleConnection,
              ),
            ]),
          ),
        ),
    ]);
  }
}

class DemoScale extends LefuScaleController {
  DemoScale()
      : super(
          loadConfiguration: () async => const LefuConfiguration(
            appKey: 'demo',
            appSecret: 'demo',
            configContent: 'demo',
          ),
        ) {
    connectedDevice = const ScaleDevice('SCALE-1', 'Bar scale');
    _timer = Timer.periodic(const Duration(milliseconds: 500), (_) => _tick());
  }

  final _events = StreamController<ScaleReading>.broadcast(sync: true);
  Timer? _timer;
  double _target = 0;
  double _current = 0;
  int _steady = 0;

  @override
  Stream<ScaleReading> get readings => _events.stream;

  void place(double grams) {
    _target = grams;
    _current = grams * 0.9;
    _steady = 0;
  }

  /// For screenshots: weigh the Jameson bottle a few seconds after start.
  void scriptScanAndPlace() {
    Timer(const Duration(seconds: 4), () => pendingWeigh.value = 'p-jameson');
    Timer(const Duration(seconds: 5), () => place(1012));
  }

  /// Read by the demo count screen host to ask the dock to weigh a product.
  final pendingWeigh = ValueNotifier<String?>(null);

  void lift() {
    _target = 0;
    _current = 0;
    _steady = 0;
  }

  void toggleConnection() {
    connectedDevice = connectedDevice == null
        ? const ScaleDevice('SCALE-1', 'Bar scale')
        : null;
    notifyListeners();
  }

  void _tick() {
    if (connectedDevice == null) return;
    final settling = (_target - _current).abs() > 0.5;
    if (settling) {
      _current += (_target - _current) * 0.6;
      _steady = 0;
    } else {
      _current = _target;
      _steady++;
    }
    final reading = ScaleReading(
      grams: _current,
      receivedAt: DateTime.now().toUtc(),
      completed: !settling && _steady >= 2,
      overloaded: false,
    );
    lastReading = reading;
    _events.add(reading);
    notifyListeners();
  }

  @override
  void dispose() {
    _timer?.cancel();
    unawaited(_events.close());
    super.dispose();
  }
}

final _products = [
  _p('p-absolut', 'Absolut Vodka 70cl', '7312040017034', 700, 390),
  _p('p-tanqueray', 'Tanqueray London Dry 1L', '5000291020706', 1000, 520),
  _p('p-jameson', 'Jameson Irish Whiskey 70cl', '5011007003005', 700, 400),
  _p('p-baileys', 'Baileys Original 70cl', '5011013100156', 700, 420),
  _p('p-aperol', 'Aperol 70cl', '8004160662307', 700, 410),
  _p('p-hendricks', "Hendrick's Gin 70cl", '5010327755014', 700, 430),
  _p('p-kraken', 'Kraken Black Spiced Rum 70cl', '0811538010405', 700, 450),
];

Map<String, dynamic> _p(
        String id, String name, String barcode, double ml, double tare) =>
    {
      'id': id,
      'name': name,
      'barcode': barcode,
      'bottleVolumeMl': ml,
      'tareG': tare,
      'density': 0.95,
      'isActive': true,
    };

class DemoRepository extends StocktakeRepository {
  DemoRepository() : super(Dio());

  final _entries = <Map<String, dynamic>>[
    {
      'id': 'e1',
      'productId': 'p-absolut',
      'productName': 'Absolut Vodka 70cl',
      'entryKind': 'SealedCount',
      'expectedSealedQuantity': 4,
      'expectedQuantityMl': 2800
    },
    {
      'id': 'e2',
      'productId': 'p-tanqueray',
      'productName': 'Tanqueray London Dry 1L',
      'expectedOpenCount': 1,
      'expectedQuantityMl': 395
    },
    {
      'id': 'e3',
      'productId': 'p-jameson',
      'productName': 'Jameson Irish Whiskey 70cl',
      'expectedSealedQuantity': 3,
      'expectedOpenCount': 1,
      'expectedQuantityMl': 2580
    },
    {
      'id': 'e4',
      'productId': 'p-aperol',
      'productName': 'Aperol 70cl',
      'expectedOpenCount': 1,
      'expectedQuantityMl': 230
    },
    {
      'id': 'e5',
      'productId': 'p-hendricks',
      'productName': "Hendrick's Gin 70cl",
      'entryKind': 'SealedCount',
      'expectedSealedQuantity': 2,
      'expectedQuantityMl': 1400
    },
    {
      'id': 'e6',
      'productId': 'p-baileys',
      'productName': 'Baileys Original 70cl',
      'entryKind': 'WeighedBottle',
      'quantityMl': 310,
      'expectedOpenCount': 1,
      'expectedQuantityMl': 395,
      'source': 'MobileBluetooth'
    },
    {
      'id': 'e7',
      'productId': 'p-kraken',
      'productName': 'Kraken Black Spiced Rum 70cl',
      'entryKind': 'SealedCount',
      'sealedQuantity': 2,
      'quantityMl': 1400,
      'expectedSealedQuantity': 2,
      'expectedQuantityMl': 1400,
      'source': 'SealedCountOffline'
    },
  ];

  @override
  Future<Map<String, dynamic>> detail(String id) async => {
        'shift': {
          'id': id,
          'venueId': _venue,
          'name': 'Friday evening',
          'status': 'Opening',
          'qrTrackingEnabled': false,
          'stockLocationName': 'Main Bar',
        },
        'sessions': [
          {
            'id': 'session-1',
            'stage': 'Opening',
            'deviceId': 'station-1',
            'isFinalised': false,
            'candidate': {'state': 'Idle'},
            'entries': _entries,
          },
        ],
        'adjustments': [],
        'audit': [],
        'simulatorAvailable': false,
      };

  @override
  Future<List<Map<String, dynamic>>> products() async => _products;
  @override
  Future<List<Map<String, dynamic>>> bottles(String venue) async => [
        for (var i = 0; i < 12; i++)
          {'id': 'b$i', 'stockLocationId': 'loc-1', 'isRetired': false},
      ];
  @override
  Future<List<Map<String, dynamic>>> devices(String venue) async => [
        {
          'id': 'station-1',
          'kind': 'Station',
          'isActive': true,
          'bluetoothIdentifier': 'SCALE-1',
          'barLocation': 'Bar scale',
        },
      ];
  @override
  Future<List<Map<String, dynamic>>> locations(String venue) async => [
        {'id': 'loc-1', 'name': 'Main Bar'},
        {'id': 'loc-2', 'name': 'Store room'},
      ];
  @override
  Future<List<Map<String, dynamic>>> shifts(String venue) async => [
        {
          'id': 's-3',
          'name': 'Thursday evening',
          'status': 'Closed',
          'scheduledStartTime': '17:00',
          'scheduledEndTime': '23:00'
        },
        {
          'id': 's-2',
          'name': 'Thursday day',
          'status': 'Closed',
          'scheduledStartTime': '11:00',
          'scheduledEndTime': '17:00'
        },
        {
          'id': 's-1',
          'name': 'Wednesday evening',
          'status': 'Closing',
          'scheduledStartTime': '17:00',
          'scheduledEndTime': '23:00'
        },
      ];
  @override
  Future<List<Map<String, dynamic>>> shiftTemplates(String venue) async => [
        {'id': 't-1', 'name': 'Day', 'startTime': '11:00', 'endTime': '17:00'},
        {
          'id': 't-2',
          'name': 'Evening',
          'startTime': '17:00',
          'endTime': '23:30'
        },
      ];
  @override
  Future<Map<String, dynamic>> expectedStock(String locationId) async =>
      {'productCount': 42, 'totalSealedBottles': 118, 'totalOpenBottles': 37};
  @override
  Future<bool> simulatorAvailable() async => false;
  @override
  Future<void> command(String path, [dynamic body]) async {}
  @override
  Future<void> confirmProductEmpty(String sessionId, String productId,
      {String? reason}) async {
    final e = _entries.firstWhere((e) => e['productId'] == productId);
    e['entryKind'] = 'ConfirmedEmpty';
    e['quantityMl'] = 0;
  }
}

class _MemoryCounts implements CountPersistence {
  final values = <String, dynamic>{};
  @override
  Future<dynamic> read(String key) async => values[key];
  @override
  Future<void> write(String key, dynamic data) async => values[key] = data;
}

class DemoSync extends OfflineCountSync {
  DemoSync()
      : super(Dio(), _MemoryCounts(), () async => 'demo', automatic: false);

  @override
  Future<Map<String, dynamic>> prepare(String session,
      {bool refresh = false, bool? expectedQrTracking}) async {
    final now = DateTime.now().toUtc();
    return {
      'sessionId': session,
      'token': 'demo',
      'bluetoothIdentifier': 'SCALE-1',
      'serverTime': now.toIso8601String(),
      'expiresAt': now.add(const Duration(hours: 12)).toIso8601String(),
      '_clockOffsetMs': 0,
      '_ownerScope': 'demo',
      'qrTrackingEnabled': false,
      'products': _products,
      'bottles': [],
    };
  }
}

/// Every component on one scrolling page.
class ComponentSheet extends StatefulWidget {
  const ComponentSheet({super.key});
  @override
  State<ComponentSheet> createState() => _ComponentSheetState();
}

class _ComponentSheetState extends State<ComponentSheet> {
  int _sealed = 4;
  String _filter = 'to';

  @override
  Widget build(BuildContext context) {
    Widget gap() => const SizedBox(height: PmSpace.s4);
    return Scaffold(
      appBar: AppBar(title: const Text('Components')),
      body: ListView(
        padding: PmSpace.gutter,
        children: [
          const PmSectionHeader('Buttons'),
          Wrap(spacing: 8, runSpacing: 8, children: [
            FilledButton(
                onPressed: () {}, child: const Text('Start opening count')),
            OutlinedButton(onPressed: () {}, child: const Text('Find product')),
            TextButton(onPressed: () {}, child: const Text('Not this bottle')),
            const FilledButton(onPressed: null, child: Text('Finalise count')),
          ]),
          gap(),
          const PmSectionHeader('Status'),
          const Wrap(spacing: 8, runSpacing: 8, children: [
            PmStatusChip(
                label: 'Stable',
                tone: PmTone.success,
                icon: Icons.check_circle_outline),
            PmStatusChip(
                label: 'Low',
                tone: PmTone.attention,
                icon: Icons.priority_high),
            PmStatusChip(
                label: 'Scale lost',
                tone: PmTone.danger,
                icon: Icons.bluetooth_disabled),
            PmStatusChip(
                label: 'On phone',
                tone: PmTone.info,
                icon: Icons.cloud_off_outlined),
            PmStatusChip(label: 'Stockroom', icon: Icons.inventory_2_outlined),
          ]),
          const PmBanner(
            tone: PmTone.danger,
            title: 'The scale dropped out',
            message:
                'Your 12 readings are safe. Wake the scale and it reconnects.',
          ),
          const PmBanner(
            tone: PmTone.attention,
            title: 'A manager needs to finalise this count',
            message: 'Everything is counted.',
          ),
          const PmBanner(
            title: 'No signal, keep counting',
            message: '12 readings saved on this phone.',
          ),
          gap(),
          const PmSectionHeader('Filter and stepper'),
          PmFilterBar<String>(
            padding: EdgeInsets.zero,
            value: _filter,
            onChanged: (v) => setState(() => _filter = v),
            options: const [
              PmFilterOption('to', 'To count', count: 30),
              PmFilterOption('done', 'Counted', count: 12),
              PmFilterOption('check', 'Check', count: 1, alert: true),
            ],
          ),
          gap(),
          PmStepper(
              value: _sealed, onChanged: (v) => setState(() => _sealed = v)),
          gap(),
          const PmSectionHeader('Metrics'),
          const Row(children: [
            Expanded(
                child: PmMetricTile(
                    label: 'Difference',
                    value: '−£38',
                    delta: '3 products',
                    deltaTone: PmTone.danger,
                    deltaIcon: Icons.arrow_downward)),
            SizedBox(width: 8),
            Expanded(
                child: PmMetricTile(
                    label: 'Counted',
                    value: '42',
                    delta: '39 match',
                    deltaTone: PmTone.success,
                    deltaIcon: Icons.check)),
          ]),
          gap(),
          const PmSectionHeader('Rows'),
          PmListGroup(children: [
            PmListRow(
              leading: PmProductImage(url: null, name: 'Jameson'),
              title: 'Jameson Irish Whiskey 70cl',
              subtitle: '3 sealed, 1 open',
              trailing: const PmRowValue('2,530 ml'),
              onTap: () {},
            ),
            PmListRow(
              leading: const PmProductImage(url: null),
              title: 'Tanqueray London Dry 1L',
              subtitle: '1 open',
              trailing: const PmStatusChip(
                  label: 'Low',
                  tone: PmTone.attention,
                  icon: Icons.priority_high),
              onTap: () {},
            ),
          ]),
          gap(),
          const PmSectionHeader('Bottle level'),
          const Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                BottleLevel(fillPercent: .86, width: 44, height: 112),
                BottleLevel(fillPercent: .52, width: 44, height: 112),
                BottleLevel(fillPercent: .16, width: 44, height: 112),
                BottleLevel(fillPercent: 0, width: 44, height: 112),
              ]),
          gap(),
          const PmSectionHeader('Hero'),
          PmHero(
            overline: 'Ready to start',
            title: 'Friday evening',
            subtitle: '17:00–23:00 · Main Bar',
            stats: const [
              PmHeroStat('42', 'products'),
              PmHeroStat('118', 'sealed'),
              PmHeroStat('37', 'open'),
            ],
            action: FilledButton(
                onPressed: () {}, child: const Text('Start opening count')),
          ),
          gap(),
          const PmSectionHeader('Empty state'),
          PmEmptyState(
            title: 'Nothing to count yet',
            message:
                'Receive a delivery into Main Bar and it will appear here.',
            actionLabel: 'Receive stock',
            onAction: () {},
          ),
        ],
      ),
    );
  }
}
