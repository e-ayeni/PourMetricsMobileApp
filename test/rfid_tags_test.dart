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
import 'package:pour_metrics_mobile_app/features/receiving/presentation/rfid_tags_screen.dart';

class ControlsAdmin extends AuthNotifier {
  @override
  Future<AuthState> build() async =>
      const AuthState(status: AuthStatus.authenticated, role: 'Admin');
}

class RfidAdapter implements HttpClientAdapter {
  Map<String, dynamic>? registration, link;
  @override
  Future<ResponseBody> fetch(
    RequestOptions o,
    Stream<Uint8List>? data,
    Future<void>? cancel,
  ) async {
    dynamic result = [];
    if (o.method == 'POST') {
      if (o.path.endsWith('/batches'))
        registration = Map<String, dynamic>.from(o.data as Map);
      else
        link = Map<String, dynamic>.from(o.data as Map);
      result = {};
    } else if (o.path.endsWith('/bottles'))
      result = [
        {
          'id': 'bottle',
          'productName': 'Whisky',
          'qrCode': 'PM-QR',
          'rfidUid': null,
        },
      ];
    else
      result = [
        {'id': 'tag', 'uid': '04AA0011', 'status': 'Issued', 'bottleId': null},
      ];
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
  testWidgets(
    'Purchased RFID IDs are submitted, then linked to an already received bottle',
    (tester) async {
      final adapter = RfidAdapter();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authProvider.overrideWith(ControlsAdmin.new),
            dioProvider.overrideWithValue(Dio()..httpClientAdapter = adapter),
            monitoringAccessProvider.overrideWith(
              (_) async => const MonitoringAccess(
                plan: 'Continuous',
                venueId: 'venue',
                continuous: true,
                shift: true,
                venues: [],
              ),
            ),
          ],
          child: const MaterialApp(home: RfidTagsScreen()),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Register tags'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextField, 'Supplier / batch reference'),
        'SUPPLIER-10',
      );
      await tester.enterText(
        find.widgetWithText(TextField, 'Actual RFID IDs (one per line)'),
        '04:AA:00:11',
      );
      await tester.pump();
      await tester.tap(find.text('Register tag IDs'));
      await tester.pumpAndSettle();
      expect(adapter.registration, {
        'venueId': 'venue',
        'batchReference': 'SUPPLIER-10',
        'uids': ['04:AA:00:11'],
      });
      await tester.tap(find.text('Link bottle'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Unused RFID ID'));
      await tester.tap(find.text('Unused RFID ID'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('04AA0011').last);
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Received bottle'));
      await tester.tap(find.text('Received bottle'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Whisky · PM-QR').last);
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Link RFID tag'));
      await tester.tap(find.text('Link RFID tag'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Confirm link'));
      await tester.pumpAndSettle();
      expect(adapter.link, {'bottleId': 'bottle'});
    },
  );
}
