import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

final discardQuestion = find.text('Discard your changes?');

Future<void> tapBesideSheet(WidgetTester tester) => tester.tapAt(const Offset(5, 5));

/// Leaves [form], which holds edits, twice: first the user stays, then goes.
Future<void> expectQuestionBeforeLeaving(
  WidgetTester tester,
  Finder form, {
  Future<void> Function(WidgetTester tester)? leave,
}) async {
  Future<void> answer(String choice) async {
    await (leave?.call(tester) ?? tester.pageBack());
    await tester.pumpAndSettle();
    expect(discardQuestion, findsOneWidget);
    await tester.tap(find.widgetWithText(TextButton, choice));
    await tester.pumpAndSettle();
    expect(discardQuestion, findsNothing);
  }

  await answer('Keep editing');
  expect(form, findsOneWidget);
  await answer('Discard');
  expect(form, findsNothing);
}

/// Leaves [form], which holds no edits.
Future<void> expectNoQuestionBeforeLeaving(
  WidgetTester tester,
  Finder form, {
  Future<void> Function(WidgetTester tester)? leave,
}) async {
  expect(form, findsOneWidget);
  await (leave?.call(tester) ?? tester.pageBack());
  await tester.pumpAndSettle();
  expect(discardQuestion, findsNothing);
  expect(form, findsNothing);
}
