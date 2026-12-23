import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sure_mobile/fork/recurring_form_fields.dart';
import 'package:sure_mobile/theme/sure_theme.dart';
import 'package:sure_mobile/widgets/sure_text_field.dart';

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
    expect(expected.labelTop, lessThan(0), reason: 'The label sits on the border');
    for (final label in ['Sure field', 'Select', 'Picker']) {
      expect(lookOf(tester, label: label, text: 'Text'), expected, reason: label);
    }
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
    expect(lookOf(tester, label: 'Category', text: 'Food'), name);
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
