import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sure_mobile/fork/account_trade.dart';
import 'package:sure_mobile/fork/account_valuation.dart';
import 'package:sure_mobile/fork/automatic_import.dart';
import 'package:sure_mobile/fork/bills_screen.dart';
import 'package:sure_mobile/fork/bills_service.dart';
import 'package:sure_mobile/fork/family_exports_screen.dart';
import 'package:sure_mobile/fork/import_export_screen.dart';
import 'package:sure_mobile/fork/import_preview_view.dart';
import 'package:sure_mobile/fork/import_setup.dart';
import 'package:sure_mobile/fork/import_setup_screen.dart';
import 'package:sure_mobile/fork/list_page_parts.dart';
import 'package:sure_mobile/fork/quick_categorize_group_view.dart';
import 'package:sure_mobile/fork/quick_categorize_screen.dart';
import 'package:sure_mobile/fork/quick_categorize_service.dart';
import 'package:sure_mobile/fork/recurring_screen.dart';
import 'package:sure_mobile/fork/recurring_service.dart';
import 'package:sure_mobile/fork/session.dart';
import 'package:sure_mobile/fork/spending_comparison.dart';
import 'package:sure_mobile/fork/spending_comparison_screen.dart';
import 'package:sure_mobile/fork/trades_screen.dart';
import 'package:sure_mobile/fork/valuations_screen.dart';

import '../support/bills_fixtures.dart';
import 'support/account_entries_harness.dart';
import 'support/app_fonts.dart';
import 'support/automatic_import_fixtures.dart';
import 'support/import_setup_fixtures.dart';
import 'support/phone_harness.dart';

const _page = {'page': 1, 'total_pages': 1};

Object _answer(Uri uri) {
  final path = uri.path;
  if (path.endsWith('/recurring_occurrences')) {
    return {
      'pagination': _page,
      'recurring_occurrences': [billJson('gym', name: 'Gym', expected: 123456)],
    };
  }
  if (path.endsWith('/recurring_suggestions')) {
    return {'pagination': _page, 'recurring_suggestions': <Object>[]};
  }
  if (path.endsWith('/recurring_transactions')) {
    return {
      'pagination': _page,
      'recurring_transactions': [
        {
          'id': 'gym', 'name': 'Gym', 'amount': 'x', 'amount_cents': 3000, 'currency': 'EUR',
          'next_expected_date': '2026-06-20', 'status': 'active', 'bill_type': 'bill',
          'account': {'id': 'a', 'name': 'Checking'}, //
        },
      ],
    };
  }
  if (path.endsWith('/trades')) {
    return {
      'account': {'id': 'acc', 'currency': 'EUR', 'can_edit': true, 'can_add': false},
      'securities': <Object>[],
      'pagination': _page,
      'trades': [
        {
          'id': 'buy', 'date': '2026-06-02', 'name': 'Buy', 'amount': '1234.56', 'currency': 'EUR',
          'qty': '2.0', 'price': '100.0', 'fee': '0.0', 'price_currency': 'EUR',
          'investment_activity_label': 'Buy', 'notes': null, 'excluded': false, 'linked': false,
          'security': null, //
        },
      ],
    };
  }
  if (path.endsWith('/valuations')) {
    return {
      'account': {
        'id': 'acc', 'balance': '1234.56', 'currency': 'EUR', 'can_edit': true, 'can_add': false, //
      },
      'pagination': _page,
      'valuations': [
        {
          'id': 'v', 'date': '2026-06-02', 'amount': '1234.56', 'currency': 'EUR',
          'kind': 'opening_anchor', 'notes': '', //
        },
      ],
    };
  }
  if (path.endsWith('/spending_vs_normal')) {
    return {
      'currency': 'EUR', 'in_progress': true, 'total': '1234.56', 'comparable': true,
      'normal_total': '10.0',
      'baseline_period': {'start_date': '2025-06-01', 'end_date': '2026-05-31'},
      'categories': [
        {
          'id': 'fun', 'name': 'Fun', 'color': '#4da568', 'filter_value': 'fun',
          'total': '1234567.89', 'normal': '10.0', 'change': '1224.56', 'ratio': '122.0',
          'subcategories': <Object>[], //
        },
      ],
    };
  }
  return {
    'uncategorized_count': 1,
    'recent_category_ids': <String>[],
    'can_create_rules': false,
    'has_more': false,
    'groups': [
      {
        'name': 'Shop', 'grouping_key': 'Shop', 'transaction_type': 'expense',
        'transactions_count': 1,
        'totals': [{'currency': 'EUR', 'amount_cents': 123456}],
        'transactions': [
          {
            'id': 't', 'name': 'Gym', 'date': '2026-06-02', 'amount_cents': 123456,
            'currency': 'EUR', 'account': {'id': 'a', 'name': 'Checking'}, //
          },
        ],
      },
    ],
  };
}

void main() {
  setUpAll(loadAppFonts);
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    Session.reset();
  });

  final client = MockClient((request) async => jsonResponse(_answer(request.url)));
  final clock = DateTime(2026, 6, 15);
  final server = AccountServer((_) => http.Response('', 404));
  final account = testAccount(type: 'investment');

  Future<void> pump(WidgetTester tester, Widget screen, {double textScale = 2}) async {
    // High, so that a tall row lies on the screen as a whole
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(320, 2400);
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(phoneApp(screen));
    await tester.pumpAndSettle();
  }

  /// Neither cut off nor broken within a word.
  void expectReadable(WidgetTester tester, Finder text) {
    expect(text, findsWidgets);
    for (final element in text.evaluate()) {
      final paragraph = tester.renderObject<RenderParagraph>(
        find.descendant(of: find.byWidget(element.widget), matching: find.byType(RichText)).first,
      );
      final content = paragraph.text.toPlainText();
      expect(paragraph.didExceedMaxLines, isFalse, reason: content);
      expect(
        paragraph.size.width,
        greaterThanOrEqualTo(paragraph.getMinIntrinsicWidth(double.infinity) - 0.01),
        reason: content,
      );
    }
  }

  final rows = <String, (Widget Function(), String name, String amount)>{
    'a bill': (
      () => BillsScreen(
            service: BillsService(client: client),
            accessTokenLoader: () async => 'token',
            clock: () => clock,
            publishLinkedPayment: (_) async {},
          ),
      'Gym',
      '1,234.56',
    ),
    'a recurring series': (
      () => RecurringScreen(
            service: RecurringService(client: client),
            accessTokenLoader: () async => 'token',
            clock: () => clock,
          ),
      'Gym',
      '30.00',
    ),
    'a trade': (
      () => TradesScreen(
            account: account,
            service: TradeService(client: client),
            recalculations: server.recalculations,
          ),
      'Buy',
      '1,234.56',
    ),
    'a balance update': (
      () => ValuationsScreen(
            account: account,
            service: ValuationService(client: client),
            recalculations: server.recalculations,
          ),
      'Opening balance',
      '1,234.56',
    ),
    'a transaction to categorize': (
      () => QuickCategorizeScreen(
            service: QuickCategorizeService(client: client),
            accessTokenLoader: () async => 'token',
          ),
      'Gym',
      '1,234.56',
    ),
    'spending': (
      () => SpendingComparisonScreen(
            service: SpendingComparisonService(client: client),
            accessTokenLoader: () async => 'token',
            clock: () => clock,
          ),
      'Fun',
      '1,234,567.89',
    ),
    'the preview of an import': (
      () => Scaffold(
            body: SingleChildScrollView(
              child: ImportPreviewView(
                preview: AutomaticImport.fromJson(importJson()).preview!,
                transactionsCount: 3,
                hidesAmounts: false,
              ),
            ),
          ),
      'Salary',
      '1,500.000',
    ),
  };

  for (final MapEntry(key: row, value: (buildScreen, name, amount)) in rows.entries) {
    testWidgets('$row keeps its name readable beside an amount in large text', (tester) async {
      await pump(tester, buildScreen());

      expectReadable(tester, find.text(name));
      expect(
        tester.getTopLeft(find.textContaining(amount).last).dy,
        greaterThanOrEqualTo(tester.getBottomLeft(find.text(name).last).dy - 0.01),
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('$row has its amount beside the name in normal text', (tester) async {
      await pump(tester, buildScreen(), textScale: 1);

      final nameRect = tester.getRect(find.text(name).last);
      final amountRect = tester.getRect(find.textContaining(amount).last);
      expect(amountRect.left, greaterThan(nameRect.left + 50));
      expect(amountRect.top, lessThan(nameRect.bottom));
    });
  }

  testWidgets('the date of a transaction does not run down the row', (tester) async {
    await pump(tester, rows['a transaction to categorize']!.$1());

    expectReadable(tester, find.textContaining('Checking'));
  });

  group('quick categorizing in large text', () {
    Future<Rect> pumpBar(WidgetTester tester, {required double textScale}) async {
      await pump(tester, rows['a transaction to categorize']!.$1(), textScale: textScale);
      return tester.getRect(find.byType(CategorizeActions));
    }

    testWidgets('keeps its bar low and its button readable', (tester) async {
      final normal = await pumpBar(tester, textScale: 1);
      expect(find.widgetWithText(TextButton, 'Skip'), findsOneWidget);

      final large = await pumpBar(tester, textScale: 2);
      expectReadable(tester, find.text('Choose category'));
      expect(find.byTooltip('Skip'), findsOneWidget);
      expect(large.height, lessThan(normal.height * 2));
    });
  });

  testWidgets('a floating button without room for its text is named by its tooltip', (tester) async {
    Widget page() => Scaffold(
          floatingActionButton: PageActionButton(
            icon: Icons.edit,
            label: 'Update the balance',
            onPressed: () {},
          ),
        );
    await pump(tester, page(), textScale: 1);
    expect(find.text('Update the balance'), findsOneWidget);

    await pump(tester, page());
    expect(find.text('Update the balance'), findsNothing);
    expect(find.byTooltip('Update the balance'), findsOneWidget);
    expect(tester.getSize(find.byType(FloatingActionButton)), const Size.square(56));
  });

  testWidgets('the questions of an import are not cut off', (tester) async {
    final client = MockClient(
      (_) async => http.Response(jsonEncode({'data': setupJson(templateDate: '2026-05-04')}), 200),
    );
    await pump(tester, ImportSetupScreen(id: 'imp', service: ImportSetupService(client: client)));
    expectReadable(tester, find.text('Use the settings of your last import?'));
    expectReadable(tester, find.text('Answer the questions'));
    await tester.tap(find.text('Answer the questions'));
    await tester.pumpAndSettle();
    expectReadable(tester, find.text('Lines above the column names'));
    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();
    expectReadable(tester, find.text('Which column holds this: Date?'));
  });

  testWidgets('the titles of import and export are not cut off', (tester) async {
    await pump(tester, const ImportExportScreen());

    for (final title in ['Exports', 'Statement vault', 'CSV import']) {
      expectReadable(tester, find.text(title));
    }
    await tester.tap(find.text('Exports'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(FamilyExportsScreen), findsOneWidget);
  });
}
