import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sure_mobile/fork/busy.dart';

/// Lets a route or message finish its animation while a spinner, which never
/// settles, is on screen.
Future<void> pumpAnimations(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(seconds: 1));
}

/// Leaves the screen while its request still runs.
Future<void> leaveScreen(WidgetTester tester) async {
  final navigator = tester.state<NavigatorState>(find.byType(Navigator).first);
  unawaited(
    navigator.pushAndRemoveUntil(
      MaterialPageRoute<void>(builder: (_) => const Scaffold(body: Text('elsewhere'))),
      (_) => false,
    ),
  );
  await pumpAnimations(tester);
  expect(find.text('elsewhere'), findsOneWidget);
}

/// The spinner within the control that shows [text].
Finder spinnerIn<T extends Widget>(String text) =>
    find.descendant(of: find.widgetWithText(T, text), matching: find.byType(BusySpinner));
