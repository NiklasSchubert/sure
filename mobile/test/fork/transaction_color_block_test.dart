import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sure_mobile/fork/category_avatar.dart';
import 'package:sure_mobile/fork/signed_amount_field.dart';
import 'package:sure_mobile/fork/transaction_color_block.dart';
import 'package:sure_mobile/models/category.dart' as models;
import 'package:sure_mobile/theme/sure_theme.dart';

import 'support/app_fonts.dart';

double _contrast(Color one, Color other) {
  final luminances = [one.computeLuminance(), other.computeLuminance()]..sort();
  return (luminances.last + 0.05) / (luminances.first + 0.05);
}

void main() {
  setUpAll(loadAppFonts);

  Future<void> pumpBlock(
    WidgetTester tester, {
    String? color = '#4da568',
    String name = 'Groceries',
    ThemeData? theme,
    VoidCallback? onPickCategory,
    Widget amount = const Text('-€12.50'),
    double textScale = 1,
    bool disablesAnimations = false,
  }) {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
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
              body: TransactionColorBlock(
                category: color == null
                    ? null
                    : models.Category(id: color, name: name, color: color, icon: 'tag'),
                categoryName: name,
                onPickCategory: onPickCategory,
                amount: amount,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Color fillOf(WidgetTester tester) {
    final box = tester.widget<DecoratedBox>(
      find
          .descendant(
            of: find.byType(TransactionColorBlock),
            matching: find.byWidgetPredicate(
              (widget) => widget is DecoratedBox || widget is ColoredBox,
            ),
          )
          .first,
    );
    return (box.decoration as BoxDecoration).color ?? Colors.transparent;
  }

  Color textColorOf(WidgetTester tester, String text) =>
      DefaultTextStyle.of(tester.element(find.text(text))).style.color ?? Colors.transparent;

  for (final (mode, theme) in [('light', SureTheme.light), ('dark', SureTheme.dark)]) {
    testWidgets('text is readable on every colour in $mode mode', (tester) async {
      const colors = [
        '#000000', '#ffffff', '#ffff00', '#0000ff', '#ff0000', '#00ff00', //
        '#e99537', '#4da568', '#6471eb', '#db5a54', '#737373', '#c44fe9', null,
      ];
      for (final color in colors) {
        await pumpBlock(tester, color: color, theme: theme);
        await tester.pumpAndSettle();
        final contrast = _contrast(fillOf(tester), textColorOf(tester, '-€12.50'));
        expect(contrast, greaterThanOrEqualTo(4.5), reason: '$color');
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

  testWidgets('icon and name open the categories, unless they are locked', (tester) async {
    var openedCount = 0;
    await pumpBlock(tester, onPickCategory: () => openedCount++);
    await tester.tap(find.byType(CategoryAvatar));
    await tester.tap(find.text('Groceries'));
    expect(openedCount, 2);
    expect(find.bySemanticsLabel('Groceries'), findsOneWidget);

    await pumpBlock(tester);
    await tester.tap(find.byType(CategoryAvatar), warnIfMissed: false);
    await tester.tap(find.text('Groceries'), warnIfMissed: false);
    expect(openedCount, 2);
  });

  testWidgets('takes an amount to type without a saved transaction, also in large text',
      (tester) async {
    final amount = TextEditingController();
    addTearDown(amount.dispose);
    final types = <bool>[];
    await pumpBlock(
      tester,
      name: 'A category with a very long name > And its subcategory',
      textScale: 2,
      onPickCategory: () {},
      amount: SignedAmountField(
        controller: amount,
        currency: 'EUR',
        isIncome: false,
        onIncomeChanged: types.add,
      ),
    );
    await tester.enterText(find.byType(TextFormField), '12.50');
    await tester.tap(find.byTooltip('Income'));
    await tester.tap(find.byTooltip('Expense'));

    expect(amount.text, '12.50');
    expect(types, [true, false]);
    expect(tester.takeException(), isNull);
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
        amount: SignedAmountField(
          controller: amount,
          currency: 'EUR',
          isIncome: false,
          onIncomeChanged: (_) {},
        ),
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
