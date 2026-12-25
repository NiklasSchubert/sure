import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sure_mobile/fork/api/fork_api_client.dart';
import 'package:sure_mobile/fork/recurring_form_fields.dart';
import 'package:sure_mobile/fork/transfer_form_screen.dart';
import 'package:sure_mobile/fork/transfer_service.dart';
import 'package:sure_mobile/l10n/app_localizations.dart';
import 'package:sure_mobile/models/user.dart';
import 'package:sure_mobile/providers/accounts_provider.dart';
import 'package:sure_mobile/providers/auth_provider.dart';
import 'package:sure_mobile/providers/privacy_provider.dart';
import 'package:sure_mobile/services/connectivity_service.dart';
import 'package:sure_mobile/theme/sure_theme.dart';
import 'package:sure_mobile/models/transaction_tag.dart';
import 'package:sure_mobile/providers/tags_provider.dart';

import '../support/tag_fakes.dart';
import '../support/taps.dart';
import 'support/transfer_fixtures.dart';

typedef _Respond = FutureOr<http.Response> Function();

http.Response _json(Object body, [int status = 200]) =>
    http.Response.bytes(utf8.encode(jsonEncode(body)), status);

void main() {
  late List<Map<String, dynamic>> sent;
  late List<http.Request> rateRequests;
  late RecordingTransferPublisher publisher;
  late RecordingRecalculations recalculations;
  late FakeAuthProvider auth;
  late FakeConnectivity connectivity;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    recalculations = RecordingRecalculations();
    sent = [];
    rateRequests = [];
    publisher = RecordingTransferPublisher();
    auth = FakeAuthProvider();
    connectivity = FakeConnectivity();
  });

  final accounts = [
    account('checking'),
    account('savings'),
    account('dollars', currency: 'USD'),
    account('yen', currency: 'JPY'),
    account('loan', type: 'loan', classification: 'liability'),
    account('card', type: 'credit_card', classification: 'liability'),
    account('broker', type: 'investment'),
    account('coins', type: 'crypto'),
  ];

  Future<void> openForm(
    WidgetTester tester, {
    _Respond? onCreate,
    _Respond? onRate,
    int accountCount = 8,
    bool hidesAmounts = false,
    String from = 'checking',
    Locale phone = const Locale('en', 'US'),
  }) async {
    tester.view.physicalSize = const Size(1080, 4000);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    tester.platformDispatcher.localeTestValue = phone;
    addTearDown(tester.platformDispatcher.clearLocaleTestValue);

    final service = TransferService(
      client: MockClient((request) async {
        if (request.method == 'GET') {
          rateRequests.add(request);
          return await onRate?.call() ?? _json({'rate': '1.1623'});
        }
        sent.add((jsonDecode(request.body) as Map)['transfer'] as Map<String, dynamic>);
        return await onCreate?.call() ?? _json(transferDetailsJson(), 201);
      }),
    );

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<AuthProvider>.value(value: auth),
          ChangeNotifierProvider<ConnectivityService>.value(value: connectivity),
          ChangeNotifierProvider<AccountsProvider>.value(
            value: FakeAccountsProvider(accounts.take(accountCount).toList()),
          ),
          ChangeNotifierProvider<TagsProvider>.value(
            value: FakeTagsProvider([])
              ..hasFetched = true
              ..tags = [TransactionTag(id: 'trip', name: 'Trip')],
          ),
          ChangeNotifierProvider(create: (_) => PrivacyProvider(initialHidden: hidesAmounts)),
        ],
        child: MaterialApp(
          theme: SureTheme.light,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => TransferFormScreen(
                      fromAccountId: from,
                      service: service,
                      publisher: publisher,
                      recalculations: recalculations,
                      clock: () => DateTime(2026, 12, 1, 9),
                    ),
                  ),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  Finder field(String label) => find.widgetWithText(TextField, label);
  Finder dropdown(String label) => find.descendant(
        of: find.ancestor(
          of: find.text(label),
          matching: find.byWidgetPredicate((widget) => widget is RecurringSelect),
        ),
        matching: find.byWidgetPredicate((widget) => widget is DropdownButton),
      );
  String? selected(WidgetTester tester, String label) =>
      tester.widget<DropdownButton<String?>>(dropdown(label)).value;

  Future<void> select(WidgetTester tester, String label, String accountId) async {
    await tester.tap(dropdown(label));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Account $accountId').last);
    await tester.pumpAndSettle();
  }

  Future<void> save(WidgetTester tester) async {
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
  }

  bool isFormOpen() => find.text('New transfer').evaluate().isNotEmpty;

  testWidgets('sends exact amounts, notes, fees and a key', (tester) async {
    await openForm(tester, phone: const Locale('de', 'DE'));
    await select(tester, 'To', 'savings');
    await tester.enterText(field('Amount'), '1.234,56');
    await tester.enterText(field('Notes'), ' Rainy day ');
    await tester.tap(find.text('Bank charges'));
    await tester.pumpAndSettle();
    await tester.enterText(field('Outgoing fee'), '1,5');
    await tester.enterText(field('Incoming fee'), '0,00');
    await tapControl(tester, find.text('Tags'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Trip'));
    await tester.pump();
    await tester.tap(find.text('Apply'));
    await tester.pumpAndSettle();
    final tokensBefore = auth.tokenRequests;
    await save(tester);

    final key = sent.single.remove('idempotency_key');
    expect(key, matches(RegExp(r'^[0-9a-f-]{36}$')));
    expect(sent.single, {
      'from_account_id': 'checking',
      'to_account_id': 'savings',
      'amount': '1234.56',
      'date': '2026-12-01',
      'source_fee_amount': '1.5',
      'destination_fee_amount': '0',
      'notes': 'Rainy day',
      'tag_ids': ['trip'],
    });
    expect(publisher.calls, ['token: published transfer']);
    expect(auth.tokenRequests, tokensBefore + 1);
    expect(recalculations.followed, [
      {'checking', 'savings'},
    ]);
    expect(isFormOpen(), isFalse);
    expect(find.text('Transfer created'), findsOneWidget);
  });

  testWidgets('asks for what is missing before it sends anything', (tester) async {
    await openForm(tester);
    await save(tester);

    expect(find.text('Check the marked fields'), findsOneWidget);
    expect(find.text('Enter an amount above zero, with at most 2 decimals'), findsOneWidget);
    expect(find.text('Choose an account'), findsNWidgets(2));

    await select(tester, 'To', 'savings');
    for (final amount in ['0', '-5', '1.234', 'abc']) {
      await tester.enterText(field('Amount'), amount);
      await save(tester);
    }
    expect(sent, isEmpty);
  });

  testWidgets('a wrong fee comes into view, although its section is closed', (tester) async {
    await openForm(tester);
    await select(tester, 'To', 'savings');
    await tester.enterText(field('Amount'), '10');
    await tester.tap(find.text('Bank charges'));
    await tester.pumpAndSettle();
    await tester.enterText(field('Incoming fee'), 'x');
    await tester.tap(find.text('Bank charges'));
    tester.view.physicalSize = const Size(900, 1500);
    await tester.pumpAndSettle();
    expect(field('Incoming fee'), findsNothing);

    await save(tester);
    final problem = find.text('Enter an amount above zero, with at most 2 decimals');
    expect(problem.hitTestable(), findsOneWidget);
    expect(
      tester.getRect(problem).bottom,
      lessThanOrEqualTo(tester.getRect(find.text('Check the marked fields')).top),
    );
    expect(sent, isEmpty);
  });

  testWidgets('never has the same account on both sides', (tester) async {
    await openForm(tester);
    await select(tester, 'To', 'savings');
    await select(tester, 'To', 'checking');
    expect((selected(tester, 'From'), selected(tester, 'To')), ('savings', 'checking'));

    await select(tester, 'From', 'checking');
    expect((selected(tester, 'From'), selected(tester, 'To')), ('checking', 'savings'));

    await tester.tap(find.byTooltip('Swap accounts'));
    await tester.pumpAndSettle();
    expect((selected(tester, 'From'), selected(tester, 'To')), ('savings', 'checking'));
  });

  testWidgets('says how budgets count the transfer', (tester) async {
    await openForm(tester);
    for (final (accountId, hint) in [
      ('savings', 'Counts neither as income nor as spending.'),
      ('loan', 'This is a loan payment.'),
      ('card', 'This pays off what you owe there.'),
      ('broker', 'This is an investment contribution.'),
    ]) {
      await select(tester, 'To', accountId);
      expect(find.textContaining(hint), findsOneWidget, reason: accountId);
    }

    await select(tester, 'From', 'coins');
    expect(find.text('Counts neither as income nor as spending.'), findsOneWidget);
  });

  group('between two currencies', () {
    testWidgets('shows the rate of the day and leaves it to the server', (tester) async {
      await openForm(tester);
      expect(field('Amount received'), findsNothing);
      await select(tester, 'To', 'dollars');
      await tester.enterText(field('Amount'), '10');
      await tester.pump();

      expect(rateRequests.single.url.queryParameters, {
        'from': 'EUR',
        'to': 'USD',
        'date': '2026-12-01',
      });
      expect(find.textContaining(r'1 EUR = 1.1623 USD ≈ $11.62'), findsOneWidget);

      await save(tester);
      expect(sent.single.containsKey('received_amount'), isFalse);
    });

    testWidgets('sends what arrives in the precision of its currency', (tester) async {
      await openForm(tester);
      await select(tester, 'To', 'yen');
      await tester.enterText(field('Amount'), '10.50');
      await tester.enterText(field('Amount received'), '1700.5');
      await save(tester);
      expect(find.text('Enter an amount above zero, without decimals'), findsOneWidget);
      expect(sent, isEmpty);

      await tester.enterText(field('Amount received'), '1700');
      await save(tester);
      expect((sent.single['amount'], sent.single['received_amount']), ('10.5', '1700'));
    });

    testWidgets('requires what arrives when there is no rate', (tester) async {
      await openForm(tester, onRate: () => _json({'error': 'exchange_rate_unavailable'}, 404));
      await select(tester, 'To', 'dollars');
      await tester.enterText(field('Amount'), '10');
      await save(tester);

      expect(find.textContaining('There is no exchange rate'), findsWidgets);
      expect(sent, isEmpty);
    });

    testWidgets('forgets what arrives when the currency changes', (tester) async {
      await openForm(tester);
      await select(tester, 'To', 'dollars');
      await tester.enterText(field('Amount received'), '12');
      await select(tester, 'To', 'yen');

      expect(tester.widget<TextField>(field('Amount received')).controller?.text, isEmpty);
    });

    testWidgets('an older rate does not replace the one asked for later', (tester) async {
      final answers = [Completer<http.Response>(), Completer<http.Response>()];
      await openForm(tester, onRate: () => answers[rateRequests.length - 1].future);
      await select(tester, 'To', 'dollars');
      await select(tester, 'To', 'yen');
      answers[1].complete(_json({'rate': '170'}));
      await tester.pump();
      answers[0].complete(_json({'rate': '1.1'}));
      await tester.pump();

      expect(find.textContaining('1 EUR = 170 JPY'), findsOneWidget);
    });
  });

  testWidgets('does not send or queue anything while offline', (tester) async {
    connectivity.isOnline = false;
    await openForm(tester);
    expect(find.textContaining('You are offline.'), findsOneWidget);
    await select(tester, 'To', 'savings');
    await tester.enterText(field('Amount'), '10');
    await save(tester);

    expect(find.textContaining('You are offline.'), findsOneWidget);
    expect(sent, isEmpty);
    expect(isFormOpen(), isTrue);
  });

  testWidgets('sends a double tap once', (tester) async {
    final answer = Completer<http.Response>();
    await openForm(tester, onCreate: () => answer.future);
    await select(tester, 'To', 'savings');
    await tester.enterText(field('Amount'), '10');
    await tester.tap(find.text('Save'));
    await tester.tap(find.text('Save'));
    await tester.pump();
    answer.complete(_json(transferDetailsJson(), 201));
    await tester.pumpAndSettle();

    expect(sent, hasLength(1));
  });

  testWidgets('after a lost answer it sends the very same request again', (tester) async {
    final answers = <_Respond>[
      () => throw http.ClientException('lost'),
      () => http.Response('Bad gateway', 502),
      () => _json(transferDetailsJson()),
    ];
    await openForm(tester, onCreate: () => answers[sent.length - 1]());
    await select(tester, 'To', 'savings');
    await tester.enterText(field('Amount'), '10');
    await save(tester);

    expect(find.textContaining("It won't be booked twice"), findsOneWidget);
    expect(publisher.calls, ['token: unanswered']);
    await tester.tap(field('Amount'), warnIfMissed: false);
    await tester.pump();
    expect(tester.testTextInput.hasAnyClients, isFalse, reason: 'the fields are locked');

    await save(tester);
    await save(tester);
    expect(sent, hasLength(3));
    expect(sent[1], sent[0]);
    expect(sent[2], sent[0]);
    expect(publisher.calls.last, 'token: published transfer');
    expect(isFormOpen(), isFalse);
  });

  testWidgets('nothing is locked or remembered when the request was never sent', (tester) async {
    recalculations.unreachable = const ForkApiException.neverSent(isWrite: true);
    await openForm(tester);
    await select(tester, 'To', 'savings');
    await tester.enterText(field('Amount'), '10');
    await save(tester);

    expect(sent, isEmpty);
    expect(find.text('Sure cannot be reached at the moment. Nothing was saved. Please try again.'), findsOneWidget);
    expect(find.text('Discard and start over'), findsNothing);
    expect(publisher.calls, isEmpty);
    expect((await SharedPreferences.getInstance()).getKeys(), isEmpty);
  });

  testWidgets('a transfer found saved but changed since is recalculated', (tester) async {
    await openForm(tester, onCreate: () => _json({'error': 'idempotency_key_conflict'}, 409));
    await select(tester, 'To', 'savings');
    await tester.enterText(field('Amount'), '10');
    await save(tester);

    expect(recalculations.recalculated, [
      {'checking', 'savings'},
    ]);
    expect(isFormOpen(), isFalse);
  });

  testWidgets('leaving without an answer warns of booking it twice', (tester) async {
    await openForm(tester, onCreate: () => throw http.ClientException('lost'));
    await select(tester, 'To', 'savings');
    await tester.enterText(field('Amount'), '10');
    await save(tester);
    await tester.pageBack();
    await tester.pumpAndSettle();

    expect(find.textContaining('the next time you open this form'), findsOneWidget);
    await tester.tap(find.text('Leave'));
    await tester.pumpAndSettle();
    expect(isFormOpen(), isFalse);
  });

  group('after the app was killed without an answer', () {
    Future<Map<String, Object>> storedTransfers() async {
      final prefs = await SharedPreferences.getInstance();
      return {
        for (final key in prefs.getKeys())
          if (key.startsWith('fork.unanswered_transfer')) key: prefs.getString(key)!,
      };
    }

    /// Nothing but what is stored by now survives.
    Future<void> restart(WidgetTester tester, {_Respond? onCreate}) async {
      final stored = await storedTransfers();
      await tester.pumpWidget(const SizedBox());
      SharedPreferences.setMockInitialValues(stored);
      publisher = RecordingTransferPublisher();
      await openForm(tester, onCreate: onCreate, from: 'savings', phone: const Locale('de', 'DE'));
    }

    Future<void> sendWithoutAnswer(WidgetTester tester) async {
      late Map<String, Object> storedWhileSending;
      await openForm(tester, onCreate: () async {
        storedWhileSending = await storedTransfers();
        throw http.ClientException('lost');
      });
      await select(tester, 'To', 'yen');
      await tester.enterText(field('Amount'), '10.50');
      await tester.enterText(field('Amount received'), '1700');
      await tester.enterText(field('Notes'), 'Trip');
      await save(tester);
      expect(sent, hasLength(1));
      expect(storedWhileSending, hasLength(1), reason: 'the app can be killed before the answer');
    }

    testWidgets('offers to finish the very same transfer', (tester) async {
      await sendWithoutAnswer(tester);
      await restart(tester);

      expect(find.textContaining('The server never answered this transfer'), findsOneWidget);
      expect((selected(tester, 'From'), selected(tester, 'To')), ('checking', 'yen'));
      expect(find.text('10,50'), findsOneWidget);
      expect(find.text('1700'), findsOneWidget);
      expect(find.text('Trip'), findsOneWidget);

      await save(tester);
      expect(sent, hasLength(2));
      expect(sent.last, sent.first);
      expect(publisher.calls, ['token: published transfer']);

      await restart(tester);
      expect(find.textContaining('The server never answered'), findsNothing);
    });

    testWidgets('starting over warns first and then uses a new key', (tester) async {
      await sendWithoutAnswer(tester);
      await restart(tester);
      await tester.tap(find.text('Discard and start over'));
      await tester.pumpAndSettle();
      expect(find.textContaining('it is booked twice'), findsOneWidget);
      await tester.tap(find.text('Discard'));
      await tester.pumpAndSettle();

      expect(find.text('10,50'), findsNothing);
      await tester.enterText(field('Amount'), '11');
      await save(tester);
      expect(sent.last['amount'], '11');
      expect(sent.last['idempotency_key'], isNot(sent.first['idempotency_key']));
    });

    testWidgets('belongs to the user who sent it', (tester) async {
      await sendWithoutAnswer(tester);
      auth.user = User(id: 'someone-else', email: 'else@example.com', uiLayout: 'dashboard', aiEnabled: false);
      await restart(tester);

      expect(find.textContaining('The server never answered'), findsNothing);
      expect(selected(tester, 'From'), 'savings');
    });

    testWidgets('a refusal ends it, a missing session does not', (tester) async {
      await sendWithoutAnswer(tester);
      recalculations.unreachable = const ForkApiException.neverSent(isWrite: true);
      await restart(tester);
      await save(tester);
      expect(find.textContaining("It won't be booked twice"), findsOneWidget);
      expect(find.textContaining('Nothing was saved'), findsNothing);
      recalculations.unreachable = null;
      await restart(tester, onCreate: () => _json({'error': 'unauthorized'}, 401));
      await save(tester);
      await restart(tester, onCreate: () => _json({'error': 'forbidden', 'message': 'No'}, 403));
      expect(find.textContaining('The server never answered'), findsOneWidget);

      await save(tester);
      expect(find.text('No'), findsOneWidget);
      await restart(tester);
      expect(find.textContaining('The server never answered'), findsNothing);
    });
  });

  testWidgets('a refusal says why and lets the user correct it', (tester) async {
    final answers = <_Respond>[
      () => _json({'error': 'forbidden', 'message': 'You do not have write access'}, 403),
      () => _json(transferDetailsJson(), 201),
    ];
    await openForm(tester, onCreate: () => answers[sent.length - 1]());
    await select(tester, 'To', 'savings');
    await tester.enterText(field('Amount'), '10');
    await save(tester);
    expect(find.text('You do not have write access'), findsOneWidget);
    expect(publisher.calls, isEmpty);

    await tester.enterText(field('Amount'), '11');
    await save(tester);
    expect(sent.last['amount'], '11');
  });

  testWidgets('a server without the endpoint gives a clear message', (tester) async {
    await openForm(tester, onCreate: () => _json({'status': 404, 'error': 'Not Found'}, 404));
    await select(tester, 'To', 'savings');
    await tester.enterText(field('Amount'), '10');
    await save(tester);

    expect(find.text("Your server can't do this yet. Update it first."), findsOneWidget);
  });

  testWidgets('hides the amounts when asked to', (tester) async {
    await openForm(tester, hidesAmounts: true);
    await select(tester, 'To', 'dollars');
    await tester.enterText(field('Amount'), '10');
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pump();

    expect(tester.widget<TextField>(field('Amount')).obscureText, isTrue);
    expect(find.textContaining(r'$11.62'), findsNothing);
  });

  testWidgets('needs two accounts', (tester) async {
    await openForm(tester, accountCount: 1);

    expect(find.text('You need at least two accounts for a transfer.'), findsOneWidget);
    expect(find.text('Save'), findsNothing);
  });
}
