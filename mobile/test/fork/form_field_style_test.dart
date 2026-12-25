import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sure_mobile/fork/recurring_form_fields.dart';
import 'package:sure_mobile/theme/sure_theme.dart';
import 'package:sure_mobile/widgets/sure_text_field.dart';

import '../support/sure_palette.dart';
import 'support/app_fonts.dart';
import 'support/phone_harness.dart';

typedef _Look = ({
  double height,
  double labelLeft,
  double labelTop,
  Color? labelColor,
  double textLeft,
  double? textSize,
  FontWeight? textWeight,
});

void main() {
  setUpAll(loadAppFonts);
  setUp(() => SharedPreferences.setMockInitialValues({}));

  TextStyle styleOf(WidgetTester tester, Finder text) =>
      tester.renderObject<RenderParagraph>(find.descendant(of: text, matching: find.byType(RichText))).text.style!;

  _Look lookOf(WidgetTester tester, {required String label, required String text}) {
    final labelText = find.text(label).first;
    final field = find.ancestor(of: labelText, matching: find.byType(InputDecorator)).first;
    final frame = tester.getRect(field);
    final editable = find.descendant(of: field, matching: find.byType(EditableText));
    final isEditable = editable.evaluate().isNotEmpty;
    final shown = find.descendant(of: field, matching: find.text(text));
    final style =
        isEditable ? tester.widget<EditableText>(editable).style : styleOf(tester, shown.last);

    return (
      height: frame.height,
      labelLeft: tester.getTopLeft(labelText).dx - frame.left,
      labelTop: tester.getTopLeft(labelText).dy - frame.top,
      labelColor: styleOf(tester, labelText).color,
      textLeft: tester.getTopLeft(isEditable ? editable : shown.last).dx - frame.left,
      textSize: style.fontSize,
      textWeight: style.fontWeight,
    );
  }

  testWidgets('every kind of field looks the same in a form', (tester) async {
    usePhone(tester);
    await tester.pumpWidget(
      MaterialApp(
        theme: SureTheme.light,
        home: Scaffold(
          body: Column(
            spacing: 16,
            children: [
              SureTextField(label: 'Sure field', controller: TextEditingController(text: 'Text')),
              TextFormField(
                initialValue: 'Text',
                decoration: const InputDecoration(labelText: 'Text field'),
              ),
              RecurringSelect(
                label: 'Select',
                selected: 1,
                options: const {1: 'Text'},
                onSelected: (_) {},
              ),
              RecurringTapField(label: 'Picker', text: 'Text', icon: Icons.search, onTap: () {}),
            ],
          ),
        ),
      ),
    );

    final expected = lookOf(tester, label: 'Text field', text: 'Text');
    expect(expected.labelTop, greaterThan(0), reason: 'The label lies inside the field');
    for (final label in ['Sure field', 'Select', 'Picker']) {
      expect(lookOf(tester, label: label, text: 'Text'), expected, reason: label);
    }
  });

  for (final textScale in [1.0, 2.0]) {
    testWidgets('a label lies between the edge of its field and the text at $textScale x',
        (tester) async {
      usePhone(tester);
      tester.platformDispatcher.textScaleFactorTestValue = textScale;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final fields = {
        'Plain': const InputDecoration(labelText: 'Plain'),
        'Dense': const InputDecoration(labelText: 'Dense', isDense: true),
        'Icons': const InputDecoration(
          labelText: 'Icons',
          prefixIcon: Icon(Icons.label),
          suffixIcon: Icon(Icons.clear),
        ),
        'Error': const InputDecoration(labelText: 'Error', errorText: 'Missing'),
      };
      await tester.pumpWidget(
        MaterialApp(
          theme: SureTheme.light,
          home: Scaffold(
            body: ListView(
              children: [
                for (final decoration in fields.values)
                  TextFormField(initialValue: 'One\nTwo', maxLines: null, decoration: decoration),
              ],
            ),
          ),
        ),
      );

      for (final label in fields.keys) {
        final field = find.widgetWithText(TextFormField, label);
        final text = find.descendant(of: field, matching: find.byType(EditableText));
        final labelRect = tester.getRect(find.text(label));
        expect(labelRect.top, greaterThan(tester.getRect(field).top), reason: label);
        expect(labelRect.bottom, lessThanOrEqualTo(tester.getRect(text).top), reason: label);
        expect(labelRect.left, tester.getRect(text).left, reason: label);
      }
    });
  }

  testWidgets('a field without a label is as high as a button, with its text in the middle',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: SureTheme.light,
        home: const Scaffold(
          body: Column(
            children: [
              SureTextField(hint: 'Bare'),
              SureTextField(hint: 'Search', prefixIcon: Icon(Icons.search)),
            ],
          ),
        ),
      ),
    );

    for (final hint in ['Bare', 'Search']) {
      final field = tester.getRect(find.widgetWithText(SureTextField, hint));
      expect(field.height, 48, reason: hint);
      expect(tester.getRect(find.text(hint)).center.dy, closeTo(field.center.dy, 1), reason: hint);
    }
  });

  testWidgets('the line around a field shows its focus and its error', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: SureTheme.light,
        home: Scaffold(
          body: Column(
            children: [
              TextFormField(decoration: const InputDecoration(labelText: 'Field')),
              TextFormField(
                decoration: const InputDecoration(labelText: 'Broken', errorText: 'Missing'),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    Finder lineOf(String label) => find.descendant(
          of: find.widgetWithText(TextFormField, label),
          matching: find.byType(CustomPaint),
        );
    PaintPattern line(Color color, double width) => paints
      ..rrect(style: PaintingStyle.stroke, color: color, strokeWidth: width);

    expect(lineOf('Field').first, line(Colors.transparent, 1));
    expect(lineOf('Broken').first, line(lightPalette.destructive, 1));

    await tester.tap(find.widgetWithText(TextFormField, 'Field'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));
    expect(tester.takeException(), isNull);
    await tester.pumpAndSettle();
    expect(lineOf('Field').first, line(lightPalette.link, 2));
  });

  testWidgets('the fields of a split look the same', (tester) async {
    usePhone(tester);
    await tester.pumpWidget(phoneApp(splitScreen()));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(SureTextField, 'Amount').first, '1');
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();

    final name = lookOf(tester, label: 'Name', text: 'Supermarket');
    expect(lookOf(tester, label: 'Amount', text: '1'), name);

    // The tile of the category moves the texts aside
    final category = lookOf(tester, label: 'Category', text: 'Food');
    expect(category.labelLeft, greaterThan(name.labelLeft));
    expect(category.textLeft, category.labelLeft);
    expect(category.height, name.height);
    expect(category.labelTop, name.labelTop);
    expect(category.labelColor, name.labelColor);
    expect(category.textSize, name.textSize);
    expect(category.textWeight, name.textWeight);
  });

  testWidgets('a picker without a choice says so like any other field', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: SureTheme.light,
        home: Scaffold(
          body: Column(
            children: [
              TextFormField(
                decoration: const InputDecoration(labelText: 'Text field', errorText: 'Missing'),
              ),
              RecurringTapField(label: 'Picker', text: 'None', onTap: () {}, error: 'Choose one'),
            ],
          ),
        ),
      ),
    );

    expect(styleOf(tester, find.text('Choose one')), styleOf(tester, find.text('Missing')));
    expect(tester.getTopLeft(find.text('Choose one')).dx, tester.getTopLeft(find.text('Missing')).dx);
  });
}
