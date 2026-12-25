import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sure_mobile/fork/category_avatar.dart';
import 'package:sure_mobile/fork/category_tile.dart';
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

/// Also in the form of a new transaction.
Future<void> enterAmount(WidgetTester tester, String amount) async {
  final shownAmount = find.byType(TransactionAmountText);
  await tester.ensureVisible(shownAmount);
  await tester.tap(shownAmount);
  await tester.pumpAndSettle();
  await typeOnCalculator(tester, amount);
  await confirmCalculator(tester);
}

/// Does the first step the button of a new transaction asks for.
Future<void> leaveUncategorized(WidgetTester tester) async {
  await tester.tapAt(tester.getCenter(find.byType(CategoryIconTile).first));
  await tester.pumpAndSettle();
  await tester.tap(find.byType(CategoryTile).first);
  await tester.pumpAndSettle();
}

/// Unfolds the rarely used actions, or folds them away.
Future<void> toggleMore(WidgetTester tester) async {
  final more = find.widgetWithText(ListTile, 'More');
  await tester.ensureVisible(more);
  await tester.pumpAndSettle();
  await tester.tap(more);
  await tester.pumpAndSettle();
}
