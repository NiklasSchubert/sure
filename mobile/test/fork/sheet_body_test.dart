import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sure_mobile/fork/app_look.dart';
import 'package:sure_mobile/fork/form_sheet.dart';
import 'package:sure_mobile/fork/list_page_parts.dart';
import 'package:sure_mobile/fork/sheet_body.dart';
import 'package:sure_mobile/theme/sure_theme.dart';

import '../support/ink.dart';
import 'support/app_fonts.dart';
import 'support/phone_harness.dart';

void main() {
  setUpAll(loadAppFonts);

  Future<void> open(WidgetTester tester, SheetBody body, {bool isForm = false}) async {
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: SureTheme.light,
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => isForm
                ? showFormSheet<void>(context, builder: (_) => body)
                : showModalBottomSheet<void>(
                    context: context,
                    isScrollControlled: true,
                    showDragHandle: true,
                    builder: (_) => body,
                  ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  SheetRows rows(int count, {VoidCallback? onTap}) => SheetRows(
        count: count,
        rowBuilder: (_, index) => ListTile(title: Text('Row $index'), onTap: onTap ?? () {}),
      );

  testWidgets('a long title is smaller than a short one, and both are headings', (tester) async {
    for (final (title, size) in [
      ('Short', AppTitles.sheet),
      ('A title of many words', AppTitles.longSheet),
    ]) {
      await open(tester, SheetBody(title: title));
      expect(tester.widget<Text>(find.text(title)).style?.fontSize, size);
      expect(tester.getSemantics(find.text(title)), containsSemantics(isHeader: true));
      await tester.pumpWidget(const SizedBox());
    }
  });

  for (final keyboard in [0.0, 300.0]) {
    final covered = keyboard > 0 ? keyboard : navigationBarHeight;

    testWidgets('the footer and the last row clear what covers $covered px', (tester) async {
      usePhone(tester, keyboardHeight: keyboard);
      await open(
        tester,
        SheetBody(title: 'Sheet', slivers: [rows(40)], footer: const Text('Footer')),
      );
      final footer = tester.getRect(find.text('Footer'));
      expect(footer.bottom, phoneSize.height - covered - 16);

      await tester.scrollUntilVisible(find.text('Row 39'), 300);
      await tester.pumpAndSettle();
      expect(tester.getRect(find.text('Row 39')).bottom, lessThan(footer.top));
    });

    testWidgets('without a footer the content ends above what covers $covered px', (tester) async {
      usePhone(tester, keyboardHeight: keyboard);
      await open(tester, const SheetBody(title: 'Sheet', children: [Text('End')]));
      expect(tester.getRect(find.text('End')).bottom, phoneSize.height - covered - 16);
    });
  }

  testWidgets('with hardly any room the footer follows the content', (tester) async {
    usePhone(tester);
    await open(
      tester,
      const SheetBody(
        title: 'Sheet',
        footer: Text('Footer'),
        children: [TextField(), SizedBox(height: 300)],
      ),
    );
    await tester.enterText(find.byType(TextField), 'Entered');
    usePhone(tester, keyboardHeight: 550);
    await tester.pumpAndSettle();
    expect(find.text('Entered'), findsOneWidget);
    expect(tester.testTextInput.hasAnyClients, isTrue);
    expect(find.text('Footer').hitTestable(), findsNothing);

    await tester.drag(find.byType(CustomScrollView), const Offset(0, -600));
    await tester.pumpAndSettle();
    expect(tester.getRect(find.text('Footer')).bottom, phoneSize.height - 550 - 16);
  });

  testWidgets('a sheet can keep its height whatever it shows', (tester) async {
    usePhone(tester);
    await open(tester, const SheetBody(title: 'Sheet', fillsHeight: true));
    expect(tester.getRect(find.byType(SheetBody)).height, phoneSize.height * 0.85);
  });

  testWidgets('a long sheet leaves some of the page in view', (tester) async {
    usePhone(tester);
    await open(tester, SheetBody(title: 'Sheet', slivers: [rows(40)]));
    expect(tester.getRect(find.byType(SheetBody)).height, phoneSize.height * 0.85);
  });

  testWidgets('a sheet with nothing to scroll closes when its content is dragged', (tester) async {
    usePhone(tester);
    const body = SheetBody(title: 'Sheet', children: [Text('Content'), SizedBox(height: 200)]);
    await open(tester, body, isForm: true);
    await tester.fling(find.text('Content'), const Offset(0, 100), 1500);
    await tester.pumpAndSettle();
    expect(find.text('Content'), findsNothing);
  });

  testWidgets('a row on the card shows its ink within the corners', (tester) async {
    usePhone(tester);
    var taps = 0;
    await open(tester, SheetBody(title: 'Sheet', slivers: [rows(1, onTap: () => taps++)]));
    final row = tester.getRect(find.byType(ListTile));
    expect(row.width, phoneSize.width - 32);

    await expectInk(tester, position: row.center, shape: row);
    await tester.tap(find.text('Row 0'));
    expect(taps, 1);
  });
}
