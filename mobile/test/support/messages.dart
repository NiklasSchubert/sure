import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sure_mobile/fork/recurring_form_fields.dart';

/// [text] is shown as what went wrong, in the colors of the theme for that.
void expectErrorMessage(WidgetTester tester, String text) =>
    expect(_surfaceOf(tester, text), _colorsOf(tester).errorContainer);

/// [text] is shown in a plain snack bar.
void expectPlainMessage(WidgetTester tester, String text) =>
    expect(_surfaceOf(tester, text), _colorsOf(tester).inverseSurface);

ColorScheme _colorsOf(WidgetTester tester) =>
    Theme.of(tester.element(find.byType(SnackBar))).colorScheme;

Color? _surfaceOf(WidgetTester tester, String text) {
  final message = find.descendant(of: find.byType(SnackBar), matching: find.text(text));
  final surface = find.ancestor(of: message, matching: find.byType(Material)).first;
  return tester.widget<Material>(surface).color;
}

/// [text] is shown in the bar of the form with the button that saves, which no message
/// covers.
void expectErrorInSaveBar(WidgetTester tester, String text) {
  final bar = find.byType(RecurringSaveBar);
  expect(find.descendant(of: bar, matching: find.text(text)), findsOneWidget);
  expect(find.byType(SnackBar), findsNothing);
  expect(find.descendant(of: bar, matching: find.byType(FilledButton)).hitTestable(), findsOneWidget);
}
