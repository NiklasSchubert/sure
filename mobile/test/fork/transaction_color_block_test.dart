import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sure_mobile/fork/category_avatar.dart';
import 'package:sure_mobile/fork/transaction_amount_field.dart';
import 'package:sure_mobile/fork/transaction_color_block.dart';
import 'package:sure_mobile/fork/transaction_type_tabs.dart';
import 'package:sure_mobile/models/category.dart' as models;
import 'package:sure_mobile/theme/sure_theme.dart';

import 'support/app_fonts.dart';

double _contrast(Color one, Color other) {
  final luminances = [one.computeLuminance(), other.computeLuminance()]..sort();
  return (luminances.last + 0.05) / (luminances.first + 0.05);
}

const _categoryColors = [
  '#000000', '#202020', '#404040', '#ffffff', '#ffff00', '#0000ff', '#ff0000', '#00ff00', //
  '#e99537', '#4da568', '#6471eb', '#db5a54', '#737373', '#c44fe9', null,
];
const _blockKey = ValueKey('block');

void main() {
  setUpAll(loadAppFonts);

  Future<void> pumpBlock(
    WidgetTester tester, {
    String? color = '#4da568',
    String name = 'Groceries',
    ThemeData? theme,
    VoidCallback? onPickCategory,
    VoidCallback? onEditAmount,
    bool? isIncome,
    ValueChanged<bool>? onIncomeChanged,
    Widget amount = const Text('-€12.50'),
    double textScale = 1,
    bool disablesAnimations = false,
  }) {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final category =
        color == null ? null : models.Category(id: color, name: name, color: color, icon: 'tag');
    return tester.pumpWidget(
      MaterialApp(
        theme: theme ?? SureTheme.light,
        themeAnimationDuration: Duration.zero,
        home: Builder(
          builder: (context) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: TextScaler.linear(textScale),
              disableAnimations: disablesAnimations,
            ),
            child: Scaffold(
              body: Align(
                alignment: Alignment.topCenter,
                child: RepaintBoundary(
                  key: _blockKey,
                  child: TransactionColorBlock(
                    category: category,
                    categoryName: name,
                    onPickCategory: onPickCategory,
                    onEditAmount: onEditAmount,
                    tabs: isIncome == null
                        ? null
                        : TransactionTypeTabs(
                            category: category,
                            isIncome: isIncome,
                            onIncomeChanged: onIncomeChanged,
                          ),
                    amount: amount,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Color colorOf(WidgetTester tester, Finder container) {
    final box = tester.widget<DecoratedBox>(
      find.descendant(of: container, matching: find.byType(DecoratedBox)).first,
    );
    return (box.decoration as BoxDecoration).color ?? Colors.transparent;
  }

  Color fillOf(WidgetTester tester) => colorOf(tester, find.byType(TransactionColorBlock));

  Finder tab(String label) =>
      find.ancestor(of: find.text(label), matching: find.byType(AnimatedContainer)).first;

  Color textColorOf(WidgetTester tester, String text) =>
      DefaultTextStyle.of(tester.element(find.text(text))).style.color ?? Colors.transparent;

  Future<Color Function(Offset)> paintedPixels(WidgetTester tester) async {
    final block = tester.renderObject<RenderRepaintBoundary>(find.byKey(_blockKey));
    final bytes = await tester.runAsync(() async {
      final image = await block.toImage();
      final pixels = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      image.dispose();
      return pixels!;
    });
    final width = block.size.width.toInt();
    return (position) {
      final pixel = position.dy.toInt() * width + position.dx.toInt();
      final index = pixel * 4;
      return Color.fromARGB(
        bytes!.getUint8(index + 3),
        bytes.getUint8(index),
        bytes.getUint8(index + 1),
        bytes.getUint8(index + 2),
      );
    };
  }

  /// Which of [places] look different while a finger rests on [pressed].
  Future<List<bool>> ripplesAt(WidgetTester tester, Offset pressed, List<Offset> places) async {
    await tester.pumpAndSettle();
    final before = await paintedPixels(tester);
    final gesture = await tester.startGesture(pressed);
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump(const Duration(milliseconds: 400));
    final during = await paintedPixels(tester);
    await gesture.cancel();
    await tester.pumpAndSettle();
    return [for (final place in places) before(place) != during(place)];
  }

  for (final (mode, theme) in [('light', SureTheme.light), ('dark', SureTheme.dark)]) {
    testWidgets('text is readable on every colour in $mode mode', (tester) async {
      for (final color in _categoryColors) {
        await pumpBlock(tester, color: color, theme: theme, isIncome: false);
        await tester.pumpAndSettle();
        final contrasts = [
          _contrast(fillOf(tester), textColorOf(tester, '-€12.50')),
          for (final type in ['Expense', 'Income'])
            _contrast(colorOf(tester, tab(type)), textColorOf(tester, type)),
        ];
        expect(contrasts, everyElement(greaterThanOrEqualTo(4.5)), reason: '$color');
        final tabs = [for (final type in ['Expense', 'Income']) colorOf(tester, tab(type))];
        expect(_contrast(tabs.first, tabs.last), greaterThanOrEqualTo(1.15), reason: '$color');
      }
    });

    testWidgets('the icon tile stands out from every colour in $mode mode', (tester) async {
      for (final color in _categoryColors) {
        await pumpBlock(tester, color: color, theme: theme);
        await tester.pumpAndSettle();
        final tile = colorOf(tester, find.byType(CategoryIconTile));
        expect(_contrast(fillOf(tester), tile), inInclusiveRange(1.1, 2.1), reason: '$color');
      }
    });
  }

  testWidgets('the colour fades to that of another category', (tester) async {
    await pumpBlock(tester, color: '#ff0000');
    final before = fillOf(tester);
    await pumpBlock(tester, color: '#0000ff');
    await tester.pump(const Duration(milliseconds: 100));
    final between = fillOf(tester);
    await tester.pumpAndSettle();
    expect({before, between, fillOf(tester)}, hasLength(3));
  });

  testWidgets('the colour changes at once with reduced motion', (tester) async {
    await pumpBlock(tester, color: '#ff0000', disablesAnimations: true);
    await pumpBlock(tester, color: '#0000ff', disablesAnimations: true);
    await tester.pump();
    final changed = fillOf(tester);
    await tester.pumpAndSettle();
    expect(changed, fillOf(tester));
  });

  group('with an amount to edit', () {
    testWidgets('the icon opens the categories, all beside it edits the amount', (tester) async {
      final calls = <String>[];
      await pumpBlock(
        tester,
        onPickCategory: () => calls.add('category'),
        onEditAmount: () => calls.add('amount'),
      );
      final block = tester.getRect(find.byKey(_blockKey));

      await tester.tapAt(tester.getCenter(find.byType(CategoryIconTile)));
      expect(calls, ['category']);
      await tester.tap(find.text('Groceries'));
      await tester.tap(find.text('-€12.50'));
      await tester.tapAt(Offset(block.center.dx, tester.getCenter(find.text('Groceries')).dy));
      expect(calls, ['category', 'amount', 'amount', 'amount']);
    });

    testWidgets('a press on the icon shows on its tile, up to the rounded corners',
        (tester) async {
      await pumpBlock(tester, onPickCategory: () {}, onEditAmount: () {});
      final tile = tester.getRect(find.byType(CategoryIconTile));
      final ripples = await ripplesAt(tester, tile.center, [
        tile.centerLeft + const Offset(3, 0),
        tile.topLeft + const Offset(1, 1),
        tile.centerRight + const Offset(20, 0),
      ]);
      expect(ripples, [true, false, false]);
    });

    testWidgets('a press beside the icon shows there only', (tester) async {
      await pumpBlock(tester, onPickCategory: () {}, onEditAmount: () {});
      final tile = tester.getRect(find.byType(CategoryIconTile));
      final name = tester.getRect(find.text('Groceries'));
      final ripples = await ripplesAt(tester, name.center, [
        name.centerRight + const Offset(4, 0),
        tile.centerRight + const Offset(20, 0),
        tile.centerLeft + const Offset(3, 0),
      ]);
      expect(ripples, [true, true, false]);
    });
  });

  group('with a locked amount', () {
    testWidgets('all of the block opens the categories, with one ripple', (tester) async {
      var openedCount = 0;
      await pumpBlock(tester, onPickCategory: () => openedCount++);
      final block = tester.getRect(find.byKey(_blockKey));
      final corner = block.bottomRight - const Offset(2, 2);
      for (final place in [
        tester.getCenter(find.byType(CategoryIconTile)),
        tester.getCenter(find.text('-€12.50')),
        tester.getCenter(find.text('Groceries')),
        corner,
      ]) {
        await tester.tapAt(place);
      }
      expect(openedCount, 4);

      final tile = tester.getRect(find.byType(CategoryIconTile));
      final ripples = await ripplesAt(tester, tile.center, [
        tile.centerLeft + const Offset(3, 0),
        tile.centerLeft - const Offset(3, 0),
        corner,
      ]);
      expect(ripples, [true, true, true]);
    });

    testWidgets('nothing reacts when the category is locked too', (tester) async {
      await pumpBlock(tester);
      final tile = tester.getRect(find.byType(CategoryIconTile));
      final name = tester.getRect(find.text('Groceries'));
      for (final pressed in [tile.center, name.center]) {
        final ripples = await ripplesAt(tester, pressed, [
          tile.centerLeft + const Offset(3, 0),
          name.centerRight + const Offset(4, 0),
        ]);
        expect(ripples, [false, false]);
      }
    });
  });

  for (final (amountIs, onEditAmount) in [('open', () {}), ('locked', null)]) {
    testWidgets('a screen reader changes the category on the icon, amount $amountIs',
        (tester) async {
      final semantics = tester.ensureSemantics();
      var openedCount = 0;
      await pumpBlock(tester, onPickCategory: () => openedCount++, onEditAmount: onEditAmount);

      final button = find.semantics.byLabel('Change category');
      expect(button, findsOne);
      expect(
        button.evaluate().single,
        containsSemantics(value: 'Groceries', isButton: true, hasTapAction: true),
      );
      expect(find.semantics.byAction(SemanticsAction.tap), findsOne);
      tester.semantics.tap(button);
      expect(openedCount, 1);
      expect(find.semantics.byLabel(RegExp('Groceries')), findsOne);
      semantics.dispose();
    });
  }

  testWidgets('a screen reader finds no button when the category is locked', (tester) async {
    final semantics = tester.ensureSemantics();
    await pumpBlock(tester);
    expect(find.semantics.byLabel('Change category'), findsNothing);
    expect(find.semantics.byAction(SemanticsAction.tap), findsNothing);
    expect(find.semantics.byLabel(RegExp('Groceries')), findsOne);
    semantics.dispose();
  });

  group('the tabs', () {
    testWidgets('share the width, the selected one in the colour of the block', (tester) async {
      await pumpBlock(tester, isIncome: false, onIncomeChanged: (_) {});
      final expense = tester.getRect(tab('Expense'));
      final income = tester.getRect(tab('Income'));
      expect(expense.topLeft, Offset.zero);
      expect(expense.width, 160);
      expect(income.width, 160);
      expect(expense.height, greaterThanOrEqualTo(48));

      final fill = fillOf(tester);
      expect(colorOf(tester, tab('Expense')), fill);
      expect(
        colorOf(tester, tab('Income')).computeLuminance(),
        lessThan(fill.computeLuminance()),
      );
    });

    testWidgets('are lighter beside a black category in dark mode', (tester) async {
      await pumpBlock(tester, color: '#000000', theme: SureTheme.dark, isIncome: false);
      final expense = colorOf(tester, tab('Expense'));
      final income = colorOf(tester, tab('Income'));
      expect(expense, fillOf(tester));
      expect(income.computeLuminance(), greaterThan(expense.computeLuminance()));
    });

    testWidgets('report the type and show a ripple', (tester) async {
      final types = <bool>[];
      await pumpBlock(tester, isIncome: false, onIncomeChanged: types.add);
      await tester.tap(find.text('Income'));
      await tester.tap(find.text('Expense'));
      expect(types, [true, false]);

      final income = tester.getRect(tab('Income'));
      final ripples = await ripplesAt(tester, income.center, [
        income.topLeft + const Offset(3, 3),
        income.topLeft + const Offset(-3, 3),
      ]);
      expect(ripples, [true, false]);
    });

    for (final (motion, disablesAnimations) in [('fade', false), ('change at once', true)]) {
      testWidgets('$motion ${disablesAnimations ? 'with reduced motion' : 'to the new type'}',
          (tester) async {
        Future<void> select({required bool isIncome}) => pumpBlock(
              tester,
              isIncome: isIncome,
              onIncomeChanged: (_) {},
              disablesAnimations: disablesAnimations,
            );
        await select(isIncome: false);
        final before = colorOf(tester, tab('Income'));
        await select(isIncome: true);
        await tester.pump(const Duration(milliseconds: 100));
        final between = colorOf(tester, tab('Income'));
        await tester.pumpAndSettle();
        final after = colorOf(tester, tab('Income'));

        expect(after, isNot(before));
        expect(between == after, disablesAnimations);
      });
    }

    testWidgets('tell a screen reader which one is selected', (tester) async {
      final semantics = tester.ensureSemantics();
      for (final isIncome in [false, true]) {
        await pumpBlock(tester, isIncome: isIncome, onIncomeChanged: (_) {});
        for (final (label, isSelected) in [('Expense', !isIncome), ('Income', isIncome)]) {
          expect(
            tester.getSemantics(find.text(label)),
            containsSemantics(
              label: label,
              isButton: true,
              isSelected: isSelected,
              isInMutuallyExclusiveGroup: true,
              hasEnabledState: true,
              isEnabled: true,
              hasTapAction: true,
            ),
          );
        }
      }
      semantics.dispose();
    });

    testWidgets('do nothing while the type cannot be changed', (tester) async {
      final semantics = tester.ensureSemantics();
      await pumpBlock(tester, isIncome: false);
      expect(find.semantics.byAction(SemanticsAction.tap), findsNothing);
      for (final label in ['Expense', 'Income']) {
        expect(
          tester.getSemantics(find.text(label)),
          containsSemantics(hasEnabledState: true, isEnabled: false),
        );
      }
      semantics.dispose();
    });
  });

  testWidgets('takes an amount to type without a saved transaction, also in large text',
      (tester) async {
    final amount = TextEditingController();
    addTearDown(amount.dispose);
    await pumpBlock(
      tester,
      name: 'A category with a very long name > And its subcategory',
      textScale: 2,
      onPickCategory: () {},
      onEditAmount: () {},
      isIncome: false,
      onIncomeChanged: (_) {},
      amount: TransactionAmountField(controller: amount, currency: 'EUR'),
    );
    await tester.enterText(find.byType(TextFormField), '12.50');
    await tester.pumpAndSettle();

    expect(amount.text, '12.50');
    expect(tester.takeException(), isNull);
    for (final type in ['Expense', 'Income']) {
      final label = tester.renderObject<RenderParagraph>(find.text(type));
      expect(label.didExceedMaxLines, isFalse);
    }
  });

  for (final (typed, textScale) in [
    ('1234.56', 1.0),
    ('1234.56', 2.0),
    ('1234567.89', 2.0),
  ]) {
    testWidgets('shows all of $typed at $textScale times the text size', (tester) async {
      final amount = TextEditingController(text: '1');
      addTearDown(amount.dispose);
      await pumpBlock(
        tester,
        textScale: textScale,
        onEditAmount: () {},
        amount: TransactionAmountField(controller: amount, currency: 'EUR'),
      );
      await tester.enterText(find.byType(TextFormField), typed);
      await tester.pumpAndSettle();

      final text = tester.renderObject<RenderEditable>(
        find.byElementPredicate((element) => element.renderObject is RenderEditable).last,
      );
      expect(text.maxScrollExtent, 0);
      expect(text.getMaxIntrinsicWidth(double.infinity), lessThanOrEqualTo(text.size.width));
    });
  }
}
