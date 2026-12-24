import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sure_mobile/fork/app_look.dart';
import 'package:sure_mobile/theme/sure_theme.dart';
import 'package:sure_mobile/widgets/sure_card.dart';

import '../support/contrast.dart';
import '../support/sure_palette.dart';

void main() {
  Future<void> pump(WidgetTester tester, Widget child,
      {Brightness brightness = Brightness.light}) {
    return tester.pumpWidget(
      MaterialApp(
        theme:
            brightness == Brightness.light ? SureTheme.light : SureTheme.dark,
        home: Scaffold(body: child),
      ),
    );
  }

  BoxDecoration decorationOf(WidgetTester tester) => tester
      .widget<Container>(
        find
            .descendant(of: find.byType(SureCard), matching: find.byType(Container))
            .first,
      )
      .decoration as BoxDecoration;

  // Brightness-aware by contract — assert the chrome resolves the right palette
  // in both themes so a token regression in either mode is caught.
  for (final (brightness, tokens) in [
    (Brightness.light, lightPalette),
    (Brightness.dark, darkPalette),
  ]) {
    testWidgets('paints the Sure card chrome from tokens (${brightness.name})',
        (tester) async {
      await pump(tester, const SureCard(child: Text('Body')),
          brightness: brightness);

      final deco = decorationOf(tester);
      expect(deco.color, tokens.container);
      expect(deco.border, isNull);
      expect(deco.borderRadius, AppRadii.cardBorder);
      expect(deco.boxShadow, isNull);
      expect(find.text('Body'), findsOneWidget);
    });
  }

  for (final (brightness, tokens) in [
    (Brightness.light, lightPalette),
    (Brightness.dark, darkPalette),
  ]) {
    testWidgets('elevated: false is visible on the page and on a card (${brightness.name})',
        (tester) async {
      await pump(tester, const SureCard(elevated: false, child: Text('Body')),
          brightness: brightness);

      final deco = decorationOf(tester);
      final border = (deco.border as Border).top.color;
      expect(contrast(deco.color!, tokens.surface), greaterThanOrEqualTo(visibleSurface));
      expect(contrast(deco.color!, tokens.surfaceInset), greaterThanOrEqualTo(visibleSurface));
      expect(contrast(border, tokens.surface), greaterThanOrEqualTo(visibleSurface));
      expect(contrast(border, tokens.container), greaterThanOrEqualTo(visibleSurface));
    });
  }

  testWidgets('onTap fires and is clipped to the card (InkWell present)',
      (tester) async {
    var taps = 0;
    await pump(
      tester,
      SureCard(onTap: () => taps++, child: const Text('Tap me')),
    );
    final inkWell = tester.widget<InkWell>(find.byType(InkWell));
    expect(inkWell.borderRadius, AppRadii.cardBorder);
    await tester.tap(find.text('Tap me'));
    expect(taps, 1);
  });

  testWidgets('is non-interactive without onTap (no InkWell)', (tester) async {
    await pump(tester, const SureCard(child: Text('Body')));
    expect(find.byType(InkWell), findsNothing);
  });
}
