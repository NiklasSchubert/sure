import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sure_mobile/fork/transaction_amount_field.dart';

/// The fields of a transaction's page.
final amountField =
    find.descendant(of: find.byType(TransactionAmountField), matching: find.byType(TextFormField));
final nameField = find.widgetWithText(TextFormField, 'Name');
final notesField = find.widgetWithText(TextFormField, 'Notes');

/// Unfolds the rarely used actions, or folds them away.
Future<void> toggleMore(WidgetTester tester) async {
  final more = find.widgetWithText(ListTile, 'More');
  await tester.ensureVisible(more);
  await tester.pumpAndSettle();
  await tester.tap(more);
  await tester.pumpAndSettle();
}
