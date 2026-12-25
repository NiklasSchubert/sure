import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sure_mobile/fork/amount_calculator.dart';

final calculator = find.byType(AmountCalculator);

/// The key with [symbol] on it, such as "7" or "×".
Finder calculatorKey(String symbol) => find.descendant(
      of: calculator,
      matching: find.ancestor(of: find.text(symbol), matching: find.byType(InkWell)),
    );

final backspaceKey = find.descendant(
  of: calculator,
  matching: find.byIcon(Icons.backspace_outlined),
);

final confirmKey = find.descendant(of: calculator, matching: find.byType(FilledButton));

Future<void> typeOnCalculator(WidgetTester tester, String symbols) async {
  for (final symbol in symbols.split('')) {
    await tester.tap(calculatorKey(symbol).last);
    await tester.pump();
  }
}

Future<void> confirmCalculator(WidgetTester tester) async {
  await tester.tap(confirmKey);
  await tester.pumpAndSettle();
}
