import 'dart:convert';

String tokenRole(String token) {
  try {
    final value =
        jsonDecode(
              utf8.decode(
                base64Url.decode(base64Url.normalize(token.split('.')[1])),
              ),
            )
            as Map;
    final role =
        value['role'] ??
        value['http://schemas.microsoft.com/ws/2008/06/identity/claims/role'];
    return ['Admin', 'Manager', 'Viewer', 'SuperAdmin'].contains(role)
        ? role as String
        : 'Viewer';
  } catch (_) {
    return 'Viewer';
  }
}
