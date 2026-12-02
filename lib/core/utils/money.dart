import 'package:intl/intl.dart';

String formatMoney(num amount, String? currency) {
  final code = currency?.trim().toUpperCase() ?? '';
  final value = NumberFormat('#,##0.00', 'en').format(amount);
  return code.isEmpty ? value : '$code $value';
}
