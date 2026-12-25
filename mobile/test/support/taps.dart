import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sure_mobile/fork/ink_above.dart';
import 'package:sure_mobile/fork/recurring_form_fields.dart';

/// Taps the control that shows [content]. The ink of some controls lies over what they
/// contain, so a tap on a text within would warn that it does not reach the text.
Future<void> tapControl(WidgetTester tester, Finder content) =>
    tester.tap(controlAround(content));

/// The control around [content] that takes its taps, or [content] where none lies over it.
Finder controlAround(Finder content) {
  final control = find.ancestor(of: content, matching: find.byWidgetPredicate(_liesOverContent));
  return control.evaluate().isEmpty ? content : control.first;
}

bool _liesOverContent(Widget widget) =>
    widget is InkAbove || widget is RecurringTapField || widget is RecurringSelect;
