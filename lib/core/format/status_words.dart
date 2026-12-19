import '../design/pm_colors.dart';

/// API values mapped to the words staff see. Raw values never reach the
/// screen.
abstract final class StatusWords {
  static ({String label, PmTone tone}) shift(String? status) =>
      switch (status) {
        'Opening' || 'OpeningCount' => (
            label: 'Opening count',
            tone: PmTone.attention
          ),
        'Trading' => (label: 'In service', tone: PmTone.info),
        'Closing' || 'ClosingCount' => (
            label: 'Closing count',
            tone: PmTone.attention
          ),
        'Closed' => (label: 'Closed', tone: PmTone.success),
        'Cancelled' => (label: 'Cancelled', tone: PmTone.neutral),
        null || '' => (label: 'Not started', tone: PmTone.neutral),
        _ => (label: _sentence(status), tone: PmTone.neutral),
      };

  static String stage(String? stage) => switch (stage) {
        'Opening' => 'Opening count',
        'Closing' => 'Closing count',
        null || '' => 'Count',
        _ => '${_sentence(stage)} count',
      };

  static String location(String? location) => switch (location) {
        'OnCoaster' => 'On coaster',
        'TableService' => 'Table service',
        'Stockroom' => 'Stockroom',
        'Bar' => 'Bar',
        null || '' => 'Bar',
        _ => _sentence(location),
      };

  /// "InProgress" -> "In progress"
  static String _sentence(String value) {
    final spaced = value
        .replaceAllMapped(RegExp(r'(?<=[a-z])(?=[A-Z])'), (_) => ' ')
        .replaceAll('_', ' ')
        .trim();
    if (spaced.isEmpty) return spaced;
    final lower = spaced.toLowerCase();
    return lower[0].toUpperCase() + lower.substring(1);
  }

  static String sentence(String value) => _sentence(value);
}
