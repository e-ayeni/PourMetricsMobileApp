import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:pour_metrics_mobile_app/core/utils/token_role.dart';
import 'package:pour_metrics_mobile_app/features/auth/providers/permissions_provider.dart';

void main() {
  String jwt(Map<String, dynamic> claims) =>
      'header.${base64Url.encode(utf8.encode(jsonEncode(claims)))}.signature';
  test('API role formats recognise administrators', () {
    for (final role in ['Admin', 'SuperAdmin', 'Manager', 'Viewer']) {
      expect(
        tokenRole(
          jwt({
            'http://schemas.microsoft.com/ws/2008/06/identity/claims/role':
                role,
          }),
        ),
        role,
      );
      expect(tokenRole(jwt({'role': role})), role);
    }
  });
  test('Malformed or unknown roles fail closed', () {
    expect(tokenRole('bad'), 'Viewer');
    expect(tokenRole(jwt({'role': 'Owner'})), 'Viewer');
  });
  test('Counting does not grant device setup or approval', () {
    const access = StaffAccess({'counts.perform'});
    expect(access.allows('counts.perform'), true);
    for (final p in ['devices.manage', 'counts.approve', 'counts.override']) {
      expect(access.allows(p), false);
    }
  });
  test('Setup routes require specific permissions', () {
    expect(
      permissionForMobilePath('/devices/bluetooth-scale'),
      'devices.manage',
    );
    expect(
      permissionForMobilePath('/inventory/empty-bottle-weight'),
      'tare.measure',
    );
    expect(permissionForMobilePath('/shifts'), 'counts.view');
  });
}
