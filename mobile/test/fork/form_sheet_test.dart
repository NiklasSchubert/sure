import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sure_mobile/fork/form_sheet.dart';
import 'package:sure_mobile/fork/unsaved_edits_guard.dart';

import '../support/unsaved_edits.dart';

class _Form extends StatefulWidget {
  final bool isSaving;

  const _Form({required this.isSaving});

  @override
  State<_Form> createState() => _FormState();
}

class _FormState extends State<_Form> {
  final _entry = TextEditingController();

  @override
  void dispose() {
    _entry.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => UnsavedEditsGuard(
        entries: [_entry],
        hasUnsavedEdits: () => _entry.text.isNotEmpty,
        staysOpen: widget.isSaving,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('Title'),
            TextField(controller: _entry),
            const SizedBox(height: 200),
            TextButton(
              onPressed: () => Navigator.of(context).maybePop('left'),
              child: const Text('Leave'),
            ),
          ],
        ),
      );
}

void main() {
  final title = find.text('Title');
  Object? outcome;

  Future<void> openSheet(
    WidgetTester tester, {
    bool isSaving = false,
    Widget Function(Widget form)? around,
  }) async {
    outcome = 'open';
    final form = _Form(isSaving: isSaving);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async => outcome = await showFormSheet<Object>(
                context,
                hasSurface: around == null,
                builder: (_) => around?.call(form) ?? form,
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(title, findsOneWidget);
  }

  Future<void> type(WidgetTester tester) async {
    await tester.enterText(find.byType(TextField), 'Typed');
    await tester.pumpAndSettle();
  }

  final waysToLeave = <String, Future<void> Function(WidgetTester tester)>{
    'a swipe': (tester) => tester.fling(title, const Offset(0, 100), 1500),
    'a slow drag': (tester) =>
        tester.timedDrag(title, const Offset(0, 250), const Duration(seconds: 2)),
    'a tap beside it': tapBesideSheet,
    'the system back button': (tester) async => tester.binding.handlePopRoute(),
  };

  for (final MapEntry(key: way, value: leave) in waysToLeave.entries) {
    testWidgets('$way asks about edits and leaves the sheet in place', (tester) async {
      await openSheet(tester);
      final position = tester.getTopLeft(title);
      await type(tester);
      await leave(tester);
      await tester.pumpAndSettle();
      expect(discardQuestion, findsOneWidget);
      expect(tester.getTopLeft(title), position);

      await tester.tap(find.text('Keep editing'));
      await tester.pumpAndSettle();
      await expectQuestionBeforeLeaving(tester, title, leave: leave);
      expect(outcome, isNull);
    });

    testWidgets('$way closes a sheet without edits', (tester) async {
      await openSheet(tester);
      await expectNoQuestionBeforeLeaving(tester, title, leave: leave);
      expect(outcome, isNull);
    });

    testWidgets('$way does not close a sheet that saves', (tester) async {
      await openSheet(tester, isSaving: true);
      await leave(tester);
      await tester.pumpAndSettle();
      expect(title, findsOneWidget);
      expect(discardQuestion, findsNothing);
    });
  }

  testWidgets('a short drag brings the sheet back', (tester) async {
    await openSheet(tester);
    final position = tester.getTopLeft(title);
    await tester.timedDrag(title, const Offset(0, 60), const Duration(seconds: 1));
    await tester.pumpAndSettle();

    expect(tester.getTopLeft(title), position);
    expect(outcome, 'open');
  });

  testWidgets('leaving with an outcome keeps it through the question', (tester) async {
    await openSheet(tester);
    await type(tester);
    await tester.tap(find.text('Leave'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Discard'));
    await tester.pumpAndSettle();

    expect(outcome, 'left');
  });

  group('a sheet that shrinks when its content is dragged', () {
    Widget scrollable(Widget form) => DraggableScrollableSheet(
          initialChildSize: 0.9,
          minChildSize: 0.5,
          maxChildSize: 0.95,
          expand: false,
          builder: (_, controller) => SingleChildScrollView(controller: controller, child: form),
        );
    Future<void> shrink(WidgetTester tester) =>
        tester.timedDrag(title, const Offset(0, 500), const Duration(seconds: 1));

    testWidgets('asks about edits and grows back', (tester) async {
      await openSheet(tester, around: scrollable);
      final position = tester.getTopLeft(title);
      await type(tester);
      await shrink(tester);
      await tester.pumpAndSettle();
      expect(discardQuestion, findsOneWidget);
      await tester.tap(find.text('Keep editing'));
      await tester.pumpAndSettle();

      expect(tester.getTopLeft(title), position);
      await expectQuestionBeforeLeaving(tester, title, leave: shrink);
    });

    testWidgets('closes without edits', (tester) async {
      await openSheet(tester, around: scrollable);
      await expectNoQuestionBeforeLeaving(tester, title, leave: shrink);
    });
  });
}
