import 'dart:convert';
import 'dart:typed_data';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pour_metrics_mobile_app/core/providers/dio_provider.dart';
import 'package:pour_metrics_mobile_app/features/auth/domain/auth_state.dart';
import 'package:pour_metrics_mobile_app/features/auth/providers/auth_provider.dart';
import 'package:pour_metrics_mobile_app/features/stocktaking/providers/monitoring_provider.dart';
import 'package:pour_metrics_mobile_app/features/receiving/presentation/stock_controls_screen.dart';

class ControlsAdmin extends AuthNotifier {
  @override
  Future<AuthState> build() async =>
      const AuthState(status: AuthStatus.authenticated, role: 'Admin');
}

class ControlsAdapter implements HttpClientAdapter {
  ControlsAdapter(this.own);
  final bool own;
  String status = 'Pending';
  Map<String, dynamic>? decision;
  @override
  Future<ResponseBody> fetch(
    RequestOptions o,
    Stream<Uint8List>? data,
    Future<void>? cancel,
  ) async {
    dynamic result;
    if (o.path.endsWith('/approve')) {
      decision = Map<String, dynamic>.from(o.data as Map);
      status = 'Approved';
      result = <String, dynamic>{};
    } else if (o.path == '/users/me')
      result = {'id': 'actor'};
    else if (o.path == '/receiving/access')
      result = {'orgId': 2, 'canReceive': true};
    else if (o.path == '/receiving/deliveries')
      result = <dynamic>[];
    else if (o.path == '/receiving/delivery-products')
      result = [
        {'id': 'whisky', 'name': 'Whisky', 'bottleVolumeMl': 700},
      ];
    else if (o.path == '/qr-batches')
      result = <dynamic>[];
    else if (o.path == '/receiving/exceptions')
      result = [
        {
          'id': 'pending',
          'operatorId': own ? 'actor' : 'receiver',
          'status': status,
          'reason': 'Extra stock',
          'decisionReason': status == 'Approved' ? 'Checked delivery' : null,
          'decidedBy': status == 'Approved' ? 'actor' : null,
          'receipt': {
            'reference': 'INV-PENDING',
            'lines': [
              {
                'productId': 'whisky',
                'qrCode': 'PM-EXTRA',
                'manufacturerBarcode': '123',
              },
            ],
          },
        },
      ];
    else
      throw StateError('Unexpected API path ${o.path}');
    return ResponseBody.fromString(
      jsonEncode(result),
      200,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  for (final own in [true, false])
    testWidgets('Mobile exception decision is independent: own=$own', (
      tester,
    ) async {
      final adapter = ControlsAdapter(own);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authProvider.overrideWith(ControlsAdmin.new),
            dioProvider.overrideWithValue(Dio()..httpClientAdapter = adapter),
            monitoringAccessProvider.overrideWith(
              (_) async => const MonitoringAccess(
                plan: 'Shift',
                venueId: 'venue',
                continuous: false,
                shift: true,
                venues: [],
              ),
            ),
          ],
          child: const MaterialApp(home: StockControlsScreen()),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Exceptions'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('INV-PENDING · Pending'));
      await tester.pumpAndSettle();
      if (own) {
        expect(
          find.text('You cannot approve or reject your own receiving request.'),
          findsOneWidget,
        );
        expect(find.text('Approve exact stock'), findsNothing);
      } else {
        await tester.ensureVisible(find.text('Approve exact stock'));
        await tester.tap(find.text('Approve exact stock'));
        await tester.pumpAndSettle();
        expect(
          tester
              .widget<FilledButton>(
                find.widgetWithText(FilledButton, 'Confirm'),
              )
              .onPressed,
          isNull,
        );
        await tester.enterText(find.byType(TextField), 'Checked delivery');
        await tester.pump();
        await tester.tap(find.text('Confirm'));
        await tester.pumpAndSettle();
        expect(adapter.decision, {'reason': 'Checked delivery'});
        expect(find.text('INV-PENDING · Approved'), findsOneWidget);
      }
    });
}
