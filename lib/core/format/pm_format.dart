import 'package:intl/intl.dart';

/// One place for how numbers read on screen. Scales are not precise to a
/// tenth of a gram, so weights and volumes are whole numbers.
abstract final class PmFormat {
  static final _whole = NumberFormat('#,##0', 'en');

  static String count(num value) => _whole.format(value.round());

  /// "430 ml"
  static String ml(num value) => '${count(value)} ml';

  /// "612 g"
  static String grams(num value) => '${count(value)} g';

  /// "+85 ml" / "−85 ml" (true minus sign). Zero reads "0 ml".
  static String signedMl(num value) => '${_sign(value)}${ml(value.abs())}';

  /// "−1 bottle", "+3 bottles"
  static String signedBottles(num value) {
    final n = value.round();
    final noun = n.abs() == 1 ? 'bottle' : 'bottles';
    return '${_sign(n)}${n.abs()} $noun';
  }

  static String bottles(num value) {
    final n = value.round();
    return '$n ${n == 1 ? 'bottle' : 'bottles'}';
  }

  static String percent(double fraction) =>
      '${(fraction.clamp(0, 1) * 100).round()}%';

  static String _sign(num value) {
    final r = value.round();
    if (r > 0) return '+';
    if (r < 0) return '\u2212';
    return '';
  }

  /// "4 min ago", "2 h ago", or the 24-hour time for anything older.
  static String relative(DateTime at, {DateTime? now}) {
    final n = now ?? DateTime.now();
    final d = n.difference(at.toLocal());
    if (d.inMinutes < 1) return 'just now';
    if (d.inMinutes < 60) return '${d.inMinutes} min ago';
    if (d.inHours < 24) return '${d.inHours} h ago';
    return DateFormat('d MMM, HH:mm').format(at.toLocal());
  }

  static String time(DateTime at) => DateFormat('HH:mm').format(at.toLocal());
}
