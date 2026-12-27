import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sure_mobile/fork/account_pages.dart';
import 'package:sure_mobile/fork/recurring_form_fields.dart';

import '../support/messages.dart';
import 'support/managed_account_fixtures.dart';

const _loanDetails = {
  'initial_balance': '200000.0',
  'interest_rate': '3.5',
  'rate_type': 'variable',
  'down_payment': null,
  'start_date': '2020-01-15',
  'term_months': 360,
  'day_count_convention': 'thirty_360',
  'insurance_rate': null,
  'insurance_rate_type': null,
  'principal_only_transfers': false,
  'rate_changes': [
    {'effective_date': '2022-01-01', 'rate': '4.25'},
  ],
  'rate_schedule_snapshot': 'snapshot',
};

const _vehicleDetails = {
  'make': 'VW',
  'model': 'Golf',
  'year': 2020,
  'mileage_value': 15000,
  'mileage_unit': 'km',
  'initial_balance': '20000.0',
  'purchase_date': '2021-05-01',
};

const _address = {
  'line1': 'Main St 1',
  'line2': null,
  'locality': 'Berlin',
  'region': null,
  'country': 'DE',
  'postal_code': '10115',
};

/// Opened from another page, as closing the form needs one below.
class _Launcher extends StatelessWidget {
  final Widget page;

  const _Launcher(this.page);

  @override
  Widget build(BuildContext context) => Scaffold(
        body: TextButton(
          onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page)),
          child: const Text('Open'),
        ),
      );
}

void main() {
  Future<void> openForm(
    WidgetTester tester,
    AccountManageServer backend, {
    String? typeLabel,
  }) async {
    final isNew = typeLabel != null;
    final page = isNew
        ? AccountTypesScreen(service: backend.service)
        : AccountEditScreen(accountId: 'acc', service: backend.service);
    await backend.pump(tester, _Launcher(page));
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    if (!isNew) return;
    await tester.tap(find.text(typeLabel));
    await tester.pumpAndSettle();
  }

  Future<void> enter(WidgetTester tester, String label, String text) async {
    final field = find.widgetWithText(TextFormField, label);
    await tester.ensureVisible(field);
    await tester.enterText(field, text);
    await tester.pump();
  }

  Future<void> choose(WidgetTester tester, String label, String option) async {
    final select = find.byWidgetPredicate(
      (widget) => widget is RecurringSelect && widget.label == label,
    );
    await tester.ensureVisible(select);
    await tester.pumpAndSettle();
    await tester.tap(select);
    await tester.pumpAndSettle();
    await tester.tap(find.text(option).last);
    await tester.pumpAndSettle();
  }

  Future<void> save(WidgetTester tester) async {
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pumpAndSettle();
  }

  group('adding', () {
    testWidgets('a bank account sends what was entered and refreshes the app', (tester) async {
      final backend = AccountManageServer();
      await openForm(tester, backend, typeLabel: 'Cash');

      await enter(tester, 'Account name', ' Giro ');
      await enter(tester, 'Balance on the opening date', '1.234,5');
      await choose(tester, 'Account type', 'Savings');
      await choose(tester, 'Currency', 'EUR · Euro');
      await save(tester);

      expect(backend.sentAccount, {
        'account_type': 'depository',
        'name': 'Giro',
        'balance': '1234.5',
        'currency': 'EUR',
        'opening_balance_date': '2024-12-27',
        'subtype': 'savings',
      });
      expect(backend.server.accounts.loads, greaterThan(0));
      expect(find.text('Open'), findsOneWidget);
      expectPlainMessage(tester, '"Depot" created');
    });

    testWidgets('a loan sends its details and rate changes', (tester) async {
      final backend = AccountManageServer();
      await openForm(tester, backend, typeLabel: 'Loan');

      await enter(tester, 'Account name', 'House');
      await enter(tester, 'Balance today', '180000');
      await enter(tester, 'Original loan balance', '200000');
      expect(find.text('Rate changes'), findsNothing);
      await choose(tester, 'Rate type', 'Variable');
      await tester.ensureVisible(find.text('Add rate change'));
      await tester.tap(find.text('Add rate change'));
      await tester.pumpAndSettle();
      final newRate = find.widgetWithText(TextFormField, 'Interest rate').last;
      await tester.ensureVisible(newRate);
      await tester.enterText(newRate, '4,25');
      await save(tester);
      expect(backend.writes, isEmpty, reason: 'The date is missing');
      expect(
        tester
            .widget<RecurringTapField>(find.widgetWithText(RecurringTapField, 'Effective date'))
            .error,
        'Fill in this field',
      );

      final date = find.widgetWithText(RecurringTapField, 'Effective date');
      await tester.ensureVisible(date);
      await tester.pumpAndSettle();
      await tester.tap(date);
      await tester.pumpAndSettle();
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      await save(tester);

      final today = DateTime.now().toIso8601String().substring(0, 10);
      expect(backend.sentAccount['type_details'], {
        'initial_balance': '200000',
        'rate_type': 'variable',
        'day_count_convention': 'thirty_360',
        'principal_only_transfers': false,
        'rate_changes': [
          {'effective_date': today, 'rate': '4.25'},
        ],
      });
    });

    testWidgets('a credit card sends its days and amounts', (tester) async {
      final backend = AccountManageServer();
      await openForm(tester, backend, typeLabel: 'Credit Card');

      await enter(tester, 'Account name', 'Visa');
      await enter(tester, 'Balance on the opening date', '250');
      await enter(tester, 'Available credit', '5000');
      await enter(tester, 'APR', '15,99');
      await choose(tester, 'Statement closes on', '3');
      await save(tester);

      expect(backend.sentAccount['type_details'], {
        'available_credit': '5000',
        'apr': '15.99',
        'statement_close_day': '3',
      });
    });

    testWidgets('a property needs its type and sends the address as one', (tester) async {
      final backend = AccountManageServer();
      await openForm(tester, backend, typeLabel: 'Property');

      await enter(tester, 'Account name', 'Flat');
      await enter(tester, 'Purchase price', '300000');
      await enter(tester, 'City', 'Berlin');
      await enter(tester, 'Year', '1400');
      await save(tester);
      expect(backend.writes, isEmpty);
      expect(find.text('Fill in this field'), findsOneWidget);
      expect(find.textContaining('Enter a number from 1500 to'), findsOneWidget);

      await enter(tester, 'Year', '1990');
      await choose(tester, 'Property type', 'Apartment');
      await choose(tester, 'Cost tag', 'House costs');
      await save(tester);

      final sent = backend.sentAccount;
      expect(sent['subtype'], 'apartment');
      final today = DateTime.now().toIso8601String().substring(0, 10);
      expect(sent['opening_balance_date'], today);
      expect(sent['type_details'], {
        'year_built': '1990',
        'area_unit': 'sqft',
        'cost_tag_id': 'tag',
        'address': {'locality': 'Berlin'},
      });
    });

    testWidgets('a vehicle sends its price as the first balance', (tester) async {
      final vehicle = AccountManageServer();
      await openForm(tester, vehicle, typeLabel: 'Vehicle');
      await enter(tester, 'Account name', 'Car');
      await enter(tester, 'Balance today', '15000');
      await enter(tester, 'Make', 'VW');
      await enter(tester, 'Purchase price', '20000');
      await save(tester);
      expect(vehicle.sentAccount['type_details'], {
        'make': 'VW',
        'mileage_unit': 'mi',
        'initial_balance': '20000',
      });
    });

    testWidgets('a crypto account sends its tax treatment', (tester) async {
      final crypto = AccountManageServer();
      await openForm(tester, crypto, typeLabel: 'Crypto');
      await enter(tester, 'Account name', 'Wallet');
      await enter(tester, 'Balance on the opening date', '1');
      await choose(tester, 'Tax treatment', 'Tax-Exempt');
      await save(tester);
      expect(crypto.sentAccount['type_details'], {'tax_treatment': 'tax_exempt'});
    });

    testWidgets('nothing is sent without a name and a readable balance', (tester) async {
      final backend = AccountManageServer();
      await openForm(tester, backend, typeLabel: 'Other Asset');
      await save(tester);
      expect(find.text('Enter a name'), findsOneWidget);
      expect(find.text('Enter a balance'), findsOneWidget);

      await enter(tester, 'Account name', 'Watch');
      await enter(tester, 'Balance on the opening date', '1,234');
      await save(tester);
      expect(find.text('At most 2 decimals'), findsOneWidget);
      expect(backend.writes, isEmpty);
    });

    testWidgets('a refusal stays in the form with the words of the server', (tester) async {
      final backend = AccountManageServer()
        ..override = (request) => request.method == 'POST'
            ? refusal(422, 'validation_failed', 'Name is already taken')
            : null;
      await openForm(tester, backend, typeLabel: 'Other Asset');
      await enter(tester, 'Account name', 'Watch');
      await enter(tester, 'Balance on the opening date', '5');
      await save(tester);
      expectErrorInSaveBar(tester, 'Name is already taken');
    });

    testWidgets('a lost answer closes the form and reloads instead of offering it again',
        (tester) async {
      final backend = AccountManageServer()
        ..override = (request) => request.method == 'POST' ? refusal(502, 'bad_gateway') : null;
      await openForm(tester, backend, typeLabel: 'Other Asset');
      await enter(tester, 'Account name', 'Watch');
      await enter(tester, 'Balance on the opening date', '5');
      final loadsBefore = backend.server.accounts.loads;
      await save(tester);
      expect(find.widgetWithText(FilledButton, 'Save'), findsNothing);
      expectErrorMessage(
        tester,
        'No answer from the server. Check the account before you try again.',
      );
      expect(backend.server.accounts.loads, greaterThan(loadsBefore));
    });

    testWidgets('an older server is told apart from a missing account', (tester) async {
      final backend = AccountManageServer()..override = (_) => missingRoute();
      await backend.pump(tester, AccountTypesScreen(service: backend.service));
      expect(find.text("Your server can't do this yet. Update it first."), findsOneWidget);

      backend.override = null;
      await tester.tap(find.text('Try Again'));
      await tester.pumpAndSettle();
      expect(find.text('Cash'), findsOneWidget);
    });
  });

  group('editing', () {
    testWidgets('sends only what changed', (tester) async {
      final backend = AccountManageServer(accountDetails(changes: {'enable_category_matcher': true}));
      await openForm(tester, backend);

      await enter(tester, 'Account name', 'Giro');
      await enter(tester, 'Balance today', '1.500');
      await tester.tap(find.text('Enable category matcher'));
      await save(tester);

      expect(backend.writes.single.url.path, accountPath);
      expect(backend.sentAccount, {
        'name': 'Giro',
        'balance': '1500',
        'enable_category_matcher': false,
      });
      expect(backend.server.accounts.loads, greaterThan(0));
    });

    testWidgets('sends nothing when nothing changed', (tester) async {
      final backend = AccountManageServer(accountDetails(type: 'loan', typeDetails: _loanDetails));
      await openForm(tester, backend);
      await save(tester);
      expect(backend.writes, isEmpty);
      expect(find.text('Open'), findsOneWidget);
    });

    testWidgets('returns the snapshot with changed rates of a loan', (tester) async {
      final backend = AccountManageServer(accountDetails(type: 'loan', typeDetails: _loanDetails));
      await openForm(tester, backend);

      final remove = find.byTooltip('Remove rate change');
      await tester.ensureVisible(remove);
      await tester.pumpAndSettle();
      await tester.tap(remove);
      await tester.pumpAndSettle();
      await save(tester);

      expect(backend.sentAccount, {
        'type_details': {'rate_changes': <Object>[], 'rate_schedule_snapshot': 'snapshot'},
      });
    });

    testWidgets('leaves the rates alone when a loan becomes a fixed one', (tester) async {
      final backend = AccountManageServer(accountDetails(type: 'loan', typeDetails: _loanDetails));
      await openForm(tester, backend);
      expect(find.text('Effective date'), findsOneWidget);
      await choose(tester, 'Rate type', 'Fixed');
      expect(find.text('Effective date'), findsNothing);
      await save(tester);
      expect(backend.sentAccount, {
        'type_details': {'rate_type': 'fixed'},
      });
    });

    testWidgets('tells the old price of a vehicle with the new one', (tester) async {
      final backend =
          AccountManageServer(accountDetails(type: 'vehicle', typeDetails: _vehicleDetails));
      await openForm(tester, backend);
      await enter(tester, 'Purchase price', '21000');
      await save(tester);
      expect(backend.sentAccount, {
        'type_details': {
          'initial_balance': '21000',
          'initial_balance_shown': '20000',
          'purchase_date': '2021-05-01',
        },
      });
    });

    testWidgets('sends only the part of an address that changed', (tester) async {
      final backend = AccountManageServer(accountDetails(
        type: 'property',
        typeDetails: {'year_built': 1990, 'area_unit': 'sqm', 'address': _address},
        changes: {'subtype': 'apartment'},
      ));
      await openForm(tester, backend);
      expect(find.text('Estimated market value'), findsOneWidget);
      await enter(tester, 'City', 'Hamburg');
      await save(tester);
      expect(backend.sentAccount, {
        'type_details': {
          'address': {'locality': 'Hamburg'},
        },
      });
    });

    testWidgets('finishes the setup of a property with its purchase date', (tester) async {
      final backend = AccountManageServer(accountDetails(
        type: 'property',
        typeDetails: {'area_unit': 'sqm', 'purchase_date': '2024-05-15'},
        changes: {'subtype': 'apartment', 'status': 'draft'},
      ));
      await openForm(tester, backend);
      await save(tester);
      expect(backend.writes, isEmpty, reason: 'Nothing changed');

      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(RecurringTapField, 'Purchase date'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('3'));
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      await save(tester);
      expect(backend.writes, isEmpty, reason: 'The date needs a price');
      expect(find.text('Enter a balance'), findsOneWidget);

      await enter(tester, 'Purchase price', '300000');
      await save(tester);
      expect(backend.sentAccount, {'balance': '300000', 'opening_balance_date': '2024-05-03'});
    });

    testWidgets('says what the server could not apply', (tester) async {
      final backend = AccountManageServer();
      await openForm(tester, backend);
      backend.details = accountDetails(changes: {'warning': 'The sign was not applied'});
      await enter(tester, 'Account name', 'Giro');
      await save(tester);
      expect(find.text('Open'), findsOneWidget);
      expectPlainMessage(tester, 'The sign was not applied');
    });

    testWidgets('a linked account has neither balance nor currency', (tester) async {
      final backend = AccountManageServer(accountDetails(
        type: 'credit_card',
        changes: {
          'linked': true,
          'card_settings': {
            'treat_balance_as_available_credit': false,
            'has_balance_sign': true,
            'balance_sign_override': 'debt',
          },
        },
      ));
      await openForm(tester, backend);
      expect(find.text('Your bank connection sets the balance and the currency.'), findsOneWidget);
      expect(find.text('Balance today'), findsNothing);
      expect(find.text('Currency'), findsNothing);

      await tester.ensureVisible(find.text('Balance is available credit'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Balance is available credit'));
      await choose(tester, 'Meaning of the reported balance', 'Automatic');
      await save(tester);
      expect(backend.sentAccount, {
        'card_settings': {'treat_balance_as_available_credit': true, 'balance_sign_override': ''},
      });
    });

    testWidgets('shows no form to someone who may only look', (tester) async {
      final backend = AccountManageServer(accountDetails(abilities: {'edit': false}));
      await openForm(tester, backend);
      expect(find.text('You can view this account, but not change it.'), findsOneWidget);
      expect(find.widgetWithText(FilledButton, 'Save'), findsNothing);
    });

    testWidgets('asks before changes are lost', (tester) async {
      final backend = AccountManageServer();
      await openForm(tester, backend);
      await enter(tester, 'Account name', 'Giro');
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('Discard your changes?'), findsOneWidget);
    });
  });
}
