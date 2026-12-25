import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sure_mobile/fork/category_avatar.dart';
import 'package:sure_mobile/fork/category_cache.dart';
import 'package:sure_mobile/fork/session.dart';
import 'package:sure_mobile/fork/spending_comparison.dart';
import 'package:sure_mobile/fork/spending_comparison_screen.dart';
import 'package:sure_mobile/fork/strings/spending_comparison_strings.dart';
import 'package:sure_mobile/fork/transaction_filter.dart';
import 'package:sure_mobile/l10n/app_localizations.dart';
import 'package:sure_mobile/models/category.dart' as models;
import 'package:sure_mobile/providers/auth_provider.dart';
import 'package:sure_mobile/providers/privacy_provider.dart';
import 'package:sure_mobile/theme/sure_theme.dart';

import '../support/ink.dart';
import '../support/insight_fixtures.dart';

Map<String, dynamic> _category(
  String name, {
  Object? id = 'same as name',
  String? filterValue,
  required String total,
  String? normal,
  String? change,
  String? ratio,
  bool? direct,
  List<Map<String, dynamic>>? subcategories,
}) =>
    {
      'id': id == 'same as name' ? name : id,
      'name': name,
      'color': '#aabbcc',
      'filter_value': filterValue ?? name,
      'total': total,
      'normal': normal,
      'change': change,
      'ratio': ratio,
      if (direct != null) 'direct': direct,
      if (subcategories != null) 'subcategories': subcategories,
    };

Map<String, dynamic> _comparison(
  List<Map<String, dynamic>> categories, {
  String currency = 'EUR',
  String total = '500.0',
  String? normalTotal = '400.4',
  bool isInProgress = true,
}) =>
    {
      'currency': currency,
      'period': {'start_date': '2026-06-01', 'end_date': '2026-06-15'},
      'in_progress': isInProgress,
      'baseline_period': normalTotal == null
          ? null
          : {'start_date': '2025-06-01', 'end_date': '2026-05-31'},
      'comparable': normalTotal != null,
      'total': total,
      'normal_total': normalTotal,
      'categories': categories,
    };

http.Response _json(Object body, [int status = 200]) => http.Response(
      jsonEncode(body),
      status,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );

void main() {
  const strings = SpendingComparisonStrings(Locale('en'));

  final food = _category(
    'Food',
    total: '300.5',
    normal: '200.0',
    change: '100.5',
    ratio: '0.5025',
    subcategories: [
      _category('Dining', total: '200.5', normal: '100.0', change: '100.5', ratio: '1.005', direct: false),
      _category('Food', total: '100.0', normal: '100.0', change: '0.0', ratio: '0.0', direct: true),
    ],
  );
  final travel = _category(
    'Travel',
    total: '0.0',
    normal: '150.0',
    change: '-150.0',
    ratio: '-1.0',
    subcategories: [],
  );
  final gifts = _category(
    'Gifts',
    total: '199.5',
    normal: '0.0',
    change: '199.5',
    subcategories: [],
  );
  final rent = _category(
    'Rent',
    total: '50.4',
    normal: '50.0',
    change: '0.4',
    ratio: '0.008',
    subcategories: [],
  );

  Future<List<Uri>> pumpScreen(
    WidgetTester tester,
    Future<http.Response> Function(http.Request request) answer, {
    bool hideAmounts = false,
    ValueChanged<TransactionFilter>? onOpen,
  }) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(1080, 3200);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    final requested = <Uri>[];
    final client = MockClient((request) {
      requested.add(request.url);
      return answer(request);
    });
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<AuthProvider>(create: (_) => SignedInAuthProvider()),
          ChangeNotifierProvider(create: (_) => PrivacyProvider(initialHidden: hideAmounts)),
        ],
        child: MaterialApp(
          theme: SureTheme.light,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: SpendingComparisonScreen(
            service: SpendingComparisonService(client: client),
            clock: () => DateTime(2026, 6, 15),
            openTransactions: (_, filter) async => onOpen?.call(filter),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return requested;
  }

  testWidgets('the rows of the cards show ink and are at least 48 px high', (tester) async {
    await pumpScreen(tester, (_) async => _json(_comparison([food, gifts, rent, travel])));
    final rows = find.ancestor(
      of: find.text('Gifts'),
      matching: find.byWidgetPredicate((widget) => widget is InkWell && widget.onTap != null),
    );
    expect(rows, findsNWidgets(2));

    for (final row in rows.evaluate()) {
      final shape = tester.getRect(find.byWidget(row.widget));
      expect(shape.height, greaterThanOrEqualTo(48));
      await expectInk(tester, position: shape.center, shape: shape);
    }
  });

  testWidgets('compares the month so far in the words of the web', (tester) async {
    final requested = await pumpScreen(
      tester,
      (_) async => _json(_comparison([food, gifts, rent, travel])),
    );

    expect(requested.single.path, '/api/v1/spending_vs_normal');
    expect(requested.single.queryParameters, {'start_date': '2026-06-01', 'end_date': '2026-06-30'});
    expect(
      find.text('€500 spent so far. Normal for this many days is €400, based on June 1, 2025 to May 31, 2026.'),
      findsOneWidget,
    );

    // Most increased first; a change under 1 is left out
    final changes = ['+€200', '+€101', '−€150'].map((amount) => tester.getTopLeft(find.text(amount)).dy);
    expect(changes, orderedEquals([...changes]..sort()));
    expect(find.text('+€0'), findsNothing);

    expect(find.text('€100.50 more than normal (50%)'), findsOneWidget);
    // Nothing is normal here, so there is no percentage
    expect(find.text('€199.50 more than normal'), findsOneWidget);
    expect(find.text('Normal: €50.00'), findsOneWidget);
    // Listed as a change only, as nothing was spent
    expect(find.text('Travel'), findsOneWidget);
  });

  testWidgets('words a finished period differently', (tester) async {
    await pumpScreen(tester, (_) async => _json(_comparison([food], isInProgress: false)));

    expect(find.textContaining('spent in this period. Normal for a period this long is €400'), findsOneWidget);
  });

  testWidgets('says when there is not enough history', (tester) async {
    final unknown = _category('Food', total: '300.0', subcategories: []);
    await pumpScreen(tester, (_) async => _json(_comparison([unknown], normalTotal: null)));

    expect(find.text(strings.summaryWithoutHistory('€500')), findsOneWidget);
    expect(find.text(strings.noHistory), findsOneWidget);
    expect(find.textContaining('Normal:'), findsNothing);
  });

  testWidgets('says when nothing changed or nothing was spent', (tester) async {
    var categories = [rent];
    await pumpScreen(tester, (_) async => _json(_comparison(categories)));
    expect(find.text(strings.noChanges), findsOneWidget);

    categories = [travel];
    await tester.tap(find.byTooltip(strings.previousPeriod));
    await tester.pumpAndSettle();
    expect(find.text(strings.noSpending), findsOneWidget);
    expect(find.text(strings.whatChanged), findsNothing);
  });

  testWidgets('hides every amount and percentage', (tester) async {
    await pumpScreen(tester, (_) async => _json(_comparison([food, travel])), hideAmounts: true);

    for (final amount in ['500', '400', '300', '101', '150', '50%']) {
      expect(find.textContaining(amount), findsNothing, reason: amount);
    }
    expect(find.text('€•••• more than normal (••••%)'), findsOneWidget);
  });

  for (final (currency, total, text) in [
    ('JPY', '12345.0', '¥12,345'),
    ('HUF', '12345.0', 'Ft12,345'),
    ('KWD', '12.345', 'KWD12.35'),
  ]) {
    testWidgets('takes $currency as major units', (tester) async {
      final spent = _category('Food', total: total, subcategories: []);
      await pumpScreen(
        tester,
        (_) async => _json(_comparison([spent], currency: currency, normalTotal: null)),
      );

      final shown = tester
          .widgetList<Text>(find.byType(Text))
          .map((widget) => widget.data?.replaceAll('\u00A0', ''));
      expect(shown, contains(text));
    });
  }

  testWidgets('shows a category with the icon it has in the app', (tester) async {
    Session.reset();
    addTearDown(Session.reset);
    await CategoryCache.instance.replace([models.Category(id: 'Food', name: 'Food', icon: 'pizza')]);
    await pumpScreen(tester, (_) async => _json(_comparison([food, rent])));

    CategoryIconTile tileOf(String name) => tester.widget(
          find.descendant(
            of: find.widgetWithText(InkWell, name).last,
            matching: find.byType(CategoryIconTile),
          ),
        );
    expect(tileOf('Food').iconName, 'pizza');
    expect(tileOf('Food').color, const Color(0xFFAABBCC));
    expect(tileOf('Rent').iconName, isNull);
  });

  testWidgets('shows the subcategories on request', (tester) async {
    await pumpScreen(tester, (_) async => _json(_comparison([food])));
    expect(find.text('Dining'), findsNothing);

    await tester.tap(find.byTooltip(strings.showSubcategories));
    await tester.pumpAndSettle();
    expect(find.text('Dining'), findsOneWidget);
    expect(find.text('Food (no subcategory)'), findsOneWidget);

    await tester.tap(find.byTooltip(strings.hideSubcategories));
    await tester.pumpAndSettle();
    expect(find.text('Dining'), findsNothing);
  });

  testWidgets('a late answer for another period does not replace the shown one', (tester) async {
    final slowMay = Completer<http.Response>();
    await pumpScreen(tester, (request) async {
      final isMay = request.url.queryParameters['start_date'] == '2026-05-01';
      return isMay ? await slowMay.future : _json(_comparison([rent]));
    });

    await tester.tap(find.byTooltip(strings.previousPeriod));
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    await tester.tap(find.byTooltip(strings.nextPeriod));
    await tester.pumpAndSettle();
    expect(find.text('June 2026'), findsOneWidget);

    slowMay.complete(_json(_comparison([gifts])));
    await tester.pumpAndSettle();

    expect(find.text('Rent'), findsOneWidget);
    expect(find.text('Gifts'), findsNothing);
  });

  testWidgets('opens the transactions of a category in the period', (tester) async {
    final uncategorized = _category(
      'Uncategorized',
      id: null,
      filterValue: '__uncategorized__',
      total: '10.0',
      subcategories: [],
    );
    final opened = <TransactionFilter>[];
    final requested = await pumpScreen(
      tester,
      (_) async => _json(_comparison([food, uncategorized])),
      onOpen: opened.add,
    );

    await tester.tap(find.text('Uncategorized'));
    await tester.pumpAndSettle();
    expect(opened.single.categoryIds, {TransactionFilter.uncategorizedId});
    expect(opened.single.types, {TransactionType.expense, TransactionType.income});
    expect(opened.single.date!.range.start, DateTime(2026, 6));
    expect(opened.single.date!.range.end, DateTime(2026, 6, 30));
    // Loaded again, as a transaction may have been changed there
    expect(requested, hasLength(2));

    // First among the changes, then among what was spent
    await tester.tap(find.text('Food').last);
    await tester.pumpAndSettle();
    expect(opened.last.categoryIds, {'Food'});
    expect(opened.last.includeSubcategories, isTrue);
    expect(opened.last.types, isEmpty);

    await tester.tap(find.byTooltip(strings.showSubcategories));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Food (no subcategory)'));
    await tester.pumpAndSettle();
    expect(opened.last.categoryIds, {'Food'});
    expect(opened.last.includeSubcategories, isFalse);
  });

  testWidgets('a category that no transaction can have opens nothing', (tester) async {
    final other = _category('Other Investments', id: null, total: '10.0', subcategories: []);
    final opened = <TransactionFilter>[];
    await pumpScreen(
      tester,
      (_) async => _json(_comparison([other], normalTotal: null)),
      onOpen: opened.add,
    );

    await tester.tap(find.text('Other Investments'));
    await tester.pumpAndSettle();

    expect(opened, isEmpty);
  });

  for (final (reason, answer, text) in [
    ('offline', null, strings.offline),
    ('the server is too old', _json({'status': 404, 'error': 'Not Found'}, 404), strings.unsupportedByServer),
    ('the session is over', _json({'error': 'unauthorized'}, 401), strings.signInAgain),
    ('the server fails', _json({}, 500), strings.loadFailed),
    ('the answer is unreadable', _json({'currency': 'EUR'}), strings.loadFailed),
  ]) {
    testWidgets('explains when $reason and tries again', (tester) async {
      var isFixed = false;
      await pumpScreen(tester, (_) async {
        if (isFixed) return _json(_comparison([rent]));
        return answer ?? (throw http.ClientException('offline'));
      });
      expect(find.text(text), findsOneWidget);

      isFixed = true;
      await tester.tap(find.text('Try Again'));
      await tester.pumpAndSettle();
      expect(find.text(strings.noChanges), findsOneWidget);
    });
  }

  testWidgets('keeps the numbers when reloading fails, and says so', (tester) async {
    var isOnline = true;
    await pumpScreen(tester, (_) async {
      if (!isOnline) throw http.ClientException('offline');
      return _json(_comparison([rent]));
    });

    isOnline = false;
    await tester.drag(find.byType(CustomScrollView), const Offset(0, 400));
    await tester.pumpAndSettle();

    expect(find.text(strings.outdated), findsOneWidget);
    expect(find.text(strings.noChanges), findsOneWidget);
  });
}
