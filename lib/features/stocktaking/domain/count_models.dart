import '../../../core/design/pm_colors.dart';
import '../../../core/format/pm_format.dart';

/// Typed views over the stocktake API payloads. Each keeps the original map
/// in [raw] so existing repository and sync calls that take maps keep
/// working while screens read typed fields.

num? _num(Object? v) => v is num ? v : (v is String ? num.tryParse(v) : null);
int? _int(Object? v) => _num(v)?.toInt();
double? _double(Object? v) => _num(v)?.toDouble();
Map<String, dynamic> _map(Object? v) =>
    v is Map ? Map<String, dynamic>.from(v) : <String, dynamic>{};
List<Map<String, dynamic>> _maps(Object? v) =>
    (v is List ? v : const []).whereType<Map>().map(_map).toList();

enum CountEntryKind { weighedBottle, sealedCount, confirmedEmpty }

/// One line in a count: an open bottle, a sealed count for a product, or a
/// product confirmed finished.
class CountEntry {
  CountEntry(this.raw);
  factory CountEntry.fromJson(Map<String, dynamic> json) => CountEntry(json);

  final Map<String, dynamic> raw;

  /// Weighed bottles may differ from the expected volume by this much
  /// before they are flagged to check. Pours are not that precise.
  static const toleranceMl = 15.0;

  String get id => raw['id'] as String? ?? '';
  String get productId => raw['productId'] as String? ?? '';
  String get productName => raw['productName'] as String? ?? 'Product';
  String? get tag => raw['tag'] as String?;
  String? get imageUrl => raw['imageUrl'] as String?;

  CountEntryKind get kind => switch (raw['entryKind']) {
        'SealedCount' => CountEntryKind.sealedCount,
        'ConfirmedEmpty' => CountEntryKind.confirmedEmpty,
        _ => CountEntryKind.weighedBottle,
      };

  double? get quantityMl => _double(raw['quantityMl']);
  int? get sealedQuantity => _int(raw['sealedQuantity']);
  int get unitSequence => _int(raw['unitSequence']) ?? 1;
  double? get expectedMl => _double(raw['expectedQuantityMl']);
  int? get expectedSealed => _int(raw['expectedSealedQuantity']);
  int? get expectedOpen => _int(raw['expectedOpenCount']);
  String? get source => raw['source'] as String?;
  String? get note => raw['exceptionReason'] as String?;
  bool get hasPhoto => raw['hasPhoto'] == true;

  bool get isCounted => quantityMl != null;

  /// Saved on this phone, not yet uploaded.
  bool get isOnPhone =>
      source == 'SealedCountOffline' || source == 'MobileBluetoothOffline';

  /// Signed difference from what the system expected, in ml.
  double? get differenceMl {
    final q = quantityMl, e = expectedMl;
    if (q == null || e == null) return null;
    return q - e;
  }

  /// Sealed bottles counted minus expected.
  int? get sealedDifference {
    final q = sealedQuantity, e = expectedSealed;
    if (kind != CountEntryKind.sealedCount || q == null || e == null) {
      return null;
    }
    return q - e;
  }

  /// Counted, and different enough from expected to look at again.
  bool get needsCheck {
    if (!isCounted) return false;
    final sealed = sealedDifference;
    if (sealed != null) return sealed != 0;
    final d = differenceMl;
    return d != null && d.abs() > toleranceMl;
  }

  /// "Expect 3 sealed, 1 open" or null when nothing is expected.
  String? get expectation {
    final parts = <String>[
      if ((expectedSealed ?? 0) > 0) '$expectedSealed sealed',
      if ((expectedOpen ?? 0) > 0) '$expectedOpen open',
    ];
    if (parts.isNotEmpty) return 'Expect ${parts.join(', ')}';
    final e = expectedMl;
    if (e != null && e > 0) return 'Expect ${PmFormat.ml(e)}';
    return null;
  }

  /// One line saying what was counted.
  String get result {
    final q = quantityMl;
    if (q == null) return expectation ?? 'Not counted yet';
    return switch (kind) {
      CountEntryKind.sealedCount =>
        '${sealedQuantity ?? 0} sealed · ${PmFormat.ml(q)}',
      CountEntryKind.confirmedEmpty => 'None left',
      CountEntryKind.weighedBottle => unitSequence > 1
          ? 'Open bottle $unitSequence · ${PmFormat.ml(q)}'
          : 'Open · ${PmFormat.ml(q)}',
    };
  }

  /// "−85 ml", "−1 bottle", or null when it matches.
  String? get differenceLabel {
    final sealed = sealedDifference;
    if (sealed != null) {
      return sealed == 0 ? null : PmFormat.signedBottles(sealed);
    }
    final d = differenceMl;
    if (d == null || d.abs() <= toleranceMl) return null;
    return PmFormat.signedMl(d);
  }

  PmTone get differenceTone {
    final sealed = sealedDifference;
    if (sealed != null) return sealed < 0 ? PmTone.danger : PmTone.attention;
    final d = differenceMl ?? 0;
    return d < 0 ? PmTone.danger : PmTone.attention;
  }

  /// For sorting differences worst first.
  double get differenceWeight {
    final sealed = sealedDifference;
    if (sealed != null) {
      return sealed.abs() * ((expectedMl ?? 700) / (expectedSealed ?? 1));
    }
    return (differenceMl ?? 0).abs();
  }
}

/// The live placement on a coaster or station (QR tracking without a phone
/// scale).
class CountCandidate {
  CountCandidate(this.raw);
  final Map<String, dynamic> raw;

  String get state => raw['state'] as String? ?? 'Idle';
  String? get placementId => raw['placementId'] as String?;
  String? get productName => raw['productName'] as String?;
  double? get quantityMl => _double(raw['quantityMl']);
  double? get weightG => _double(raw['weightG']);
  String? get issue => raw['issue'] as String?;
  String? get tag => raw['tag'] as String?;
  bool get isIdle => state == 'Idle';
}

class CountSession {
  CountSession(this.raw);
  factory CountSession.fromJson(Map<String, dynamic> json) =>
      CountSession(json);

  final Map<String, dynamic> raw;

  String get id => raw['id'] as String? ?? '';
  String? get stage => raw['stage'] as String?;
  String? get deviceId => raw['deviceId'] as String?;
  bool get isFinalised => raw['isFinalised'] == true;
  List<CountEntry> get entries =>
      _maps(raw['entries']).map(CountEntry.fromJson).toList();
  CountCandidate get candidate => CountCandidate(_map(raw['candidate']));

  int get countedCount => entries.where((e) => e.isCounted).length;
  bool get allCounted =>
      entries.isNotEmpty && entries.every((e) => e.isCounted);
}

/// One product on the closed-shift report.
class ShiftReportRow {
  ShiftReportRow(this.raw);
  final Map<String, dynamic> raw;

  String get productName => raw['productName'] as String? ?? 'Product';
  double get physicalMl => _double(raw['physicalMl']) ?? 0;
  double get salesMl => _double(raw['salesMl']) ?? 0;
  double get nonSaleMl => _double(raw['nonSaleMl']) ?? 0;
  double get varianceMl => _double(raw['varianceMl']) ?? 0;
  bool get differs => varianceMl.abs() > CountEntry.toleranceMl;
}

class ShiftDetail {
  ShiftDetail(this.raw);
  factory ShiftDetail.fromJson(Map<String, dynamic> json) => ShiftDetail(json);

  final Map<String, dynamic> raw;

  Map<String, dynamic> get shift => _map(raw['shift']);
  String get name => shift['name'] as String? ?? 'Shift';
  String? get status => shift['status'] as String?;
  String? get venueId => shift['venueId'] as String?;
  String? get areaName =>
      (shift['stockLocationName'] ?? shift['locationName']) as String?;

  List<CountSession> get sessions =>
      _maps(raw['sessions']).map(CountSession.fromJson).toList();

  /// The count in progress, if any.
  CountSession? get openSession =>
      sessions.where((s) => !s.isFinalised).firstOrNull;

  List<ShiftReportRow>? get report => raw['report'] == null
      ? null
      : _maps(raw['report']).map(ShiftReportRow.new).toList();

  List<Map<String, dynamic>> get adjustments => _maps(raw['adjustments']);
  List<Map<String, dynamic>> get audit => _maps(raw['audit']);
  bool get isTrading => status == 'Trading';
  bool get isEnded => status == 'Closed' || status == 'Cancelled';
}
