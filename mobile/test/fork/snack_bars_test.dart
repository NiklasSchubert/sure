import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sure_mobile/fork/app_accent.dart';
import 'package:sure_mobile/fork/snack_bars.dart';
import 'package:sure_mobile/theme/sure_theme.dart';

import '../support/contrast.dart';
import '../support/messages.dart';
import 'support/app_fonts.dart';
import 'support/phone_harness.dart';

void main() {
  setUpAll(loadAppFonts);

  Future<ScaffoldMessengerState> pump(WidgetTester tester, {ThemeData? theme}) async {
    usePhone(tester);
    await tester.pumpWidget(
      MaterialApp(
        theme: theme ?? SureTheme.light,
        home: Scaffold(
          floatingActionButton: FloatingActionButton(onPressed: () {}),
          bottomNavigationBar: NavigationBar(
            destinations: const [
              NavigationDestination(icon: Icon(Icons.home), label: 'Home'),
              NavigationDestination(icon: Icon(Icons.more_horiz), label: 'More'),
            ],
          ),
        ),
      ),
    );
    return tester.state(find.byType(ScaffoldMessenger));
  }

  for (final accent in AppAccent.values) {
    for (final brightness in Brightness.values) {
      test('texts of messages are readable with ${accent.name} in ${brightness.name} mode', () {
        final colors = SureTheme.fromAccent(accent.color, brightness).colorScheme;
        for (final (text, surface) in [
          (colors.onErrorContainer, colors.errorContainer),
          (colors.onInverseSurface, colors.inverseSurface),
          (colors.inversePrimary, colors.inverseSurface),
        ]) {
          expect(contrast(text, surface), greaterThanOrEqualTo(4.5));
        }
      });
    }
  }

  testWidgets('an error and a plain message differ in color, not in place', (tester) async {
    final messenger = await pump(tester);
    messenger.showSnackBar(const SnackBar(content: Text('Saved')));
    await tester.pumpAndSettle();
    expectPlainMessage(tester, 'Saved');
    final plain = tester.getRect(find.text('Saved'));

    messenger
      ..clearSnackBars()
      ..showError('Saved');
    await tester.pumpAndSettle();
    expectErrorMessage(tester, 'Saved');
    expect(tester.getRect(find.text('Saved')), plain);
  });

  testWidgets('a message covers neither the navigation nor the button', (tester) async {
    final messenger = await pump(tester);
    messenger.showError('No connection to the server');
    await tester.pumpAndSettle();

    final message = tester.getRect(find.byType(SnackBar));
    expect(message.overlaps(tester.getRect(find.byType(NavigationBar))), isFalse);
    expect(find.byType(FloatingActionButton).hitTestable(), findsOneWidget);
    expect(find.text('More').hitTestable(), findsOneWidget);
  });

  testWidgets('the action of an error moves below the text when it is large', (tester) async {
    final messenger = await pump(tester);
    // On a narrower phone it is below the text at once
    tester.view.physicalSize = const Size(412, 892);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    Future<(Rect, Rect)> show({required double textScale}) async {
      tester.platformDispatcher.textScaleFactorTestValue = textScale;
      await tester.pump();
      messenger
        ..clearSnackBars()
        ..showError('Failed', action: SnackBarAction(label: 'Rückgängig', onPressed: () {}));
      await tester.pumpAndSettle();
      return (tester.getRect(find.text('Failed')), tester.getRect(find.text('Rückgängig')));
    }

    final (text, action) = await show(textScale: 1);
    expect(action.center.dy, moreOrLessEquals(text.center.dy, epsilon: 1));

    final (largeText, largeAction) = await show(textScale: 2);
    expect(largeAction.top, greaterThan(largeText.bottom));
  });

  testWidgets('the action of an error closes it and runs once', (tester) async {
    var undone = 0;
    final messenger = await pump(tester);
    messenger.showError(
      'Failed',
      action: SnackBarAction(label: 'Undo', onPressed: () => undone++),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Undo'));
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(undone, 1);
    expect(find.text('Failed'), findsNothing);
  });

  for (final (reader, isAccessible, stays) in [
    ('with a screen reader', true, findsOneWidget),
    ('without a screen reader', false, findsNothing),
  ]) {
    testWidgets('$reader an error with an action ${isAccessible ? 'stays' : 'goes'}',
        (tester) async {
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          FakeAccessibilityFeatures(accessibleNavigation: isAccessible);
      addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
      final messenger = await pump(tester);
      messenger.showError('Failed', action: SnackBarAction(label: 'Undo', onPressed: () {}));
      await tester.pumpAndSettle();
      expect(find.text('Undo'), findsOneWidget);

      await tester.pump(const Duration(minutes: 1));
      await tester.pumpAndSettle();
      expect(find.text('Undo'), stays);
    });
  }
}
