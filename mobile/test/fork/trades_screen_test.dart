import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:sure_mobile/fork/account_trade.dart';
import 'package:sure_mobile/fork/account_valuation.dart';
import 'package:sure_mobile/fork/trade_form_screen.dart';
import 'package:sure_mobile/fork/trades_screen.dart';

import '../support/feedback.dart';
import '../support/taps.dart';
import 'support/account_entries_harness.dart';
import '../support/unsaved_edits.dart';

Map<String, dynamic> _trade(
  String id, {
  String qty = '2.0',
  String price = '100.0',
  String fee = '0.0',
  String amount = '200.0',
  String label = 'Buy',
  bool linked = false,
  Map<String, dynamic>? security = const {'id': 'sap', 'ticker': 'SAP', 'name': 'SAP SE'},
}) =>
    {
      'id': id,
      'date': '2026-11-02',
      'name': label,
      'amount': amount,
      'currency': 'EUR',
      'qty': qty,
      'price': price,
      'fee': fee,
      'price_currency': 'EUR',
      'investment_activity_label': label,
      'notes': null,
      'excluded': false,
      'linked': linked,
      'security': security,
    };

void main() {
  late List<Map<String, dynamic>> trades;
  late List<Map<String, dynamic>> securities;
  late bool canEdit;
  late Map<String, dynamic> found;
  late Respond onWrite;
  late AccountServer server;

  setUp(() {
    trades = [_trade('buy', qty: '0.123456789012345678', price: '1234.0123456789')];
    securities = [
      {'id': 'sap', 'ticker': 'SAP', 'name': 'SAP SE'},
    ];
    canEdit = true;
    found = {
      'provider_available': true,
      'securities': [
        {
          'id': 'SAP|XETR|yahoo_finance',
          'ticker': 'SAP',
          'name': 'SAP SE',
          'exchange_name': 'Xetra',
          'currency': 'EUR',
          'isin': null,
          'price_provider': 'yahoo_finance',
        },
      ],
    };
    onWrite = (request) => jsonResponse(_trade('buy'));
    server = AccountServer((request) {
      if (request.url.path == '/api/v1/security_search') return jsonResponse(found);
      if (request.method != 'GET') return onWrite(request);
      return jsonResponse({
        'account': {'id': 'acc', 'currency': 'EUR', 'can_edit': canEdit, 'can_add': canEdit},
        'securities': securities,
        'trades': trades,
        'pagination': {'total_pages': 1},
      });
    });
  });

  Future<void> open(WidgetTester tester, {bool hideAmounts = false}) => server.pump(
        tester,
        TradesScreen(
          account: testAccount(type: 'investment'),
          service: TradeService(client: server.client),
          recalculations: server.recalculations,
        ),
        hideAmounts: hideAmounts,
      );

  Future<void> tapAndSettle(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tapControl(tester, finder);
    await tester.pumpAndSettle();
  }

  Future<void> enter(WidgetTester tester, String label, String text) =>
      tester.enterText(find.widgetWithText(TextFormField, label), text);

  Future<void> openNew(WidgetTester tester, [String type = 'Buy']) async {
    await open(tester);
    await tapAndSettle(tester, find.byType(FloatingActionButton));
    if (type == 'Buy') return;
    await tapAndSettle(tester, find.text('Buy').last);
    await tapAndSettle(tester, find.text(type).last);
  }

  Future<void> search(WidgetTester tester, String query) async {
    await tapAndSettle(tester, find.text('Choose a security'));
    await tester.enterText(find.byType(TextField).last, query);
    await tester.pumpAndSettle();
    expect(server.requests.where((r) => r.url.path.endsWith('security_search')), isEmpty);
    await tapAndSettle(tester, find.byTooltip('Search'));
  }

  Map<String, dynamic> sentTrade(String method) =>
      server.bodyOf(server.sent(method).single)['trade'] as Map<String, dynamic>;

  testWidgets('lists trades with every decimal', (tester) async {
    trades = [...trades, _trade('interest', qty: '0.0', amount: '-7.25', label: 'Interest', security: null)];
    await open(tester);

    expect(find.text('Buy · SAP'), findsOneWidget);
    expect(find.textContaining('0,123456789012345678 × 1.234,0123456789\u00a0€'), findsOneWidget);
    expect(find.text('Interest'), findsOneWidget);
    expect(find.text('7,25\u00a0€'), findsOneWidget);
  });

  testWidgets('hides price and amount', (tester) async {
    await open(tester, hideAmounts: true);

    expect(find.textContaining('1.234'), findsNothing);
    expect(find.text('••••\u00a0€'), findsOneWidget);
  });

  testWidgets('a read-only account offers no changes', (tester) async {
    canEdit = false;
    await open(tester);
    expect(find.byType(FloatingActionButton), findsNothing);

    await tapAndSettle(tester, find.text('Buy · SAP'));
    expect(find.byType(TradeFormScreen), findsNothing);
  });

  testWidgets('buys a security found on request', (tester) async {
    await openNew(tester);
    await search(tester, 'sap');
    await tapAndSettle(tester, find.text('SAP SE'));
    await enter(tester, 'Quantity', '0,123456789012345678');
    await enter(tester, 'Price per share', '99,1234567891');
    await tapAndSettle(tester, find.text('Save'));

    expect(server.sent('POST').single.url.path, '/api/v1/trades');
    expect(sentTrade('POST'), {
      'account_id': 'acc',
      'type': 'buy',
      'date': isoDate(DateTime.now()),
      'currency': 'EUR',
      'ticker': 'SAP|XETR|yahoo_finance',
      'qty': '0.123456789012345678',
      'price': '99.1234567891',
      'fee': '0',
    });
    expect(find.text('Trade saved'), findsOneWidget);
    expect(find.byType(TradeFormScreen), findsNothing);
  });

  testWidgets('a missing security comes into view, even from the end of the form', (tester) async {
    await openNew(tester);
    await enter(tester, 'Quantity', '1');
    await enter(tester, 'Price per share', '2');
    tester.view.physicalSize = const Size(1080, 900);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Date'));
    await tester.pumpAndSettle();
    final appBarBottom = tester.getRect(find.byType(AppBar)).bottom;
    final problem = find.text('Choose a security').last;
    expect(tester.getRect(problem).top, lessThan(appBarBottom));

    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(tester.getRect(problem).top, greaterThan(appBarBottom));
    expect(server.sent('POST'), isEmpty);
  });

  testWidgets('takes a ticker nobody found', (tester) async {
    found = {'provider_available': false, 'securities': <Object>[]};
    await openNew(tester, 'Sell');
    await search(tester, 'PRIV');
    expect(find.textContaining('no price provider'), findsOneWidget);
    await tapAndSettle(tester, find.textContaining('Use “PRIV”'));
    await enter(tester, 'Quantity', '1');
    await enter(tester, 'Price per share', '2');
    await enter(tester, 'Transaction fee', '1,5');
    await tapAndSettle(tester, find.text('Save'));

    expect(sentTrade('POST'), containsPair('manual_ticker', 'PRIV'));
    expect(sentTrade('POST'), containsPair('type', 'sell'));
    expect(sentTrade('POST'), containsPair('fee', '1.5'));
    expect(sentTrade('POST'), isNot(contains('ticker')));
  });

  testWidgets('a dividend needs a security the account has held', (tester) async {
    await openNew(tester, 'Dividend');
    await enter(tester, 'Amount', '12,30');
    await tapAndSettle(tester, find.text('Save'));
    expect(server.sent('POST'), isEmpty);

    await tapAndSettle(tester, find.text('Choose a security').first);
    await tapAndSettle(tester, find.text('SAP · SAP SE').last);
    await tapAndSettle(tester, find.text('Save'));

    expect(sentTrade('POST'), {
      'account_id': 'acc',
      'type': 'dividend',
      'date': isoDate(DateTime.now()),
      'currency': 'EUR',
      'security_id': 'sap',
      'amount': '12.3',
    });
  });

  testWidgets('interest needs no security', (tester) async {
    await openNew(tester, 'Interest');
    await enter(tester, 'Amount', '3');
    await tapAndSettle(tester, find.text('Save'));

    expect(sentTrade('POST'), containsPair('type', 'interest'));
    expect(sentTrade('POST'), isNot(contains('security_id')));
  });

  testWidgets('names what is wrong and sends nothing', (tester) async {
    await openNew(tester);
    await enter(tester, 'Quantity', '0');
    await enter(tester, 'Price per share', '1,12345678901');
    await enter(tester, 'Transaction fee', '-1');
    await tapAndSettle(tester, find.text('Save'));

    expect(find.text('Choose a security'), findsNWidgets(2));
    expect(find.text('Enter a number greater than 0'), findsOneWidget);
    expect(find.text('At most 10 decimals'), findsOneWidget);
    expect(find.text('Enter a number of at least 0'), findsOneWidget);
    expect(server.sent('POST'), isEmpty);
  });

  testWidgets('an edit sends the four share fields together, and only what changed', (tester) async {
    await open(tester);
    await tapAndSettle(tester, find.text('Buy · SAP'));
    await enter(tester, 'Transaction fee', '1');
    await tapAndSettle(tester, find.text('Save'));

    expect(server.sent('PATCH').single.url.path, '/api/v1/accounts/acc/trades/buy');
    expect(sentTrade('PATCH'), {
      'nature': 'outflow',
      'qty': '0.123456789012345678',
      'price': '1234.0123456789',
      'fee': '1',
    });
  });

  testWidgets('an imported trade keeps its figures but takes notes', (tester) async {
    trades = [_trade('buy', linked: true, fee: '-1.0')];
    await open(tester);
    await tapAndSettle(tester, find.text('Buy · SAP'));

    expect(find.textContaining('was imported'), findsOneWidget);
    expect(tester.widget<TextFormField>(find.widgetWithText(TextFormField, 'Quantity')).enabled, isFalse);
    await enter(tester, 'Notes', 'Savings plan');
    await tapAndSettle(tester, find.byType(Switch));
    await tapAndSettle(tester, find.text('Save'));

    expect(sentTrade('PATCH'), {'notes': 'Savings plan', 'excluded': true});
  });

  testWidgets('an edited trade shows its new figures while the list loads', (tester) async {
    await open(tester);
    await tapAndSettle(tester, find.text('Buy · SAP'));
    await enter(tester, 'Quantity', '3');
    server.respond = (request) {
      if (request.method == 'GET') return Completer<http.Response>().future;
      return jsonResponse(_trade('buy', qty: '3.0', amount: '300.0'));
    };
    await tester.tap(find.text('Save'));
    for (var frame = 0; frame < 10; frame++) {
      await tester.pump(const Duration(milliseconds: 100));
    }

    expect(find.text('300,00\u00a0€'), findsOneWidget);

    // The load that never ends holds a timeout
    await tester.pump(const Duration(seconds: 31));
  });

  testWidgets('deletes after naming the trade, and only once', (tester) async {
    await open(tester);
    await tapAndSettle(tester, find.text('Buy · SAP'));
    await tapAndSettle(tester, find.text('Delete'));
    expect(find.textContaining('SAP SE'), findsWidgets);
    expect(find.textContaining('200,00\u00a0€'), findsWidgets);

    trades = [];
    final confirm = find.widgetWithText(TextButton, 'Delete').last;
    await tester.tap(confirm);
    await tester.tap(confirm, warnIfMissed: false);
    await tester.pumpAndSettle();

    expect(server.sent('DELETE').single.url.path, '/api/v1/trades/buy');
    expect(find.text('Trade deleted'), findsOneWidget);
    expect(find.text('No trades in this account yet'), findsOneWidget);
  });

  testWidgets('the button that was tapped shows that a deletion runs', (tester) async {
    final answer = Completer<http.Response>();
    onWrite = (_) => answer.future;
    await open(tester);
    await tapAndSettle(tester, find.text('Buy · SAP'));
    await tapAndSettle(tester, find.text('Delete'));
    await tester.tap(find.widgetWithText(TextButton, 'Delete').last);
    await pumpAnimations(tester);
    expect(spinnerIn<TextButton>('Delete'), findsOneWidget);
    expect(spinnerIn<FilledButton>('Save'), findsNothing);

    answer.complete(jsonResponse({'error': 'validation_failed', 'message': 'Locked'}, 422));
    await tester.pumpAndSettle();
    expect(find.text('Locked'), findsOneWidget);
    expect(spinnerIn<TextButton>('Delete'), findsNothing);
  });

  testWidgets('a trade deleted elsewhere leaves the list', (tester) async {
    onWrite = (_) => jsonResponse({'error': 'not_found', 'message': 'Trade not found'}, 404);
    await open(tester);
    await tapAndSettle(tester, find.text('Buy · SAP'));
    await enter(tester, 'Quantity', '3');
    trades = [];
    await tapAndSettle(tester, find.text('Save'));
    expect(find.text('This entry no longer exists'), findsOneWidget);

    await tapAndSettle(tester, find.byType(BackButton));
    await tapAndSettle(tester, find.text('Discard'));
    expect(find.text('No trades in this account yet'), findsOneWidget);
  });

  testWidgets('leaving a trade asks only when something was edited', (tester) async {
    final form = find.byType(TradeFormScreen);
    await openNew(tester);
    await expectNoQuestionBeforeLeaving(tester, form);
    await tapAndSettle(tester, find.byType(FloatingActionButton));
    await enter(tester, 'Quantity', '3');
    await tester.pump();
    await expectQuestionBeforeLeaving(tester, form);

    await tapAndSettle(tester, find.text('Buy · SAP'));
    await expectNoQuestionBeforeLeaving(tester, form);
    await tapAndSettle(tester, find.text('Buy · SAP'));
    await enter(tester, 'Quantity', '3');
    await tester.pump();
    await expectQuestionBeforeLeaving(tester, form);
    expect(server.sent('POST'), isEmpty);
  });
}
