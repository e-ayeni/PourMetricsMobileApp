import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pour_metrics_mobile_app/core/theme/app_theme.dart';
import 'package:pour_metrics_mobile_app/core/ui/ui.dart';
import 'package:pour_metrics_mobile_app/features/stocktaking/domain/count_models.dart';

double _luminance(Color c) => c.computeLuminance();
double contrast(Color a, Color b) {
  final la = _luminance(a), lb = _luminance(b);
  final hi = la > lb ? la : lb, lo = la > lb ? lb : la;
  return (hi + 0.05) / (lo + 0.05);
}

Widget _host(Widget child, {ThemeData? theme}) => MaterialApp(
      theme: theme ?? AppTheme.light,
      home: Scaffold(body: Center(child: child)),
    );

void main() {
  group('PmFormat', () {
    test('weights and volumes are whole numbers with a space before the unit',
        () {
      expect(PmFormat.ml(430.6), '431 ml');
      expect(PmFormat.grams(822.7), '823 g');
      expect(PmFormat.ml(2530), '2,530 ml');
    });
    test('differences are signed with a true minus sign', () {
      expect(PmFormat.signedMl(-85.2), '\u221285 ml');
      expect(PmFormat.signedMl(12), '+12 ml');
      expect(PmFormat.signedMl(0.2), '0 ml');
      expect(PmFormat.signedBottles(-1), '\u22121 bottle');
      expect(PmFormat.signedBottles(3), '+3 bottles');
    });
  });

  group('BottleLevelRule', () {
    test('a bottle at or under 20% is low', () {
      final bottle = {
        'currentWeightG': 480,
        'fullWeightG': 1100,
        'emptyWeightG': 400
      };
      expect(BottleLevelRule.fractionOf(bottle), closeTo(0.114, 0.001));
      expect(BottleLevelRule.isLowBottle(bottle), isTrue);
      expect(
          BottleLevelRule.isLowBottle({
            'currentWeightG': 900,
            'fullWeightG': 1100,
            'emptyWeightG': 400
          }),
          isFalse);
    });
    test('missing or impossible weights are never low', () {
      expect(BottleLevelRule.isLowBottle({}), isFalse);
      expect(
          BottleLevelRule.isLowBottle(
              {'currentWeightG': 10, 'fullWeightG': 400, 'emptyWeightG': 400}),
          isFalse);
    });
  });

  group('StatusWords', () {
    test('API values become staff wording', () {
      expect(StatusWords.shift('Trading').label, 'In service');
      expect(StatusWords.shift('Closed').tone, PmTone.success);
      expect(StatusWords.location('OnCoaster'), 'On coaster');
      expect(StatusWords.sentence('MobileBluetoothOffline'),
          'Mobile bluetooth offline');
    });
  });

  group('CountEntry', () {
    test('sealed counts compare against what was expected', () {
      final e = CountEntry.fromJson({
        'productName': 'Absolut',
        'entryKind': 'SealedCount',
        'sealedQuantity': 3,
        'quantityMl': 2100,
        'expectedSealedQuantity': 4,
        'expectedQuantityMl': 2800,
      });
      expect(e.isCounted, isTrue);
      expect(e.needsCheck, isTrue);
      expect(e.differenceLabel, '\u22121 bottle');
      expect(e.differenceTone, PmTone.danger);
      expect(e.result, '3 sealed \u00b7 2,100 ml');
    });
    test('weighed bottles within tolerance match', () {
      final e = CountEntry.fromJson({
        'quantityMl': 400,
        'expectedQuantityMl': 395,
        'expectedOpenCount': 1
      });
      expect(e.needsCheck, isFalse);
      expect(e.differenceLabel, isNull);
      final off =
          CountEntry.fromJson({'quantityMl': 310, 'expectedQuantityMl': 395});
      expect(off.needsCheck, isTrue);
      expect(off.differenceLabel, '\u221285 ml');
    });
    test('uncounted lines say what to expect', () {
      final e = CountEntry.fromJson({
        'expectedSealedQuantity': 3,
        'expectedOpenCount': 1,
        'expectedQuantityMl': 2580
      });
      expect(e.isCounted, isFalse);
      expect(e.expectation, 'Expect 3 sealed, 1 open');
      expect(e.source, isNull);
    });
    test('offline readings are marked as on the phone', () {
      expect(CountEntry.fromJson({'source': 'SealedCountOffline'}).isOnPhone,
          isTrue);
      expect(CountEntry.fromJson({'source': 'Manual'}).isOnPhone, isFalse);
    });
  });

  group('Colour tokens', () {
    test('text holds 4.5:1 on every ground it is used on, in both themes', () {
      for (final c in [PmColors.light, PmColors.dark]) {
        for (final ground in [c.bg, c.surface, c.surfaceSunken]) {
          expect(contrast(c.ink, ground), greaterThanOrEqualTo(4.5));
          expect(contrast(c.inkMuted, ground), greaterThanOrEqualTo(4.5));
          expect(contrast(c.actionStrong, ground), greaterThanOrEqualTo(4.5));
        }
        expect(contrast(c.onAction, c.action), greaterThanOrEqualTo(4.5));
        expect(
            contrast(c.onInverse, c.surfaceInverse), greaterThanOrEqualTo(4.5));
        expect(contrast(c.onInverseMuted, c.surfaceInverse),
            greaterThanOrEqualTo(4.5));
        for (final t in PmTone.values.where((t) => t != PmTone.neutral)) {
          final tone = c.tone(t);
          expect(contrast(tone.strong, tone.tint), greaterThanOrEqualTo(4.5),
              reason: '$t text on its tint');
        }
        expect(contrast(c.borderStrong, c.surface), greaterThanOrEqualTo(3));
      }
    });
  });

  group('Components', () {
    testWidgets('filter bar shows counts and reports the chosen option',
        (tester) async {
      String? chosen;
      await tester.pumpWidget(_host(PmFilterBar<String>(
        value: 'to',
        onChanged: (v) => chosen = v,
        options: const [
          PmFilterOption('to', 'To count', count: 30),
          PmFilterOption('check', 'Check', count: 1, alert: true),
        ],
      )));
      expect(find.text('To count'), findsOneWidget);
      expect(find.text('30'), findsOneWidget);
      await tester.tap(find.text('Check'));
      expect(chosen, 'check');
    });

    testWidgets('stepper changes by one and never goes below zero',
        (tester) async {
      var value = 1;
      await tester.pumpWidget(StatefulBuilder(
        builder: (context, set) => _host(PmStepper(
          value: value,
          onChanged: (v) => set(() => value = v),
        )),
      ));
      await tester.tap(find.byTooltip('One fewer'));
      await tester.pump();
      expect(value, 0);
      await tester.tap(find.byTooltip('One fewer'));
      await tester.pump();
      expect(value, 0);
      await tester.tap(find.byTooltip('One more'));
      await tester.pump();
      expect(value, 1);
    });

    testWidgets('status chips carry a word as well as a colour',
        (tester) async {
      await tester.pumpWidget(_host(const PmStatusChip(
          label: 'Scale lost',
          tone: PmTone.danger,
          icon: Icons.bluetooth_disabled)));
      expect(find.text('Scale lost'), findsOneWidget);
      expect(find.byIcon(Icons.bluetooth_disabled), findsOneWidget);
    });

    testWidgets('the scale dock announces its state', (tester) async {
      final semantics = tester.ensureSemantics();
      await tester.pumpWidget(_host(
          PmScaleDock(
            state: PmDockState.stable,
            stripLabel: 'Stable',
            stripTrailing: '612 g',
            child: FilledButton(
                onPressed: () {}, child: const Text('Accept and next')),
          ),
          theme: AppTheme.dark));
      expect(find.bySemanticsLabel('Stable'), findsOneWidget);
      expect(find.text('612 g'), findsOneWidget);
      semantics.dispose();
    });

    testWidgets(
        'product image falls back to a bottle icon without a usable URL',
        (tester) async {
      await tester.pumpWidget(_host(const Column(children: [
        PmProductImage(url: null),
        PmProductImage(url: 'http://insecure.example/bottle.png'),
      ])));
      expect(find.byIcon(Icons.liquor_outlined), findsNWidgets(2));
      expect(find.byType(Image), findsNothing);
    });
  });
}
