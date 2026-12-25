import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sure_mobile/fork/category_picker_sheet.dart';
import 'package:sure_mobile/fork/new_transaction_sheet.dart';
import 'package:sure_mobile/fork/system_bar_inset.dart';
import 'package:sure_mobile/models/category.dart' as models;
import 'package:sure_mobile/services/preferences_service.dart';

import 'support/app_fonts.dart';
import 'support/phone_harness.dart';
import 'support/transfer_fixtures.dart';

void main() {
  const keyboardHeight = 300.0;

  setUpAll(loadAppFonts);
  setUp(() {
    SharedPreferences.setMockInitialValues({'guides_new_transactions': false});
    PreferencesService.resetForTest();
  });

  Future<void> scrollToEnd(WidgetTester tester, Finder scrollable) async {
    // Lists only know their full length once their last entry was built
    for (var step = 0; step < 5; step++) {
      final position = tester.state<ScrollableState>(scrollable).position;
      position.jumpTo(position.maxScrollExtent);
      await tester.pump();
    }
  }

  group('the end of a list', () {
    Widget list() => Builder(
          builder: (context) => ListView(
            padding: const EdgeInsets.all(16).aboveSystemBar(context),
            children: const [SizedBox(height: 1000), Text('end')],
          ),
        );

    for (final (name, screen, keyboard, expectedBottom) in [
      ('clears the navigation bar', Scaffold(body: list()), 0.0, 800 - navigationBarHeight - 16),
      ('rests on the open keyboard', Scaffold(body: list()), keyboardHeight, 800 - keyboardHeight - 16),
      (
        'leaves no second gap above a bottom bar',
        Scaffold(body: list(), bottomNavigationBar: const SafeArea(child: SizedBox(height: 60))),
        0.0,
        800 - navigationBarHeight - 60 - 16,
      ),
    ]) {
      testWidgets(name, (tester) async {
        usePhone(tester, keyboardHeight: keyboard);
        await tester.pumpWidget(MaterialApp(home: screen));
        await scrollToEnd(tester, find.byType(Scrollable));

        expect(tester.getBottomLeft(find.text('end')).dy, expectedBottom);
      });
    }
  });

  testWidgets('the button that saves a split can be scrolled above the bar', (tester) async {
    usePhone(tester);
    await tester.pumpWidget(phoneApp(splitScreen()));
    await tester.pumpAndSettle();

    await scrollToEnd(tester, find.byType(Scrollable).first);
    final save = find.byKey(const Key('split-save'));
    expect(tester.getBottomLeft(save).dy, phoneSize.height - navigationBarHeight - 16);
  });

  for (final (name, keyboard) in [('above the bar', 0.0), ('above the keyboard', keyboardHeight)]) {
    testWidgets('the button that creates a transaction rests $name', (tester) async {
      usePhone(tester);
      await tester.pumpWidget(
        phoneApp(
          Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showNewTransactionSheet(context, account('savings')),
                child: const Text('add'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('add'));
      await tester.pumpAndSettle();
      usePhone(tester, keyboardHeight: keyboard);
      await tester.pumpAndSettle();

      final covered = keyboard > 0 ? keyboard : navigationBarHeight;
      expect(
        tester.getBottomLeft(find.widgetWithText(FilledButton, 'Choose category')).dy,
        phoneSize.height - covered - 16,
      );
    });
  }

  testWidgets('the last category can be picked while the keyboard is open', (tester) async {
    usePhone(tester);
    final categories = [
      for (var i = 0; i < 30; i++) models.Category(id: '$i', name: 'Category $i'),
      models.Category(id: 'last', name: 'Zoo'),
    ];
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => showCategoryPicker(context, categories: categories),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    usePhone(tester, keyboardHeight: keyboardHeight);
    await tester.pumpAndSettle();

    final sheet = find.byType(BottomSheet);
    await scrollToEnd(tester, find.descendant(of: sheet, matching: find.byType(Scrollable)).first);
    expect(
      tester.getBottomLeft(find.text('Zoo')).dy,
      lessThan(phoneSize.height - keyboardHeight),
    );
  });
}
