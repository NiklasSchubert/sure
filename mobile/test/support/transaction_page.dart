import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sure_mobile/fork/transaction_amount_text.dart';

import 'calculator.dart';

/// The fields of a transaction's page.
/// Only while the amount can be edited, as a locked one is no button.
final amountButton = find.ancestor(
  of: find.byType(TransactionAmountText),
  matching: find.byWidgetPredicate(
    (widget) => widget is Semantics && widget.properties.label == 'Change amount',
  ),
);
final nameField = find.widgetWithText(TextFormField, 'Name');
final notesField = find.widgetWithText(TextFormField, 'Notes');

Future<void> enterAmount(WidgetTester tester, String amount) async {
  await tester.ensureVisible(amountButton);
  await tester.tap(amountButton);
  await tester.pumpAndSettle();
  await typeOnCalculator(tester, amount);
  await confirmCalculator(tester);
}

/// Unfolds the rarely used actions, or folds them away.
Future<void> toggleMore(WidgetTester tester) async {
  final more = find.widgetWithText(ListTile, 'More');
  await tester.ensureVisible(more);
  await tester.pumpAndSettle();
  await tester.tap(more);
  await tester.pumpAndSettle();
}
