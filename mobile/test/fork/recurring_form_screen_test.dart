import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sure_mobile/fork/category_avatar.dart';
import 'package:sure_mobile/fork/recurring_form_fields.dart';
import 'package:sure_mobile/fork/recurring_form_screen.dart';
import 'package:sure_mobile/fork/recurring_service.dart';
import 'package:sure_mobile/l10n/app_localizations.dart';
import 'package:sure_mobile/models/account.dart';
import 'package:sure_mobile/models/category.dart' as models;
import 'package:sure_mobile/providers/accounts_provider.dart';
import 'package:sure_mobile/providers/categories_provider.dart';
import 'package:sure_mobile/providers/privacy_provider.dart';
import 'package:sure_mobile/theme/sure_theme.dart';

import '../support/refused_connection.dart';
import '../support/taps.dart';

class _FakeAccountsProvider extends AccountsProvider {
  @override
  String? get familyCurrency => 'EUR';

  @override
  List<Account> get accounts => [
        Account(id: 'a1', name: 'Checking', balance: '0', currency: 'EUR', accountType: 'depository'),
        Account(id: 'a2', name: 'Dollars', balance: '0', currency: 'USD', accountType: 'depository'),
      ];
}

class _FakeCategoriesProvider extends CategoriesProvider {
  @override
  List<models.Category> get categories => [models.Category(id: 'c1', name: 'Housing')];

  @override
  Future<void> fetchCategories({required String accessToken}) async {}
}

const _bill = <String, dynamic>{
  'id': 'r1',
  'name': 'Rent',
  'display_name': 'Rent',
  'amount_decimal': '950.0',
  'currency': 'EUR',
  'bill_type': 'bill',
  'category_id': 'c1',
  'account': {'id': 'a1', 'name': 'Checking'},
  'autopay': false,
  'reference_only': false,
  'next_due_date': '2026-12-05',
  'frequency_preset': 'monthly',
  'frequency_day_of_month': 5,
  'frequency_once_on': '2026-12-05',
};

void main() {
  late Object refused;
  setUpAll(() async => refused = await refusedConnection());

  setUp(() => SharedPreferences.setMockInitialValues({}));

  http.Response json(Object body, [int status = 200]) => http.Response(
        jsonEncode(body),
        status,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );

  // Set by the test's server for every POST and PATCH
  late List<Map<String, dynamic>> sent;
  late Map<String, dynamic>? saved;
  late int maybeSavedCount;
  setUp(() {
    sent = [];
    saved = null;
    maybeSavedCount = 0;
  });

  MockClient server({
    Map<String, dynamic> bill = _bill,
    http.Response Function()? onSave,
  }) {
    return MockClient((request) async {
      if (request.method == 'GET') return json(bill);
      sent.add((jsonDecode(request.body) as Map)['declared_bill'] as Map<String, dynamic>);
      return onSave?.call() ?? json(bill);
    });
  }

  Future<void> openForm(
    WidgetTester tester,
    http.Client client, {
    String? seriesId,
    bool isIncome = false,
    bool hidesAmounts = false,
    Locale phone = const Locale('en', 'US'),
  }) async {
    tester.view.physicalSize = const Size(1080, 4800);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    tester.platformDispatcher.localeTestValue = phone;
    addTearDown(tester.platformDispatcher.clearLocaleTestValue);

    final service = RecurringService(client: client);
    Future<String?> loadToken() async => 'token';
    DateTime clock() => DateTime(2026, 12, 1, 9);
    final form = seriesId == null
        ? RecurringFormScreen.create(
            isIncome: isIncome,
            onSaved: (bill) => saved = bill,
            onMaybeSaved: () => maybeSavedCount++,
            service: service,
            accessTokenLoader: loadToken,
            clock: clock,
          )
        : RecurringFormScreen.edit(
            seriesId: seriesId,
            onSaved: (bill) => saved = bill,
            onMaybeSaved: () => maybeSavedCount++,
            service: service,
            accessTokenLoader: loadToken,
            clock: clock,
          );

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider(create: (_) => PrivacyProvider(initialHidden: hidesAmounts)),
          ChangeNotifierProvider<AccountsProvider>(create: (_) => _FakeAccountsProvider()),
          ChangeNotifierProvider<CategoriesProvider>(create: (_) => _FakeCategoriesProvider()),
        ],
        child: MaterialApp(
          theme: SureTheme.light,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(builder: (_) => form),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  Finder field(String label) => find.widgetWithText(TextField, label);

  Future<void> select(WidgetTester tester, String label, String option) async {
    await tester.tap(find.ancestor(
      of: find.text(label),
      matching: find.byWidgetPredicate((widget) => widget is RecurringSelect),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text(option).last);
    await tester.pumpAndSettle();
  }

  Future<void> save(WidgetTester tester) async {
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
  }

  testWidgets('a missing name comes into view, even from the end of the form', (tester) async {
    await openForm(tester, server());
    tester.view.physicalSize = const Size(900, 1500);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('More options'));
    await tester.pumpAndSettle();
    final appBarBottom = tester.getRect(find.byType(AppBar)).bottom;
    expect(tester.getRect(field('Name')).bottom, lessThan(appBarBottom));

    await save(tester);
    expect(find.text('Check the marked fields'), findsOneWidget);
    expect(tester.getRect(field('Name')).top, greaterThanOrEqualTo(appBarBottom));
    expect(sent, isEmpty);
  });

  testWidgets('creates a bill with the entered amount as an exact decimal', (tester) async {
    await openForm(tester, server(), phone: const Locale('de', 'DE'));

    expect(find.text('New bill'), findsOneWidget);
    await tester.enterText(field('Name'), 'Rent');
    await tester.enterText(field('Amount'), '1.234,56');
    await select(tester, 'Paid from', 'Checking');
    await select(tester, 'How often', 'Custom interval');
    await tester.enterText(field('Repeats every'), '3');
    await select(tester, 'Unit', 'weeks');
    expect(tester.widget<CategoryAvatar>(find.byType(CategoryAvatar)).category, isNull);
    await tester.tap(find.text('Uncategorized'));
    await tester.pumpAndSettle();
    await tapControl(tester, find.text('Housing'));
    await tester.pumpAndSettle();
    final tile = tester.widget<CategoryAvatar>(find.byType(CategoryAvatar));
    expect(tile.category?.name, 'Housing');
    await save(tester);

    expect(sent, [
      {
        'name': 'Rent',
        'amount': '1234.56',
        'account_id': 'a1',
        'currency': 'EUR',
        'first_due_on': '2026-12-01',
        'is_income': false,
        'frequency_preset': 'interval',
        'frequency_interval': 3,
        'frequency_interval_unit': 'weekly',
        'category_id': 'c1',
        'payment_url': '',
        'bank_reference': '',
        'reference_only': false,
        'autopay': false,
        'notes': '',
      },
    ]);
    expect(saved, _bill);
  });

  testWidgets('a comma works as the decimal separator on an English phone', (tester) async {
    await openForm(tester, server());

    await tester.enterText(field('Name'), 'Rent');
    await tester.enterText(field('Amount'), '12,5');
    await save(tester);

    expect(sent.single['amount'], '12.5');
  });

  testWidgets('income asks for a payday and offers no bill options', (tester) async {
    await openForm(tester, server(), isIncome: true);

    expect(find.text('New income'), findsOneWidget);
    expect(find.text('Next payday'), findsOneWidget);
    expect(find.text('Every 2 weeks'), findsOneWidget);
    expect(find.text('Category'), findsNothing);
    await tester.tap(find.text('More options'));
    await tester.pumpAndSettle();
    expect(field('Notes'), findsOneWidget);
    expect(find.text('Payment link'), findsNothing);

    await tester.enterText(field('Source'), 'Employer');
    await tester.enterText(field('Amount per paycheck'), '2500');
    await save(tester);

    expect(sent.single['is_income'], isTrue);
    expect(sent.single.containsKey('category_id'), isFalse);
  });

  testWidgets('a new bill takes the currency of its account until one is picked', (tester) async {
    await openForm(tester, server());

    await select(tester, 'Paid from', 'Dollars');
    expect(tester.widget<TextField>(field('Amount')).decoration?.suffixText, 'USD');

    await select(tester, 'Currency', 'GBP');
    await select(tester, 'Paid from', 'Checking');
    expect(tester.widget<TextField>(field('Amount')).decoration?.suffixText, 'GBP');
  });

  testWidgets('editing starts from the saved bill and sends only what changed', (tester) async {
    await openForm(tester, server(), seriesId: 'r1');

    expect(find.text('Edit bill'), findsOneWidget);
    expect(find.text('950'), findsOneWidget);
    expect(find.text('Housing'), findsOneWidget);
    expect(find.text('5th'), findsOneWidget);
    expect(find.text('Currency'), findsNothing);

    await tester.enterText(field('Amount'), '975');
    await tester.tap(find.text('More options'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pays automatically'));
    await save(tester);

    expect(sent, [
      {'amount': '975', 'autopay': true},
    ]);
  });

  for (final (currency, decimal, phone, shown, sentAmount) in const [
    ('HUF', '12500.0', Locale('en', 'US'), '12500', '12501'),
    ('RSD', '1500.5', Locale('en', 'US'), '1500.50', '1500.51'),
    ('RSD', '1500.5', Locale('de', 'DE'), '1500,50', '1500.51'),
    ('IQD', '-1500.125', Locale('de', 'DE'), '1500,125', '1500.126'),
    ('EUR', '15.98', Locale('fa', 'IR'), '15.98', '15.99'),
    ('KWD', '15.125', Locale('ar', 'EG'), '15.125', '15.126'),
  ]) {
    testWidgets('$currency keeps its exact amount on a $phone phone', (tester) async {
      await openForm(
        tester,
        server(bill: {..._bill, 'currency': currency, 'amount_decimal': decimal}),
        seriesId: 'r1',
        phone: phone,
      );
      final amount = tester.widget<TextField>(field('Amount')).controller!;
      expect(amount.text, shown);

      await tester.enterText(field('Name'), 'Flat');
      final lastDigit = int.parse(shown.substring(shown.length - 1));
      await tester.enterText(
        field('Amount'),
        '${shown.substring(0, shown.length - 1)}${lastDigit + 1}',
      );
      await save(tester);

      expect(sent, [
        {'name': 'Flat', 'amount': sentAmount},
      ]);
    });
  }

  testWidgets('each frequency asks only for its own details', (tester) async {
    await openForm(tester, server(), seriesId: 'r1');
    final detailLabels = ['On day', 'And day', 'On', 'Due on', 'In', 'Repeats every', 'Unit'];
    List<String> shownDetails() =>
        detailLabels.where((label) => find.text(label).evaluate().isNotEmpty).toList();

    expect(shownDetails(), ['On day']);

    const detailsByFrequency = {
      'Weekly': ['On'],
      'Twice a month': ['On day', 'And day'],
      'Yearly': ['On day', 'In'],
      'Custom interval': ['On day', 'Repeats every', 'Unit'],
      'Once': ['Due on'],
    };
    for (final MapEntry(key: frequency, value: details) in detailsByFrequency.entries) {
      await select(tester, 'How often', frequency);
      expect(shownDetails(), details, reason: frequency);
    }

    await select(tester, 'How often', 'Weekly');
    await select(tester, 'On', 'Friday');
    await save(tester);

    expect(sent, [
      {'frequency_preset': 'weekly', 'frequency_weekday': 5},
    ]);
  });

  testWidgets('a schedule without a preset can only be kept', (tester) async {
    await openForm(
      tester,
      server(bill: {..._bill, 'frequency_preset': 'custom', 'frequency_day_of_month': null}),
      seriesId: 'r1',
    );

    expect(find.text('Custom schedule'), findsOneWidget);
    await tester.enterText(field('Name'), 'Flat');
    await save(tester);

    expect(sent, [
      {'name': 'Flat'},
    ]);
  });

  testWidgets('an installment plan asks for its number of payments', (tester) async {
    await openForm(tester, server(), seriesId: 'r1');

    expect(find.text('Number of payments'), findsNothing);
    await select(tester, 'Kind', 'Installment plan');
    await tester.enterText(field('Number of payments'), '1');
    await save(tester);
    expect(find.text('Enter a number from 2 to 600'), findsOneWidget);
    expect(sent, isEmpty);

    await tester.enterText(field('Number of payments'), '4');
    await save(tester);
    expect(sent, [
      {
        'bill_type': 'installment',
        'end_after_count': 4,
        'frequency_preset': 'monthly',
        'frequency_day_of_month': 5,
      },
    ]);
  });

  testWidgets('a subscription can lose its renewal date', (tester) async {
    await openForm(
      tester,
      server(bill: {..._bill, 'bill_type': 'subscription', 'renews_on': '2027-03-01'}),
      seriesId: 'r1',
    );

    expect(find.text('Mar 1, 2027'), findsOneWidget);
    await tester.tap(find.byTooltip('Clear date'));
    await tester.pumpAndSettle();
    await save(tester);

    expect(sent, [
      {'renews_on': null},
    ]);
  });

  testWidgets('marks missing fields instead of sending them', (tester) async {
    await openForm(tester, server());
    expect(find.text('Enter a name'), findsNothing);

    await tester.enterText(field('Amount'), '0');
    await save(tester);

    expect(find.text('Enter a name'), findsOneWidget);
    expect(find.text('Enter an amount greater than 0'), findsOneWidget);
    expect(find.text('Check the marked fields'), findsOneWidget);
    expect(sent, isEmpty);
  });

  group('a failed save keeps the form and says why:', () {
    final failures = {
      'validation': (
        json({
          'error': 'validation_failed',
          'message': 'Recurring transaction could not be updated',
          'errors': ['Bank reference is too short'],
        }, 422),
        'Bank reference is too short',
      ),
      'preview off': (
        json({'error': 'feature_disabled', 'message': 'x'}, 403),
        'Bills are a preview feature. Turn on preview features in the settings under Display and preferences.',
      ),
      'switched off': (
        json({'error': 'recurring_disabled', 'message': 'x'}, 403),
        'Recurring transactions are switched off for your family',
      ),
      'read-only account': (
        json({'error': 'forbidden', 'message': 'x'}, 403),
        'You can only view the account of this bill, not change it',
      ),
      'old server': (
        json({'status': 404, 'error': 'Not Found'}, 404),
        'The server cannot create or edit bills yet',
      ),
      'rate limit': (json({'error': 'rate_limit_exceeded'}, 429), 'Could not save, try again later'),
      'expired session': (json({'error': 'unauthorized'}, 401), 'Session expired, sign in again'),
    };

    for (final MapEntry(key: name, value: (answer, message)) in failures.entries) {
      testWidgets(name, (tester) async {
        await openForm(tester, server(onSave: () => answer), seriesId: 'r1');
        await tester.enterText(field('Name'), 'Flat');
        await save(tester);

        expect(find.text(message), findsOneWidget);
        expect(find.text('Flat'), findsOneWidget);
        expect(saved, isNull);
      });
    }

  });

  testWidgets('stays with the entries while the server is off', (tester) async {
    final requests = <String>[];
    await openForm(tester, MockClient((request) async {
      requests.add(request.method);
      throw refused;
    }));
    await tester.enterText(field('Name'), 'Rent');
    await tester.enterText(field('Amount'), '950');
    await save(tester);
    await save(tester);

    expect(find.text('Sure cannot be reached at the moment. Nothing was saved. Please try again.'), findsOneWidget);
    expect(find.text('Rent'), findsOneWidget);
    expect(maybeSavedCount, 0);
    expect(requests, ['POST', 'POST']);
  });

  testWidgets('an earlier create may be saved although the server is off now', (tester) async {
    var isOff = false;
    await openForm(tester, MockClient((_) async {
      throw isOff ? refused : http.ClientException('lost');
    }));
    await tester.enterText(field('Name'), 'Rent');
    await tester.enterText(field('Amount'), '950');
    await save(tester);
    isOff = true;
    await save(tester);

    expect(find.textContaining('Your entries may have been saved'), findsOneWidget);
  });

  group('a lost answer', () {
    http.Response lost() => throw http.ClientException('offline');
    const maybeSaved = 'No answer from the server. Your entries may have been saved. '
        'You can save again, that does not create a second one.';

    // The first POST is carried out or not, but never answered
    MockClient losingServer({required bool savesFirst, required List<String> writes}) {
      final stored = <Map<String, dynamic>>[];
      return MockClient((request) async {
        if (request.method == 'GET') {
          final isList = request.url.path.endsWith('/recurring_transactions');
          return isList
              ? json({
                  'recurring_transactions': stored,
                  'pagination': {'page': 1, 'total_pages': 1},
                })
              : json(stored.firstWhere((bill) => bill['id'] == request.url.pathSegments.last));
        }

        writes.add(request.method);
        final fields = (jsonDecode(request.body) as Map)['declared_bill'] as Map<String, dynamic>;
        sent.add(fields);
        final isFirst = writes.length == 1;
        final bill = {
          ..._bill,
          'id': 'new${writes.length}',
          'name': fields['name'],
          'display_name': fields['name'],
          'amount_decimal': '${fields['amount']}.0',
          'account': null,
          'manual': true,
          'anchor_date': fields['first_due_on'],
        };
        if (!isFirst || savesFirst) stored.add(bill);
        return isFirst ? lost() : json(bill, 201);
      });
    }

    Future<void> createWithLostAnswer(WidgetTester tester, http.Client client) async {
      await openForm(tester, client);
      await tester.enterText(field('Name'), 'Rent');
      await tester.enterText(field('Amount'), '950');
      await save(tester);

      expect(find.text(maybeSaved), findsOneWidget);
      expect(maybeSavedCount, 1);
      expect(saved, isNull);
    }

    testWidgets('of a create that was saved is found when saving again', (tester) async {
      final writes = <String>[];
      await createWithLostAnswer(tester, losingServer(savesFirst: true, writes: writes));

      await save(tester);

      expect(writes, ['POST']);
      expect(saved?['id'], 'new1');
      expect(find.text('open'), findsOneWidget);
    });

    testWidgets('of a create shows the saved bill when the entries changed since', (tester) async {
      final writes = <String>[];
      await createWithLostAnswer(tester, losingServer(savesFirst: true, writes: writes));

      await tester.enterText(field('Name'), 'Flat');
      await save(tester);

      expect(writes, ['POST']);
      expect(saved?['id'], 'new1');
      expect(find.text('Edit bill'), findsOneWidget);
      expect(find.text('Rent'), findsOneWidget);
      expect(
        find.text('Your first attempt was saved, this is it. Change it here if needed.'),
        findsOneWidget,
      );

      await tester.enterText(field('Name'), 'Flat');
      await save(tester);
      expect(writes, ['POST', 'PATCH']);
      expect(sent.last, {'name': 'Flat'});
    });

    testWidgets('of a create that was not saved creates it once', (tester) async {
      final writes = <String>[];
      await createWithLostAnswer(tester, losingServer(savesFirst: false, writes: writes));

      await tester.enterText(field('Name'), 'Flat');
      await save(tester);

      expect(writes, ['POST', 'POST']);
      expect(saved?['name'], 'Flat');
    });

    for (final (name, answer) in [
      ('no answer', lost),
      ('a server error', () => json({'error': 'internal_server_error'}, 500)),
      ('an unreadable answer', () => http.Response('<html>', 200)),
    ]) {
      testWidgets('of an edit with $name lets the old values be saved again', (tester) async {
        await openForm(tester, server(onSave: answer), seriesId: 'r1');
        await tester.enterText(field('Name'), 'Flat');
        await save(tester);
        expect(find.text(maybeSaved), findsOneWidget);
        expect(maybeSavedCount, 1);

        await tester.enterText(field('Name'), 'Rent');
        await save(tester);
        expect(sent, hasLength(2));
        expect(sent.last['name'], 'Rent');
      });
    }
  });

  testWidgets('a bill that does not load can be tried again', (tester) async {
    var isOnline = false;
    final client = MockClient((_) async {
      if (!isOnline) throw http.ClientException('offline');
      return json(_bill);
    });
    await openForm(tester, client, seriesId: 'r1');

    expect(find.text('No connection to the server'), findsOneWidget);
    expect(find.text('Save'), findsNothing);

    isOnline = true;
    await tester.tap(find.text('Try Again'));
    await tester.pumpAndSettle();
    expect(find.text('950'), findsOneWidget);
  });

  testWidgets('leaving asks only when something was edited', (tester) async {
    await openForm(tester, server(), seriesId: 'r1');
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('open'), findsOneWidget);

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.enterText(field('Name'), 'Flat');
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('Discard your changes?'), findsOneWidget);

    await tester.tap(find.text('Keep editing'));
    await tester.pumpAndSettle();
    expect(find.text('Flat'), findsOneWidget);

    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Discard'));
    await tester.pumpAndSettle();
    expect(find.text('open'), findsOneWidget);
    expect(sent, isEmpty);
  });

  testWidgets('a hidden amount shows only while it is edited', (tester) async {
    await openForm(tester, server(), seriesId: 'r1', hidesAmounts: true);
    expect(tester.widget<TextField>(field('Amount')).obscureText, isTrue);

    await tester.tap(field('Amount'));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(field('Amount')).obscureText, isFalse);
  });
}
