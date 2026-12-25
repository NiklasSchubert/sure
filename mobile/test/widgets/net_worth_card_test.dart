import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:sure_mobile/providers/privacy_provider.dart';
import 'package:sure_mobile/fork/app_look.dart';
import 'package:sure_mobile/fork/sheet_body.dart';
import 'package:sure_mobile/theme/sure_theme.dart';
import 'package:sure_mobile/widgets/net_worth_card.dart';

import '../support/ink.dart';
import '../support/sure_palette.dart';

void main() {
  Future<void> pump(
    WidgetTester tester, {
    Brightness brightness = Brightness.light,
    Map<String, double> assets = const {'USD': 125000.0},
  }) {
    return tester.pumpWidget(
      ChangeNotifierProvider<PrivacyProvider>(
        create: (_) => PrivacyProvider(initialHidden: false),
        child: MaterialApp(
          theme:
              brightness == Brightness.light ? SureTheme.light : SureTheme.dark,
          home: Scaffold(
            body: ListView(children: [NetWorthCard(
              assetTotalsByCurrency: assets,
              liabilityTotalsByCurrency: const {'USD': 32000.0},
              currentFilter: AccountFilter.all,
              onFilterChanged: (_) {},
              formatAmount: (currency, amount) =>
                  '\$${amount.toStringAsFixed(0)} $currency',
              netWorthFormatted: '\$93,000',
            )]),
          ),
        ),
      ),
    );
  }

  // The hero card must resolve the canonical Sure card chrome (mirrors
  // SureCard) in both themes, so a token regression in either mode is caught.
  for (final (brightness, tokens) in [
    (Brightness.light, lightPalette),
    (Brightness.dark, darkPalette),
  ]) {
    testWidgets('net worth card paints Sure card chrome from tokens (${brightness.name})',
        (tester) async {
      await pump(tester, brightness: brightness);

      final deco = tester
          .widget<Container>(
            find.byKey(const ValueKey('netWorthCardChrome')),
          )
          .decoration as BoxDecoration;

      expect(deco.color, tokens.container);
      expect(deco.border, isNull);
      expect(deco.borderRadius, AppRadii.cardBorder);
      expect(find.text('\$93,000'), findsOneWidget);
    });
  }

  testWidgets('the ink of a half ends at the corner of the card', (tester) async {
    await pump(tester);
    final half = tester.getRect(
      find.ancestor(of: find.text('\$125000 USD'), matching: find.byType(InkWell)),
    );
    final resting = await ScreenPixels.read(tester);
    final gesture = await tester.startGesture(half.center);
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump(const Duration(milliseconds: 300));
    final pressed = await ScreenPixels.read(tester);
    await gesture.cancel();
    await tester.pumpAndSettle();

    expect(pressed.differsAt(resting, half.topLeft + const Offset(1, 1)), isTrue);
    expect(pressed.differsAt(resting, half.bottomLeft + const Offset(1, -2)), isFalse);
  });

  testWidgets('the last currency of a half stays clear of the navigation bar', (tester) async {
    const navigationBar = 48.0;
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(360, 640)
      ..padding = const FakeViewPadding(bottom: navigationBar)
      ..viewPadding = const FakeViewPadding(bottom: navigationBar);
    addTearDown(tester.view.reset);
    await pump(tester, assets: {for (var i = 1; i <= 20; i++) 'C$i': 1000.0 - i});

    await tester.longPress(find.textContaining('C1').first);
    await tester.pumpAndSettle();
    expect(find.widgetWithText(SheetBody, 'Assets'), findsOneWidget);
    expect(find.text('C1'), findsOneWidget);

    await tester.dragUntilVisible(
      find.text('C20'),
      find.byType(CustomScrollView),
      const Offset(0, -200),
    );
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -1000));
    await tester.pumpAndSettle();
    expect(find.text(r'$980 C20'), findsOneWidget);
    expect(tester.getRect(find.text('C20')).bottom, lessThan(640 - navigationBar));
  });
}
