import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Screens take colour and type from the design system (lib/core/design,
/// lib/core/ui), so dark mode and contrast stay correct. This fails when a
/// feature hard-codes a colour or a font.
void main() {
  // Camera viewfinders are black in both themes on purpose.
  const cameraScreens = {
    'lib/features/inventory/presentation/barcode_scanner_screen.dart',
    'lib/features/devices/presentation/claim_coaster_screen.dart',
  };
  final banned = <RegExp, String>{
    RegExp(r'Color\(0x'): 'a hard-coded colour',
    RegExp(r'\bAppColors\.'): 'the removed AppColors constants',
    RegExp(r'\bAppTextStyles\.'): 'the removed AppTextStyles',
    RegExp(r'GoogleFonts\.'): 'a font outside PmText',
    RegExp(r'Colors\.(?!transparent\b)(white|black|grey|red|green|blue|amber|orange|purple)'):
        'a Material colour constant',
  };

  test('features use design tokens, not hard-coded colours or fonts', () {
    final problems = <String>[];
    final files = Directory('lib/features')
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'));
    for (final file in files) {
      final path = file.path.replaceAll('\\', '/');
      final lines = file.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        for (final entry in banned.entries) {
          if (cameraScreens.contains(path) &&
              entry.value == 'a Material colour constant') {
            continue;
          }
          if (entry.key.hasMatch(lines[i])) {
            problems.add('$path:${i + 1} uses ${entry.value}');
          }
        }
      }
    }
    expect(problems, isEmpty, reason: problems.join('\n'));
  });
}
