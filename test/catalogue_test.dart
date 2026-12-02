import 'dart:convert';
import 'dart:typed_data';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:pour_metrics_mobile_app/core/providers/dio_provider.dart';
import 'package:pour_metrics_mobile_app/core/services/cache_store.dart';
import 'package:pour_metrics_mobile_app/features/catalogue/data/catalogue_repository.dart';
import 'package:pour_metrics_mobile_app/features/catalogue/presentation/catalogue_screen.dart';
import 'package:pour_metrics_mobile_app/features/catalogue/presentation/catalogue_image.dart';
import 'package:pour_metrics_mobile_app/features/inventory/presentation/add_product_screen.dart';
import 'package:pour_metrics_mobile_app/features/devices/providers/devices_provider.dart';
import 'package:pour_metrics_mobile_app/features/receiving/data/receiving_repository.dart';
import 'package:pour_metrics_mobile_app/features/receiving/presentation/receive_stock_screen.dart';
import 'package:pour_metrics_mobile_app/features/stocktaking/providers/monitoring_provider.dart';

Map<String, dynamic> referenceProduct({
  String? businessId,
  bool reviewed = true,
}) => {
  'id': 'shared-whisky',
  'name': 'Shared Whisky',
  'brand': 'Whisky Brand',
  'category': 'Whisky',
  'bottleVolumeMl': 700,
  'isCurated': reviewed,
  'market': 'NG',
  'dataSource': 'Open Food Facts',
  'sourceUrl': 'https://world.openfoodfacts.org/product/5000267014203',
  'dataLicence': 'ODbL-1.0',
  'imageUrl': null,
  'imageSourceUrl': 'https://world.openfoodfacts.org/product/5000267014203',
  'imageAttribution': 'Open Food Facts contributors',
  'imageLicence': 'CC-BY-SA-3.0',
  'imageKind': 'CommunityPhoto',
  'barcodes': [
    {'code': '5000267014203'},
  ],
  'businessProductId': businessId,
};

class ReferenceFake extends CatalogueRepository {
  ReferenceFake() : super(Dio());
  String userRole = 'Admin';
  Map<String, dynamic> item = referenceProduct();
  bool lookupMissing = false, failLookup = false;
  final searched = <String>[];
  @override
  Future<String> role() async => userRole;
  @override
  Future<Map<String, dynamic>> search(String term, {int page = 1}) async {
    searched.add(term);
    return {
      'items': [item],
      'hasMore': false,
    };
  }

  @override
  Future<Map<String, dynamic>> get(String id) async => item;
  @override
  Future<Map<String, dynamic>?> barcode(String code) async {
    if (failLookup) {
      throw DioException(
        requestOptions: RequestOptions(path: '/catalogue/barcode'),
        response: Response(
          requestOptions: RequestOptions(path: '/catalogue/barcode'),
          statusCode: 503,
          data: {'title': 'Open Food Facts unavailable'},
        ),
      );
    }
    return lookupMissing ? null : item;
  }
}

class ProductAdapter implements HttpClientAdapter {
  Map<String, dynamic>? saved;
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    saved = Map<String, dynamic>.from(options.data as Map);
    return ResponseBody.fromString(
      jsonEncode({...saved!, 'id': 'business-whisky'}),
      201,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

class NoCache extends Fake implements CacheStore {}

class ReceivingReferenceFake extends ReceivingRepository {
  ReceivingReferenceFake() : super(Dio(), NoCache());
  int barcodeLookups = 0;
  @override
  Future<List<Map<String, dynamic>>> deliveries(String venue) async => [
    {
      'id': 'delivery-1',
      'reference': 'PO-1',
      'supplier': 'Supplier',
      'status': 'Approved',
      'approvedBy': 'purchaser',
      'lines': <dynamic>[],
      'received': <String, dynamic>{},
    },
  ];
  @override
  Future<String> currentUserId() async => 'receiver';
  @override
  Future<Map<String, dynamic>> access(String venue) async => {
    'canReceive': true,
  };
  @override
  Future<List<Map<String, dynamic>>> locations(String venue) async => [
    {'id': 'store', 'name': 'Store'},
  ];
  @override
  Future<Map<String, dynamic>?> pending(String user, String venue) async =>
      null;
  @override
  Future<List<Map<String, dynamic>>> products(
    String venue, {
    String? barcode,
    String? search,
  }) async {
    barcodeLookups++;
    if (barcodeLookups == 1) return [];
    return [
      {'id': 'business-whisky', 'name': 'Shared Whisky', 'bottleVolumeMl': 700},
    ];
  }
}

Widget shell(ReferenceFake repo, Widget child) => ProviderScope(
  overrides: [catalogueRepositoryProvider.overrideWithValue(repo)],
  child: MaterialApp(home: child),
);
void main() {
  testWidgets(
    'licensed no-attribution image omits the source control but keeps its metadata',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CatalogueImage(
              data: {
                ...referenceProduct(),
                'imageAttributionRequired': false,
                'imageLicence': 'Owned',
                'imageKind': 'LicensedPackshot',
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Image info'), findsNothing);
      expect(find.text('Open Food Facts contributors'), findsNothing);
    },
  );
  testWidgets(
    'missing policy flags retain credits and AI modifications are disclosed in image information',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CatalogueImage(
              data: {...referenceProduct(), 'imageKind': 'AIEnhanced'},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Image info'));
      await tester.pumpAndSettle();
      expect(find.text('Open Food Facts contributors'), findsOneWidget);
      expect(find.textContaining('AI-assisted cleanup'), findsOneWidget);
      expect(find.text('Licence terms'), findsOneWidget);
    },
  );
  testWidgets(
    'staff browse shared identity and image credits without business-setup permission',
    (tester) async {
      final repo = ReferenceFake()..userRole = 'Viewer';
      await tester.pumpWidget(shell(repo, const CatalogueScreen()));
      await tester.pumpAndSettle();
      expect(find.text('Shared Whisky'), findsOneWidget);
      expect(find.text('Set up for this business'), findsNothing);
      expect(
        find.textContaining('A business admin needs to set up'),
        findsOneWidget,
      );
      expect(find.text('Open Food Facts contributors'), findsNothing);
      await tester.tap(find.text('Image info'));
      await tester.pumpAndSettle();
      expect(find.text('Open Food Facts contributors'), findsOneWidget);
      expect(find.text('Licence: CC-BY-SA-3.0'), findsOneWidget);
      expect(find.text('Original source'), findsOneWidget);
      expect(find.text('Licence terms'), findsOneWidget);
    },
  );
  testWidgets(
    'unknown barcode offers shared-library search rather than inventing a product',
    (tester) async {
      final repo = ReferenceFake()..lookupMissing = true;
      await tester.pumpWidget(
        shell(repo, const CatalogueScreen(initialBarcode: '5000267014203')),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('No exact barcode match'), findsOneWidget);
      expect(repo.searched, ['']);
    },
  );
  testWidgets(
    'external outage still allows searching the supplied starter library',
    (tester) async {
      final repo = ReferenceFake()..failLookup = true;
      await tester.pumpWidget(
        shell(repo, const CatalogueScreen(initialBarcode: '5000267014203')),
      );
      await tester.pumpAndSettle();
      expect(find.text('Open Food Facts unavailable'), findsOneWidget);
      await tester.tap(find.byTooltip('Search library'));
      await tester.pumpAndSettle();
      expect(find.text('Shared Whisky'), findsOneWidget);
    },
  );
  testWidgets(
    'community lookup records are visibly distinguished from reviewed starter entries',
    (tester) async {
      final repo = ReferenceFake()..item = referenceProduct(reviewed: false);
      await tester.pumpWidget(
        shell(repo, const CatalogueScreen(initialBarcode: '5000267014203')),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('Community record'), findsOneWidget);
    },
  );
  for (final entryMode in ['manual', 'guided']) {
    testWidgets(
      'both setup entries calculate density without asking staff: $entryMode',
      (tester) async {
        final repo = ReferenceFake(), adapter = ProductAdapter();
        final router = GoRouter(
          routes: [
            GoRoute(
              path: '/',
              builder: (context, state) => Scaffold(
                body: FilledButton(
                  onPressed: () => context.push('/setup'),
                  child: const Text('Configure'),
                ),
              ),
            ),
            GoRoute(
              path: '/setup',
              builder: (context, state) => AddProductScreen(
                catalogueProductId: 'shared-whisky',
                initialMode: entryMode,
              ),
            ),
          ],
        );
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              catalogueRepositoryProvider.overrideWithValue(repo),
              dioProvider.overrideWithValue(Dio()..httpClientAdapter = adapter),
              devicesListProvider.overrideWith((ref) async => <dynamic>[]),
            ],
            child: MaterialApp.router(routerConfig: router),
          ),
        );
        await tester.tap(find.text('Configure'));
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(
          find.byKey(const ValueKey('Product name')),
          160,
          scrollable: find.byType(Scrollable).first,
        );
        expect(
          tester
              .widget<TextFormField>(find.byKey(const ValueKey('Product name')))
              .controller!
              .text,
          'Shared Whisky',
        );
        expect(
          tester
              .widget<TextFormField>(find.byKey(const ValueKey('Product name')))
              .enabled,
          isNot(false),
        );
        expect(
          tester
              .widget<TextField>(
                find.descendant(
                  of: find.byKey(const ValueKey('Product name')),
                  matching: find.byType(TextField),
                ),
              )
              .readOnly,
          isTrue,
        );
        await tester.tap(find.text('Continue'));
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(
          find.byKey(const ValueKey('Selling price / shot')),
          180,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.enterText(
          find.byKey(const ValueKey('Selling price / shot')),
          '2000',
        );
        await tester.tap(find.text('Continue'));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('Density (g/ml)')), findsNothing);
        await tester.ensureVisible(
          find.text('Enter measured weights manually instead'),
        );
        await tester.tap(find.text('Enter measured weights manually instead'));
        await tester.pumpAndSettle();
        expect(
          tester
              .widget<ElevatedButton>(
                find.widgetWithText(ElevatedButton, 'Save product'),
              )
              .onPressed,
          isNull,
        );
        expect(find.text('420'), findsNothing);
        expect(find.text('1200'), findsNothing);
        await tester.scrollUntilVisible(
          find.byKey(const ValueKey('Empty bottle weight (g)')),
          180,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.enterText(
          find.byKey(const ValueKey('Empty bottle weight (g)')),
          '350',
        );
        await tester.enterText(
          find.byKey(const ValueKey('Full bottle weight (g)')),
          '1015',
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Save product'));
        await tester.pumpAndSettle();
        expect(adapter.saved!['catalogueProductId'], 'shared-whisky');
        expect(adapter.saved!['bottleVolumeMl'], 700);
        expect(adapter.saved!['sellingPricePerShot'], 2000);
        expect(adapter.saved!['liquidDensityGPerMl'], .95);
        expect(adapter.saved!['pourTolerancePercent'], .1);
        expect(adapter.saved!['currency'], 'NGN');
        expect(adapter.saved!['emptyWeightG'], 350);
        expect(find.text('Configure'), findsOneWidget);
        router.dispose();
      },
    );
  }
  testWidgets(
    'receiving resolves a shared barcode to its configured business product',
    (tester) async {
      final repo = ReferenceFake()
        ..userRole = 'Viewer'
        ..item = referenceProduct(businessId: 'business-whisky');
      final receiving = ReceivingReferenceFake();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            catalogueRepositoryProvider.overrideWithValue(repo),
            receivingRepositoryProvider.overrideWithValue(receiving),
            receivingScannerProvider.overrideWithValue(
              (context, qr) async => '5000267014203',
            ),
            monitoringAccessProvider.overrideWith(
              (ref) async => const MonitoringAccess(
                plan: 'Shift',
                venueId: 'venue',
                continuous: false,
                shift: true,
                venues: [
                  {'id': 'venue', 'name': 'Lagos Venue'},
                ],
              ),
            ),
          ],
          child: const MaterialApp(home: ReceiveStockScreen()),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Scan manufacturer barcode'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Use this product'),
        180,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.tap(find.text('Use this product'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Shared Whisky'));
      await tester.pump();
      await tester.tap(find.text('Use this product'));
      await tester.pumpAndSettle();
      expect(receiving.barcodeLookups, 2);
      await tester.scrollUntilVisible(find.text('Scan QR sticker for this bottle'),180,scrollable:find.byType(Scrollable).first);
      expect(find.text('Scan QR sticker for this bottle'), findsOneWidget);
    },
  );
}
