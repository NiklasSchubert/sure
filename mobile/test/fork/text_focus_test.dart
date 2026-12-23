import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sure_mobile/fork/text_focus.dart';

void main() {
  bool hasFocus(WidgetTester tester) => tester
      .state<EditableTextState>(find.byType(EditableText, skipOffstage: false).first)
      .widget
      .focusNode
      .hasFocus;

  Future<void> pumpPage(WidgetTester tester, void Function(BuildContext context) open) async {
    await tester.pumpWidget(
      MaterialApp(
        navigatorObservers: [TextFocusRelease()],
        home: Scaffold(
          body: Builder(
            builder: (context) => Column(
              children: [
                const TextField(),
                TextButton(onPressed: () => open(context), child: const Text('open')),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.byType(TextField));
    await tester.pump();
    expect(hasFocus(tester), isTrue);
    expect(tester.testTextInput.isVisible, isTrue);
  }

  final routes = <String, void Function(BuildContext context)>{
    'page': (context) => Navigator.of(context).push(
          MaterialPageRoute<void>(builder: (_) => const Scaffold(body: Text('opened'))),
        ),
    'dialog': (context) => showDialog<void>(
          context: context,
          builder: (_) => const AlertDialog(content: Text('opened')),
        ),
    'sheet': (context) => showModalBottomSheet<void>(
          context: context,
          builder: (_) => const Text('opened'),
        ),
  };

  for (final MapEntry(key: kind, value: open) in routes.entries) {
    testWidgets('a field does not regain the focus when a $kind closes', (tester) async {
      await pumpPage(tester, open);
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.text('opened'), findsOneWidget);
      expect(hasFocus(tester), isFalse);

      Navigator.of(tester.element(find.text('opened'))).pop();
      await tester.pumpAndSettle();
      expect(hasFocus(tester), isFalse);
      expect(tester.testTextInput.isVisible, isFalse);
    });
  }

  testWidgets('a field that opens focused keeps the focus', (tester) async {
    await pumpPage(
      tester,
      (context) => showDialog<void>(
        context: context,
        builder: (_) => const AlertDialog(content: TextField(key: Key('inner'), autofocus: true)),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    final inner = find.descendant(
      of: find.byKey(const Key('inner')),
      matching: find.byType(EditableText),
    );
    expect(tester.state<EditableTextState>(inner).widget.focusNode.hasFocus, isTrue);
  });
}
