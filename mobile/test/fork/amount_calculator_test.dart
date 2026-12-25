import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sure_mobile/fork/amount_calculator.dart';
import 'package:sure_mobile/fork/calculator_input.dart';
import 'package:sure_mobile/l10n/app_localizations.dart';
import 'package:sure_mobile/theme/sure_theme.dart';

import '../support/calculator.dart';
import '../support/unsaved_edits.dart';
import 'support/app_fonts.dart';

void main() {
  late List<String?> answers;

  setUpAll(loadAppFonts);
  setUp(() => answers = []);

  Future<void> open(
    WidgetTester tester, {
    String? amount,
    String currency = 'EUR',
    bool needsPositive = false,
    Locale locale = const Locale('en', 'US'),
    Size size = const Size(412, 915),
    double textScale = 1,
  }) async {
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    tester.platformDispatcher
      ..localeTestValue = locale
      ..localesTestValue = [locale]
      ..textScaleFactorTestValue = textScale;
    addTearDown(tester.platformDispatcher.clearAllTestValues);

    await tester.pumpWidget(
      MaterialApp(
        theme: SureTheme.light,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: Center(
            child: Builder(
              builder: (context) => TextButton(
                onPressed: () async => answers.add(
                  await showAmountCalculator(
                    context,
                    initialInput: CalculatorInput.startingWithStored(amount),
                    currency: currency,
                    needsPositive: needsPositive,
                  ),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  bool canConfirm(WidgetTester tester) =>
      tester.widget<FilledButton>(confirmKey).onPressed != null;

  testWidgets('shows the calculation with its result, and returns that', (tester) async {
    await open(tester, amount: '12.5');
    expect(find.text('€12.50'), findsOneWidget);

    await typeOnCalculator(tester, '+3');
    expect(find.text('12.50 + 3'), findsOneWidget);
    expect(find.text('€15.50'), findsOneWidget);

    await typeOnCalculator(tester, '×2');
    expect(find.text('€18.50'), findsOneWidget);
    await confirmCalculator(tester);
    expect(answers, ['18.5']);
    expect(calculator, findsNothing);
  });

  testWidgets('uses the separators of a German phone', (tester) async {
    await open(tester, locale: const Locale('de', 'DE'));
    await typeOnCalculator(tester, '1234,5');
    expect(find.text('1.234,5\u00a0€'), findsOneWidget);

    await typeOnCalculator(tester, '÷2');
    expect(find.text('1.234,5 ÷ 2'), findsOneWidget);
    expect(find.text('617,25\u00a0€'), findsOneWidget);
    expect(find.text('Übernehmen'), findsOneWidget);
    await confirmCalculator(tester);
    expect(answers, ['617.25']);
  });

  testWidgets('a number with more decimals than the currency shows what it becomes',
      (tester) async {
    await open(tester, currency: 'JPY');
    await typeOnCalculator(tester, '99.5');
    expect(find.text('99.5'), findsOneWidget);
    expect(find.text('¥100'), findsOneWidget);
    await confirmCalculator(tester);
    expect(answers, ['100']);
  });

  testWidgets('backspace deletes one character, or everything on a long press', (tester) async {
    await open(tester, amount: '12.5');
    await tester.tap(backspaceKey);
    await tester.pump();
    expect(find.text('€12.5'), findsOneWidget);

    await tester.longPress(backspaceKey);
    await tester.pump();
    expect(find.text('€0'), findsOneWidget);
    expect(canConfirm(tester), isFalse);
  });

  testWidgets('says what is wrong and offers nothing to confirm', (tester) async {
    await open(tester);
    for (final (keys, problem) in [
      ('5÷0', "You can't divide by zero"),
      ('5−6', "The amount can't be below zero"),
      ('999999999999999×9', 'This amount is too large'),
    ]) {
      await typeOnCalculator(tester, keys);
      expect(find.text(problem), findsOneWidget);
      expect(canConfirm(tester), isFalse);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      expect(calculator, findsOneWidget);

      await tester.longPress(backspaceKey);
      await tester.pump();
      expect(find.text(problem), findsNothing);
    }
    expect(answers, isEmpty);
  });

  testWidgets('zero is refused only where it makes no sense', (tester) async {
    await open(tester);
    await typeOnCalculator(tester, '0');
    await confirmCalculator(tester);
    expect(answers, ['0']);

    await open(tester, needsPositive: true);
    await typeOnCalculator(tester, '0');
    expect(canConfirm(tester), isFalse);
    expect(find.text('Enter an amount above zero'), findsNothing);
    await typeOnCalculator(tester, '+0');
    expect(find.text('Enter an amount above zero'), findsOneWidget);
    await typeOnCalculator(tester, '.01');
    expect(canConfirm(tester), isTrue);
  });

  for (final (way, leave) in [
    ('a tap beside it', tapBesideSheet),
    ('Escape', (WidgetTester tester) => tester.sendKeyEvent(LogicalKeyboardKey.escape)),
    ('back', (WidgetTester tester) => tester.binding.handlePopRoute()),
  ]) {
    testWidgets('$way closes it without an amount', (tester) async {
      await open(tester, amount: '12.5');
      await typeOnCalculator(tester, '7');
      await leave(tester);
      await tester.pumpAndSettle();
      expect(calculator, findsNothing);
      expect(answers, [null]);
    });
  }

  testWidgets('a keyboard types, deletes and confirms', (tester) async {
    await open(tester);
    for (final key in [
      LogicalKeyboardKey.digit1,
      LogicalKeyboardKey.numpad2,
      LogicalKeyboardKey.comma,
      LogicalKeyboardKey.digit5,
      LogicalKeyboardKey.numpadMultiply,
      LogicalKeyboardKey.digit4,
      LogicalKeyboardKey.digit4,
      LogicalKeyboardKey.backspace,
      LogicalKeyboardKey.minus,
      LogicalKeyboardKey.numpad1,
    ]) {
      await tester.sendKeyEvent(key);
    }
    await tester.pump();
    expect(find.text('12.5 × 4 − 1'), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.delete);
    await tester.sendKeyEvent(LogicalKeyboardKey.digit8);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(answers, ['8']);
  });

  testWidgets('Enter on a focused key presses that key', (tester) async {
    await open(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.digit4);
    Focus.of(tester.element(calculatorKey('7').last)).unfocus();
    final keyFocus = Focus.of(tester.element(find.text('7')));
    keyFocus.requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.text('€47'), findsOneWidget);
    expect(answers, isEmpty);
  });

  testWidgets('a screen reader gets names for the keys and hears the result', (tester) async {
    final semantics = tester.ensureSemantics();
    await open(tester);
    for (final name in ['7', 'plus', 'minus', 'times', 'divided by', 'Decimal separator']) {
      expect(
        find.semantics.byLabel(name).evaluate().single,
        containsSemantics(isButton: true, hasTapAction: true),
        reason: name,
      );
    }
    expect(
      find.semantics.byLabel('Delete last character').evaluate().single,
      containsSemantics(isButton: true, hasTapAction: true, hasLongPressAction: true),
    );

    await typeOnCalculator(tester, '12÷4');
    expect(find.semantics.byLabel('12 divided by 4'), findsOne);
    expect(
      find.semantics.byLabel('€3.00').evaluate().single,
      containsSemantics(isLiveRegion: true),
    );
    await typeOnCalculator(tester, '−5');
    expect(
      find.semantics.byLabel("The amount can't be below zero").evaluate().single,
      containsSemantics(isLiveRegion: true),
    );
    semantics.dispose();
  });

  testWidgets('the keys are announced as disabled while it is busy', (tester) async {
    final semantics = tester.ensureSemantics();
    for (final isBusy in [false, true]) {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AmountCalculator(
              initialInput: CalculatorInput.empty,
              currency: 'EUR',
              needsPositive: true,
              confirmLabel: 'Save',
              isBusy: isBusy,
              onConfirmed: (_) {},
              displayBuilder: (_, display) => display,
            ),
          ),
        ),
      );
      for (final name in ['7', 'plus', 'Decimal separator', 'Delete last character']) {
        expect(
          find.semantics.byLabel(name).evaluate().single,
          containsSemantics(hasEnabledState: true, isEnabled: !isBusy),
          reason: name,
        );
      }
    }
    semantics.dispose();
  });

  for (final (name, size, textScale) in [
    ('a phone', const Size(412, 915), 1.0),
    ('a small phone with large text', const Size(320, 640), 2.0),
    ('a phone on its side', const Size(915, 412), 1.0),
    ('a small phone on its side with large text', const Size(640, 320), 2.0),
  ]) {
    testWidgets('fits $name', (tester) async {
      await open(tester, size: size, textScale: textScale, locale: const Locale('de', 'DE'));
      final keys = [
        for (final symbol in ['1', '9', '0', ',', '÷', '+']) calculatorKey(symbol).last,
      ];
      for (final target in [...keys, confirmKey]) {
        expect(target.hitTestable(), findsOneWidget);
        expect(tester.getSize(target).height, greaterThanOrEqualTo(48));
      }
      final keyTops = tester.getTopLeft(keys.first).dy;

      await typeOnCalculator(tester, '123456789012345×2−99÷0');
      expect(tester.takeException(), isNull);
      expect(tester.getTopLeft(keys.first).dy, keyTops);
    });
  }
}
