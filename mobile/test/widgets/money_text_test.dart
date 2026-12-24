import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sure_mobile/theme/sure_theme.dart';
import 'package:sure_mobile/widgets/money_text.dart';

import '../support/sure_palette.dart';

void main() {
  group('SureMoney.trendForAmount', () {
    test('null amount is neutral', () {
      expect(SureMoney.trendForAmount(null), MoneyTrend.neutral);
    });

    test('positive and zero are inflow, negative is outflow', () {
      expect(SureMoney.trendForAmount(12.5), MoneyTrend.inflow);
      expect(SureMoney.trendForAmount(0), MoneyTrend.inflow);
      expect(SureMoney.trendForAmount(-3), MoneyTrend.outflow);
    });
  });

  Future<BuildContext> pumpContext(WidgetTester tester, ThemeData theme) async {
    late BuildContext captured;
    await tester.pumpWidget(
      MaterialApp(
        theme: theme,
        home: Builder(
          builder: (context) {
            captured = context;
            return const SizedBox.shrink();
          },
        ),
      ),
    );
    return captured;
  }

  group('SureMoney.color resolves design-system tokens', () {
    testWidgets('light theme maps trends to success/destructive/subdued',
        (tester) async {
      final context = await pumpContext(tester, SureTheme.light);
      expect(SureMoney.color(context, MoneyTrend.inflow),
          lightPalette.success);
      expect(SureMoney.color(context, MoneyTrend.outflow),
          lightPalette.destructive);
      expect(SureMoney.color(context, MoneyTrend.neutral),
          lightPalette.textSubdued);
    });

    testWidgets('dark theme resolves the dark palette', (tester) async {
      final context = await pumpContext(tester, SureTheme.dark);
      expect(
          SureMoney.color(context, MoneyTrend.inflow), darkPalette.success);
      expect(SureMoney.color(context, MoneyTrend.outflow),
          darkPalette.destructive);
    });
  });

  group('MoneyText', () {
    testWidgets('applies semantic color and tabular figures', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: SureTheme.light,
          home: const Scaffold(
            body: MoneyText('+\$10.00', trend: MoneyTrend.inflow),
          ),
        ),
      );

      final text = tester.widget<Text>(find.text('+\$10.00'));
      expect(text.style?.color, lightPalette.success);
      expect(text.style?.fontFeatures,
          contains(const FontFeature.tabularFigures()));
    });
  });
}
