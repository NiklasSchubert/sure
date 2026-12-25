import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sure_mobile/fork/form_page.dart';
import 'package:sure_mobile/theme/sure_theme.dart';

import 'support/app_fonts.dart';
import 'support/phone_harness.dart';

void main() {
  setUpAll(loadAppFonts);

  const barHeight = 72.0;
  final form = GlobalKey<FormState>();
  final saveBar = find.byKey(const Key('bar'));

  Future<void> pump(WidgetTester tester, {bool isLocked = false, List<Widget>? fields}) =>
      tester.pumpWidget(
        MaterialApp(
          theme: SureTheme.light,
          home: Form(
            key: form,
            child: FormPage(
              title: 'Form',
              isLocked: isLocked,
              saveBar: const SizedBox(key: Key('bar'), height: barHeight),
              children: fields ??
                  [
                    TextFormField(
                      decoration: const InputDecoration(labelText: 'First'),
                      validator: (text) => (text ?? '').isEmpty ? 'First is missing' : null,
                    ),
                    const SizedBox(height: 2000),
                    TextFormField(
                      decoration: const InputDecoration(labelText: 'Last'),
                      validator: (text) => (text ?? '').isEmpty ? 'Last is missing' : null,
                    ),
                  ],
            ),
          ),
        ),
      );

  ScrollPosition scrolled(WidgetTester tester) =>
      tester.state<ScrollableState>(find.byType(Scrollable).first).position;

  testWidgets('a field far out of sight is validated and comes into view', (tester) async {
    usePhone(tester);
    await pump(tester);
    await tester.enterText(find.widgetWithText(TextFormField, 'First'), 'Entered');
    await tester.pumpAndSettle();
    scrolled(tester).jumpTo(0);
    await tester.pump();
    expect(tester.getRect(find.widgetWithText(TextFormField, 'Last')).top, greaterThan(phoneSize.height));

    expect(validateInView(form), isFalse);
    await tester.pumpAndSettle();
    expect(
      tester.getRect(find.text('Last is missing')).bottom,
      lessThanOrEqualTo(tester.getRect(saveBar).top),
    );
  });

  testWidgets('of several problems the first comes into view', (tester) async {
    usePhone(tester);
    await pump(tester);
    scrolled(tester).jumpTo(scrolled(tester).maxScrollExtent);
    await tester.pump();

    expect(validateInView(form), isFalse);
    await tester.pumpAndSettle();
    expect(
      tester.getRect(find.widgetWithText(TextFormField, 'First')).top,
      greaterThanOrEqualTo(tester.getRect(find.byType(AppBar)).bottom),
    );
  });

  testWidgets('the first problem comes into view on a page that brings its own scrolling',
      (tester) async {
    usePhone(tester);
    final form = GlobalKey<FormState>();
    Widget field(String name) => TextFormField(
          decoration: InputDecoration(labelText: name),
          validator: (_) => name == 'Second' ? 'Missing' : null,
        );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Form(
            key: form,
            child: SingleChildScrollView(
              child: Column(
                children: [
                  field('First'),
                  field('Second'),
                  const SizedBox(height: 2000),
                  field('Third'),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.ensureVisible(find.text('Third'));
    await tester.pumpAndSettle();
    expect(tester.getRect(find.text('Second')).bottom, lessThan(0));

    expect(validateInView(form), isFalse);
    await tester.pumpAndSettle();
    expect(tester.getRect(find.text('Second')).top, greaterThanOrEqualTo(0));
    expect(tester.getRect(find.text('Missing')).bottom, lessThanOrEqualTo(phoneSize.height));
  });

  testWidgets('valid fields stay where they are', (tester) async {
    usePhone(tester);
    await pump(tester, fields: [TextFormField(), const SizedBox(height: 2000)]);
    scrolled(tester).jumpTo(300);

    expect(validateInView(form), isTrue);
    await tester.pumpAndSettle();
    expect(scrolled(tester).pixels, 300);
  });

  for (final (name, keyboard, bottom) in [
    ('above the system bar', 0.0, phoneSize.height - navigationBarHeight),
    ('above the keyboard', 300.0, phoneSize.height - 300),
  ]) {
    testWidgets('the bar that saves stays $name', (tester) async {
      usePhone(tester, keyboardHeight: keyboard);
      await pump(tester);
      expect(tester.getRect(saveBar).bottom, bottom);
    });
  }

  testWidgets('with hardly any room the bar follows the fields, which keep the focus',
      (tester) async {
    usePhone(tester);
    await pump(tester);
    await tester.enterText(find.widgetWithText(TextFormField, 'First'), 'Entered');
    usePhone(tester, keyboardHeight: 550);
    await tester.pumpAndSettle();

    expect(tester.getRect(saveBar).top, greaterThan(phoneSize.height));
    expect(tester.testTextInput.hasAnyClients, isTrue);
    expect(find.text('Entered'), findsOneWidget);
    scrolled(tester).jumpTo(scrolled(tester).maxScrollExtent);
    await tester.pump();
    expect(tester.getRect(saveBar).bottom, phoneSize.height - 550);
  });

  testWidgets('nothing in a locked form can be tapped', (tester) async {
    var taps = 0;
    final fields = [TextButton(onPressed: () => taps++, child: const Text('Tap'))];
    await pump(tester, fields: fields);
    await tester.tap(find.text('Tap'));
    expect(taps, 1);

    await pump(tester, fields: fields, isLocked: true);
    await tester.tap(find.text('Tap'), warnIfMissed: false);
    expect(taps, 1);
  });

  group('when the bar that saves grows', () {
    Widget page({required double barHeight, required List<Widget> fields}) => MaterialApp(
          theme: SureTheme.light,
          home: FormPage(
            title: 'Form',
            isLocked: false,
            saveBar: SizedBox(key: const Key('bar'), height: barHeight),
            children: fields,
          ),
        );

    testWidgets('the field with the focus stays in view', (tester) async {
      usePhone(tester, keyboardHeight: 300);
      final fields = [
        const SizedBox(height: 260),
        const TextField(decoration: InputDecoration(labelText: 'Notes')),
        const SizedBox(height: 600),
      ];
      final field = find.byType(TextField);
      await tester.pumpWidget(page(barHeight: 72, fields: fields));
      await tester.tap(field);
      await tester.pumpAndSettle();
      // Right above the bar
      final position = scrolled(tester);
      position.jumpTo(
        position.pixels + tester.getRect(field).bottom - tester.getRect(saveBar).top,
      );
      await tester.pump();

      await tester.pumpWidget(page(barHeight: 120, fields: fields));
      await tester.pumpAndSettle();
      expect(tester.getRect(field).bottom, lessThanOrEqualTo(tester.getRect(saveBar).top));
    });

    testWidgets('a problem stays in view rather than the focus, until the form is touched',
        (tester) async {
      usePhone(tester);
      const problem = Key('problem');
      final fields = [
        const SizedBox(key: problem, height: 48),
        const SizedBox(height: 1500),
        const TextField(),
      ];
      await tester.pumpWidget(page(barHeight: 72, fields: fields));
      await tester.showKeyboard(find.byType(TextField));
      await tester.pumpAndSettle();
      expect(scrolled(tester).pixels, greaterThan(0));

      scrollToProblem(tester.element(find.byKey(problem)));
      await tester.pumpWidget(page(barHeight: 120, fields: fields));
      await tester.pumpAndSettle();
      expect(
        tester.getRect(find.byKey(problem)).top,
        greaterThanOrEqualTo(tester.getRect(find.byType(AppBar)).bottom),
      );

      await tester.tapAt(const Offset(180, 300));
      scrolled(tester).jumpTo(400);
      await tester.pumpWidget(page(barHeight: 160, fields: fields));
      await tester.pumpAndSettle();
      expect(
        tester.getRect(find.byType(TextField)).bottom,
        lessThanOrEqualTo(tester.getRect(saveBar).top),
      );
    });

    for (final (textScale, keyboard) in [(1.0, 0.0), (1.0, 440.0), (2.0, 0.0), (2.0, 300.0)]) {
      testWidgets('nothing overflows at $textScale x above a keyboard of $keyboard px',
          (tester) async {
        usePhone(tester, keyboardHeight: keyboard);
        tester.platformDispatcher.textScaleFactorTestValue = textScale;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        for (final barHeight in [72.0, 250.0, 700.0]) {
          await tester.pumpWidget(page(barHeight: barHeight, fields: const [TextField()]));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull, reason: '$barHeight');
        }
      });
    }
  });
}
