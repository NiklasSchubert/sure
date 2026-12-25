import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sure_mobile/fork/bills_cache.dart';
import 'package:sure_mobile/fork/bills_screen.dart';
import 'package:sure_mobile/fork/bills_service.dart';
import 'package:sure_mobile/fork/busy.dart';
import 'package:sure_mobile/fork/recurring_form_fields.dart';
import 'package:sure_mobile/fork/sheet_body.dart';
import 'package:sure_mobile/fork/strings/bills_strings.dart';
import 'package:sure_mobile/l10n/app_localizations.dart';
import 'package:sure_mobile/providers/privacy_provider.dart';
import 'package:sure_mobile/theme/sure_theme.dart';

import '../support/bills_fixtures.dart';
import '../support/feedback.dart';
import '../support/refused_connection.dart';
import '../support/unsaved_edits.dart';

http.Response json(Object body, [int status = 200]) => http.Response(
      jsonEncode(body),
      status,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );

/// Answers from its fields, and records every change and candidate search.
class _Server {
  List<Map<String, dynamic>> bills;
  List<Map<String, dynamic>> suggestions;
  FutureOr<http.Response> Function(http.Request request)? onChange;
  FutureOr<http.Response> Function(String query)? onCandidates;
  http.Response Function()? onSuggestions;
  bool isOnline = true;
  int listStatus = 200;

  final List<http.Request> changes = [];
  final List<String> queries = [];

  _Server({this.bills = const [], this.suggestions = const [], this.onChange, this.onCandidates});

  http.Client get client => MockClient((request) async {
        if (request.method != 'GET') {
          changes.add(request);
          return await onChange?.call(request) ?? json({'error': 'unexpected'}, 500);
        }
        if (!isOnline) throw http.ClientException('offline');

        final paging = {'page': 1, 'total_pages': 1};
        switch (request.url.pathSegments.last) {
          case 'payment_candidates':
            final query = request.url.queryParameters['q'] ?? '';
            queries.add(query);
            return await onCandidates?.call(query) ?? json({'ranked': [], 'others': []});
          case 'recurring_suggestions':
            return onSuggestions?.call() ??
                json({'recurring_suggestions': suggestions, 'pagination': paging});
          default:
            if (listStatus != 200) return json({'error': 'bad_gateway'}, listStatus);
            return json({'recurring_occurrences': bills, 'pagination': paging});
        }
      });

  List<String> get sent => [
        for (final change in changes)
          '${change.method} ${change.url.path.replaceFirst('/api/v1/', '')}',
      ];
}

void main() {
  late Object refused;
  setUpAll(() async => refused = await refusedConnection());

  const strings = BillsStrings(Locale('en'));
  late List<String> published;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    published = [];
  });

  Future<void> pumpScreen(WidgetTester tester, _Server server, {bool hideAmounts = false}) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ChangeNotifierProvider<PrivacyProvider>(
        create: (_) => PrivacyProvider(initialHidden: hideAmounts),
        child: MaterialApp(
          theme: SureTheme.light,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: BillsScreen(
            service: BillsService(client: server.client),
            accessTokenLoader: () async => 'token',
            clock: () => DateTime(2026, 6, 15),
            publishLinkedPayment: (token) async => published.add(token),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, String text) async {
    await tester.tap(find.text(text).hitTestable().last);
    await tester.pumpAndSettle();
  }

  final openBill = billJson('b1', payments: []);
  final suggestedPayment = paymentJson(
    'p1',
    suggested: true,
    confidence: 0.7,
    transaction: transactionJson('t1', cents: 8250),
    cents: 8250,
    reasons: ['merchant', 'amount', 'date'],
  );
  final paidBill = billJson(
    'b1',
    state: 'paid',
    paid: 8000,
    payments: [paymentJson('p1', transaction: transactionJson('t1'))],
  );

  group('the sheet', () {
    testWidgets('lists the payments, naming only what the user may see', (tester) async {
      final server = _Server(bills: [
        billJson('b1', state: 'partial', paid: 4000, payments: [
          paymentJson('p1', cents: 1000, transaction: transactionJson('t1', cents: 1000)),
          paymentJson('p2', cents: 1001),
          paymentJson('p3', cents: 1002, linked: true),
          paymentJson(
            'p4',
            cents: 1003,
            transaction: transactionJson('t4', name: 'Abroad', cents: 1234, currency: 'KWD', centsPerUnit: 1000),
          ),
        ]),
      ]);
      await pumpScreen(tester, server);
      await tap(tester, 'Electricity');

      expect(find.text('Power Company'), findsOneWidget);
      expect(find.text(strings.manualPayment), findsOneWidget);
      expect(find.text(strings.hiddenTransaction), findsOneWidget);
      expect(find.text('Abroad'), findsOneWidget);
      for (final amount in ['€10.00', '€10.01', '€10.02', '€10.03']) {
        expect(find.text(amount), findsOneWidget, reason: amount);
      }
      expect(find.textContaining('1.234'), findsOneWidget);
      expect(find.text(strings.unlink), findsNWidgets(3));
      expect(find.text('Delete'), findsOneWidget);
    });

    testWidgets('of a read-only bill offers no change to its payments', (tester) async {
      final server = _Server(bills: [
        billJson('b1', canChange: false, payments: [suggestedPayment, paymentJson('p2')]),
      ]);
      await pumpScreen(tester, server);
      expect(find.text(strings.needsReview), findsNothing);
      await tap(tester, 'Electricity');

      expect(find.text(strings.manualPayment), findsOneWidget);
      for (final action in [strings.linkPayment, strings.notThisOne, strings.linkTransaction, 'Delete']) {
        expect(find.text(action), findsNothing, reason: action);
      }
    });

    testWidgets('offers no payments when the server does not know them', (tester) async {
      final server = _Server(bills: [billJson('b1')])
        ..onSuggestions = () => json({'status': 404, 'error': 'Not Found'}, 404);
      await pumpScreen(tester, server);
      expect(find.byType(SnackBar), findsNothing);
      await tap(tester, 'Electricity');

      expect(find.text(strings.markPaid), findsOneWidget);
      expect(find.text(strings.linkTransaction), findsNothing);
      expect(find.text(strings.recordPayment), findsNothing);
    });
  });

  group('linking a transaction', () {
    testWidgets('offers the likely ones first, links the picked one and publishes it', (tester) async {
      final server = _Server(
        bills: [openBill],
        onChange: (_) => json({...paidBill, 'recorded_payment_id': 'p1'}, 201),
        onCandidates: (_) => json({
          'ranked': [
            transactionJson('t1', cents: 8250, reasons: ['merchant', 'amount', 'date']),
          ],
          'others': [
            transactionJson('t2', name: 'Used', remaining: 0),
            transactionJson('t3', name: 'Shared', remaining: 500),
          ],
        }),
      );
      await pumpScreen(tester, server);
      await tap(tester, 'Electricity');
      await tap(tester, strings.linkTransaction);

      expect(server.queries, ['']);
      final top = tester.getTopLeft(find.text('Power Company')).dy;
      expect(top, lessThan(tester.getTopLeft(find.text(strings.nearbyTransactions)).dy));
      expect(find.textContaining('Same merchant · €2.50 off · 2 days before due'), findsOneWidget);
      expect(find.textContaining('€5.00 left'), findsOneWidget);

      await tap(tester, 'Used');
      expect(server.changes, isEmpty);

      await tap(tester, 'Power Company');
      expect(server.sent, ['POST recurring_occurrences/b1/payments']);
      expect(jsonDecode(server.changes.single.body), {'transaction_id': 't1'});
      expect(find.text(strings.paymentLinked), findsOneWidget);
      expect(find.text(strings.paidThisMonth), findsOneWidget);
      expect(published, ['token']);
    });

    testWidgets('searches after a pause and ignores the answer to an older search', (tester) async {
      final older = Completer<http.Response>();
      final server = _Server(
        bills: [openBill],
        onCandidates: (query) async => switch (query) {
          'pow' => await older.future,
          'power' => json({'ranked': [], 'others': [transactionJson('t9', name: 'Newest')]}),
          _ => json({'ranked': [], 'others': []}),
        },
      );
      await pumpScreen(tester, server);
      await tap(tester, 'Electricity');
      await tap(tester, strings.linkTransaction);
      expect(find.text(strings.noCandidates), findsOneWidget);

      await tester.enterText(find.byType(TextField), 'po');
      await tester.enterText(find.byType(TextField), 'pow');
      await tester.pump(const Duration(milliseconds: 400));
      await tester.enterText(find.byType(TextField), ' power ');
      await tester.pump();
      // Neither the text nor the answer of the older search is shown meanwhile
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      final height = tester.getSize(find.byType(SheetBody)).height;
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      expect(tester.getSize(find.byType(SheetBody)).height, height);
      expect(server.queries, ['', 'pow', 'power']);
      expect(find.text('Newest'), findsOneWidget);

      older.complete(json({'ranked': [], 'others': [transactionJson('t8', name: 'Outdated')]}));
      await tester.pumpAndSettle();
      expect(find.text('Newest'), findsOneWidget);
      expect(find.text('Outdated'), findsNothing);
    });

    testWidgets('a failed or empty search says so and can be tried again', (tester) async {
      var answer = json({'error': 'internal'}, 500);
      final server = _Server(bills: [openBill], onCandidates: (_) => answer);
      await pumpScreen(tester, server);
      await tap(tester, 'Electricity');
      await tap(tester, strings.linkTransaction);
      expect(find.text(strings.candidatesFailed), findsOneWidget);

      answer = json({'status': 404, 'error': 'Not Found'}, 404);
      await tap(tester, 'Try Again');
      expect(find.text(strings.actionUnsupported), findsOneWidget);

      answer = json({'ranked': [], 'others': []});
      await tester.enterText(find.byType(TextField), 'xyz');
      await tester.pumpAndSettle(const Duration(milliseconds: 400));
      expect(find.text(strings.noSearchResults('xyz')), findsOneWidget);

      await tester.enterText(find.byType(TextField), 'xy');
      await tester.pump();
      expect(find.textContaining('Nothing matching'), findsNothing);
      await tester.pumpAndSettle(const Duration(milliseconds: 400));
      expect(find.text(strings.noSearchResults('xy')), findsOneWidget);
    });

    testWidgets('a refusal is told in the app\'s words and the list is reloaded', (tester) async {
      final server = _Server(
        bills: [openBill],
        onCandidates: (_) => json({'ranked': [transactionJson('t1')], 'others': []}),
      );
      server.onChange = (_) {
        server.bills = [paidBill];
        return json({'error': 'already_allocated', 'message': 'From the server'}, 422);
      };
      await pumpScreen(tester, server);
      await tap(tester, 'Electricity');
      await tap(tester, strings.linkTransaction);
      await tap(tester, 'Power Company');

      expect(find.text('That transaction is already applied to this bill'), findsOneWidget);
      expect(find.text(strings.paidThisMonth), findsOneWidget);
      expect(published, isEmpty);
    });
  });

  group('recording a payment', () {
    testWidgets('takes an amount above 0 and the day it was paid', (tester) async {
      final server = _Server(
        bills: [openBill],
        onChange: (_) => json(
          billJson('b1', state: 'partial', paid: 1250, payments: [paymentJson('p1', cents: 1250)]),
          201,
        ),
      );
      await pumpScreen(tester, server);
      await tap(tester, 'Electricity');
      await tap(tester, strings.recordPayment);
      expect(find.widgetWithText(TextField, '80.00'), findsOneWidget);

      for (final invalid in ['', '0', '-5', 'abc']) {
        await tester.enterText(find.byType(TextField), invalid);
        await tester.tap(find.widgetWithText(FilledButton, strings.recordPayment));
        await tester.pumpAndSettle();
        expect(find.text(strings.amountNotAboveZero), findsOneWidget, reason: invalid);
      }
      expect(server.changes, isEmpty);

      await tester.enterText(find.byType(TextField), '12,5');
      await tester.tap(find.byType(RecurringTapField));
      await tester.pumpAndSettle();
      await tap(tester, '10');
      await tap(tester, 'OK');
      await tester.tap(find.widgetWithText(FilledButton, strings.recordPayment));
      await tester.pumpAndSettle();

      expect(jsonDecode(server.changes.single.body), {'amount': '12.5', 'paid_on': '2026-06-10'});
      expect(find.text(strings.paymentRecorded), findsOneWidget);
      expect(find.textContaining('€12.50 of €80.00 paid'), findsOneWidget);
      expect(published, isEmpty);
    });

    testWidgets('leaving asks only when something was edited', (tester) async {
      final server = _Server(bills: [openBill]);
      final sheet = find.widgetWithText(FilledButton, strings.recordPayment);
      await pumpScreen(tester, server);
      Future<void> openSheet() async {
        await tap(tester, 'Electricity');
        await tap(tester, strings.recordPayment);
      }

      await openSheet();
      await expectNoQuestionBeforeLeaving(tester, sheet, leave: tapBesideSheet);

      await openSheet();
      await tester.enterText(find.byType(TextField), '12');
      await tester.pump();
      await expectQuestionBeforeLeaving(tester, sheet, leave: tapBesideSheet);
      expect(server.changes, isEmpty);
    });

    for (final (currency, centsPerUnit, cents, prefilled, sent) in [
      ('HUF', 1, 8000, '8,000', '8000'),
      ('JPY', 1, 500, '500', '500'),
      ('KWD', 1000, 1234, '1.234', '1.234'),
    ]) {
      testWidgets('fills in $currency by the factor of the server', (tester) async {
        final bill = billJson('b1', currency: currency, centsPerUnit: centsPerUnit, expected: cents, payments: []);
        final server = _Server(bills: [bill], onChange: (_) => json(bill, 201));
        await pumpScreen(tester, server);
        await tap(tester, 'Electricity');
        await tap(tester, strings.recordPayment);

        expect(find.widgetWithText(TextField, prefilled), findsOneWidget);
        await tester.tap(find.widgetWithText(FilledButton, strings.recordPayment));
        await tester.pumpAndSettle();
        expect(jsonDecode(server.changes.single.body), {'amount': sent, 'paid_on': '2026-06-15'});
      });
    }
  });

  group('unlinking', () {
    testWidgets('asks first and reopens the bill', (tester) async {
      final server = _Server(bills: [paidBill], onChange: (_) => json(openBill));
      await pumpScreen(tester, server);

      await tap(tester, 'Electricity');
      await tap(tester, strings.unlink);
      expect(find.text(strings.unlinkQuestion), findsOneWidget);
      await tap(tester, 'Cancel');
      expect(server.changes, isEmpty);

      await tap(tester, 'Electricity');
      await tap(tester, strings.unlink);
      await tap(tester, strings.unlink);
      expect(server.sent, ['DELETE recurring_payments/p1']);
      expect(find.text(strings.paymentUnlinked), findsOneWidget);
      expect(find.text(strings.thisMonth), findsOneWidget);
    });

    testWidgets('from a bill marked paid leaves it closed and offers to reopen it', (tester) async {
      final manual = paymentJson('p1');
      final server = _Server(
        bills: [billJson('b1', state: 'paid', paid: 8000, payments: [manual])],
        onChange: (request) =>
            json(request.method == 'DELETE' ? billJson('b1', state: 'paid', payments: []) : openBill),
      );
      await pumpScreen(tester, server);

      await tap(tester, 'Electricity');
      await tap(tester, 'Delete');
      expect(find.text(strings.deletePaymentQuestion), findsOneWidget);
      await tap(tester, 'Delete');
      expect(find.text(strings.staysPaid(strings.paymentDeleted)), findsOneWidget);

      await tap(tester, strings.reopen);
      expect(server.sent, ['DELETE recurring_payments/p1', 'POST recurring_occurrences/b1/reopen']);
      expect(find.text(strings.thisMonth), findsOneWidget);
    });

    testWidgets('from a skipped bill does not call it paid', (tester) async {
      Map<String, dynamic> skipped(List<Map<String, dynamic>> payments) =>
          billJson('b1', state: 'skipped', payments: payments);
      final server = _Server(
        bills: [
          skipped([paymentJson('p2', transaction: transactionJson('t2')), suggestedPayment]),
        ],
        onChange: (_) => json(skipped([])),
      );
      await pumpScreen(tester, server);
      await tap(tester, strings.skippedBills(1));

      await tap(tester, 'Electricity');
      expect(find.text(strings.linkPayment), findsNothing);
      expect(find.text(strings.notThisOne), findsNothing);
      await tap(tester, strings.unlink);
      await tap(tester, strings.unlink);
      expect(find.text(strings.staysSkipped(strings.paymentUnlinked)), findsOneWidget);
    });

    testWidgets('is at hand after reopening a bill that is still paid', (tester) async {
      final manual = paymentJson('p1');
      final server = _Server(
        bills: [billJson('b1', state: 'paid', paid: 8000, payments: [manual])],
        onChange: (request) =>
            json(request.method == 'DELETE' ? openBill : billJson('b1', paid: 8000, payments: [manual])),
      );
      await pumpScreen(tester, server);

      await tap(tester, 'Electricity');
      await tap(tester, strings.reopen);
      expect(find.text(strings.reopenedStillPaid), findsOneWidget);

      await tap(tester, strings.payments);
      await tap(tester, 'Delete');
      await tap(tester, 'Delete');
      expect(server.sent.last, 'DELETE recurring_payments/p1');
      expect(find.text(strings.paymentDeleted), findsOneWidget);
      expect(find.text(strings.nothingLeft), findsNothing);
    });
  });

  group('suggested matches', () {
    testWidgets('ask about the most certain first, not about skipped bills', (tester) async {
      Map<String, dynamic> suggested(String id, double confidence) => paymentJson(
            id,
            suggested: true,
            confidence: confidence,
            transaction: transactionJson('t$id', name: 'Charge $id'),
          );
      final server = _Server(bills: [
        billJson('b1', name: 'Unsure', payments: [suggested('1', 0.6)]),
        billJson('b2', name: 'Sure', due: '2026-06-20', payments: [suggested('2', 0.8)]),
        billJson('b3', name: 'Skipped', state: 'skipped', payments: [suggested('3', 0.9)]),
      ]);
      await pumpScreen(tester, server);

      final sure = tester.getTopLeft(find.text(strings.isPaymentFor('Sure'))).dy;
      final unsure = tester.getTopLeft(find.text(strings.isPaymentFor('Unsure'))).dy;
      expect(sure, lessThan(unsure));
      expect(find.text(strings.isPaymentFor('Skipped')), findsNothing);
    });

    testWidgets('confirming pays the bill and publishes it, even when tapped twice', (tester) async {
      final answer = Completer<http.Response>();
      final server = _Server(
        bills: [billJson('b1', payments: [suggestedPayment])],
        onChange: (_) => answer.future,
      );
      await pumpScreen(tester, server);
      expect(find.textContaining('€82.50 · Jun 14, 2026 · Checking · Same merchant · €2.50 off'), findsOneWidget);

      await tester.tap(find.text(strings.linkPayment));
      await tester.tap(find.text(strings.linkPayment));
      await tester.pump();
      answer.complete(json(paidBill));
      await tester.pumpAndSettle();

      expect(server.sent, ['POST recurring_payments/p1/confirm']);
      expect(find.text(strings.needsReview), findsNothing);
      expect(find.text(strings.paidThisMonth), findsOneWidget);
      expect(published, ['token']);
    });

    testWidgets('rejecting removes the question', (tester) async {
      final server = _Server(
        bills: [billJson('b1', payments: [suggestedPayment])],
        onChange: (_) => json(openBill),
      );
      await pumpScreen(tester, server);

      await tap(tester, strings.notThisOne);

      expect(server.sent, ['POST recurring_payments/p1/reject']);
      expect(find.text(strings.needsReview), findsNothing);
      expect(find.text(strings.matchRejected), findsOneWidget);
      expect(published, isEmpty);
    });
  });

  group('suggested bills', () {
    testWidgets('adding one shows its due dates and publishes the payments it had', (tester) async {
      final server = _Server(bills: [openBill], suggestions: [suggestionJson('s1')]);
      server.onChange = (_) {
        server
          ..suggestions = []
          ..bills = [openBill, billJson('b2', name: 'Gym', payments: [])];
        return json(suggestionJson('s1'));
      };
      await pumpScreen(tester, server);
      expect(find.text('Gym'), findsNothing);

      await tap(tester, strings.possibleBills(1));
      expect(find.text('€30.00 · Monthly on the 1st · seen 3 times · next Jul 1, 2026'), findsOneWidget);
      await tap(tester, strings.addBill);

      expect(server.sent, ['POST recurring_suggestions/s1/confirm']);
      expect(find.text(strings.possibleBills(1)), findsNothing);
      expect(find.widgetWithText(ListTile, 'Gym'), findsOneWidget);
      expect(find.text(strings.billAdded), findsOneWidget);
      expect(published, ['token']);
    });

    testWidgets('dismissing asks first', (tester) async {
      final server = _Server(suggestions: [suggestionJson('s1')]);
      server.onChange = (_) {
        server.suggestions = [];
        return json(suggestionJson('s1'));
      };
      await pumpScreen(tester, server);
      expect(find.text(strings.noBills), findsNothing);

      await tap(tester, strings.notABill);
      await tap(tester, 'Cancel');
      expect(server.changes, isEmpty);

      await tap(tester, strings.notABill);
      await tap(tester, strings.notABill);
      expect(server.sent, ['POST recurring_suggestions/s1/dismiss']);
      expect(find.text(strings.suggestionDismissed), findsOneWidget);
      expect(find.text(strings.noBills), findsOneWidget);
      expect(published, isEmpty);
    });

    testWidgets('income is asked about apart and in its own words', (tester) async {
      final server = _Server(
        suggestions: [suggestionJson('s1', name: 'Salary', cents: -250000, billType: 'income')],
        onChange: (_) => json(suggestionJson('s1')),
      );
      await pumpScreen(tester, server);

      expect(find.text(strings.possibleIncome(1)), findsOneWidget);
      expect(find.textContaining('€2,500.00'), findsOneWidget);
      expect(find.text(strings.notIncome), findsOneWidget);
      await tap(tester, strings.addIncome);
      expect(find.text(strings.incomeAdded), findsOneWidget);
    });

    testWidgets('of a read-only account cannot be decided', (tester) async {
      final server = _Server(suggestions: [suggestionJson('s1', canChange: false)]);
      await pumpScreen(tester, server);

      final button = tester.widget<TextButton>(find.widgetWithText(TextButton, strings.addBill));
      expect(button.onPressed, isNull);
      expect(find.textContaining(strings.readOnly), findsOneWidget);
    });

    testWidgets('scale by the factor of the server', (tester) async {
      final server = _Server(suggestions: [
        suggestionJson('s1', name: 'A', currency: 'HUF', centsPerUnit: 1, cents: 8000),
        suggestionJson('s2', name: 'B', currency: 'JPY', centsPerUnit: 1, cents: 500),
        suggestionJson('s3', name: 'C', currency: 'KWD', centsPerUnit: 1000, cents: 1234),
      ]);
      await pumpScreen(tester, server);

      for (final amount in ['8,000 ·', '¥500 ·', '1.234 ·']) {
        expect(find.textContaining(amount), findsOneWidget, reason: amount);
      }
    });

    testWidgets('that cannot be loaded leave the bills usable', (tester) async {
      final server = _Server(bills: [openBill])..onSuggestions = () => json({'error': 'internal'}, 500);
      await pumpScreen(tester, server);

      expect(find.text('Electricity'), findsOneWidget);
      expect(find.text(strings.suggestionsFailed), findsOneWidget);
    });
  });

  testWidgets('while the server is off, a change and its undo can be tried again', (tester) async {
    var isOff = true;
    final server = _Server(bills: [openBill]);
    server.onChange = (request) {
      if (isOff) throw refused;
      final isSkip = request.url.path.endsWith('skip');
      return json(isSkip ? billJson('b1', state: 'skipped', payments: []) : openBill);
    };
    await pumpScreen(tester, server);
    await tap(tester, 'Electricity');
    await tap(tester, strings.skip);
    expect(find.text(strings.neverSent), findsOneWidget);

    isOff = false;
    await tap(tester, 'Electricity');
    await tap(tester, strings.skip);
    isOff = true;
    await tap(tester, 'Undo');
    expect(find.text(strings.neverSent), findsOneWidget);

    isOff = false;
    await tap(tester, 'Undo');
    expect(find.text(strings.reopened), findsOneWidget);
  });

  group('a lost answer', () {
    Future<_Server> confirmWithoutAnswer(WidgetTester tester, {required bool canReload}) async {
      final server = _Server(bills: [billJson('b1', payments: [suggestedPayment])]);
      server.onChange = (_) {
        server
          ..bills = [paidBill]
          ..isOnline = canReload;
        throw http.ClientException('connection lost');
      };
      await pumpScreen(tester, server);
      await tap(tester, strings.linkPayment);
      return server;
    }

    testWidgets('reloads the list and publishes, as the payment may be linked', (tester) async {
      final server = await confirmWithoutAnswer(tester, canReload: true);

      expect(server.sent, hasLength(1));
      expect(find.text(strings.answerLost), findsOneWidget);
      expect(find.text(strings.needsReview), findsNothing);
      expect(find.text(strings.paidThisMonth), findsOneWidget);
      expect(published, ['token']);
    });

    testWidgets('allows no change on the old list when it cannot be reloaded', (tester) async {
      await confirmWithoutAnswer(tester, canReload: false);

      expect(find.text(strings.offline), findsOneWidget);
      expect(find.text(strings.outcomeUnknown), findsOneWidget);
      final button = tester.widget<TextButton>(find.widgetWithText(TextButton, strings.linkPayment));
      expect(button.onPressed, isNull);
    });

    testWidgets('blocks changes until a load succeeds, also on a reopened screen', (tester) async {
      final server = _Server(bills: [openBill]);
      server.onChange = (_) {
        server.listStatus = 502;
        throw http.ClientException('connection lost');
      };
      Future<void> pull() async {
        await tester.fling(find.byType(CustomScrollView), const Offset(0, 400), 1000);
        await tester.pumpAndSettle();
      }

      Future<void> expectChangesEnabled(bool isEnabled) async {
        await tap(tester, 'Electricity');
        final record = tester.widget<TextButton>(find.widgetWithText(TextButton, strings.recordPayment));
        expect(record.onPressed, isEnabled ? isNotNull : isNull);
        await tester.tapAt(const Offset(10, 10));
        await tester.pumpAndSettle();
      }

      await pumpScreen(tester, server);
      await tap(tester, 'Electricity');
      await tap(tester, strings.recordPayment);
      await tester.tap(find.widgetWithText(FilledButton, strings.recordPayment));
      await tester.pumpAndSettle();
      expect(find.text(strings.outcomeUnknown), findsOneWidget);
      expect(find.text(strings.outdated), findsOneWidget);
      await expectChangesEnabled(false);

      await pull();
      expect(find.text(strings.loadFailed), findsOneWidget);
      await expectChangesEnabled(false);

      await tester.pumpWidget(const SizedBox());
      await pumpScreen(tester, server);
      expect(find.text(strings.outdated), findsOneWidget);
      await expectChangesEnabled(false);
      expect(server.changes, hasLength(1));

      server.listStatus = 200;
      await pull();
      expect(find.text(strings.outdated), findsNothing);
      await expectChangesEnabled(true);
    });

    testWidgets('a successful undo ends the block', (tester) async {
      final server = _Server(bills: [openBill]);
      var isUndoLost = true;
      server.onChange = (request) {
        if (request.url.path.endsWith('skip')) return json(billJson('b1', state: 'skipped', payments: []));
        if (!isUndoLost) return json(openBill);
        throw http.ClientException('connection lost');
      };
      await pumpScreen(tester, server);
      await tap(tester, 'Electricity');
      await tap(tester, strings.skip);

      server.listStatus = 502;
      await tap(tester, 'Undo');
      expect(find.text(strings.outdated), findsOneWidget);

      isUndoLost = false;
      server.listStatus = 200;
      await tap(tester, 'Undo');
      expect(find.text(strings.reopened), findsOneWidget);
      expect(find.text(strings.outdated), findsNothing);
    });

    testWidgets('about a suggestion is not settled by a reload without suggestions', (tester) async {
      final server = _Server(suggestions: [suggestionJson('s1')]);
      server.onChange = (_) {
        server.onSuggestions = () => json({'error': 'internal'}, 500);
        throw http.ClientException('connection lost');
      };
      await pumpScreen(tester, server);

      await tap(tester, strings.addBill);

      expect(find.text(strings.outcomeUnknown), findsOneWidget);
      expect(find.text(strings.answerLost), findsNothing);
    });
  });

  group('while a change is on its way', () {
    for (final button in [strings.linkPayment, strings.notThisOne, strings.addBill]) {
      testWidgets('the button "$button" shows it, and its failure', (tester) async {
        final answer = Completer<http.Response>();
        final server = _Server(
          bills: [
            billJson('b1', payments: [suggestedPayment]),
          ],
          suggestions: [suggestionJson('s1')],
          onChange: (_) => answer.future,
        );
        await pumpScreen(tester, server);
        final possibleBills = find.text(strings.possibleBills(1));
        await tester.tap(possibleBills);
        await tester.pumpAndSettle();
        expect(find.byType(BusySpinner), findsNothing);

        await tester.tap(find.text(button));
        await tester.pump();
        await tester.tap(find.text(button));
        await tester.pump();
        expect(spinnerIn<TextButton>(button), findsOneWidget);
        expect(find.byType(BusySpinner), findsOneWidget);
        expect(find.byType(LinearProgressIndicator), findsOneWidget);
        expect(server.changes, hasLength(1));

        answer.complete(json({'error': 'forbidden'}, 403));
        await tester.pumpAndSettle();
        expect(find.text(strings.actionFailed), findsOneWidget);
        expect(find.byType(BusySpinner), findsNothing);
        expect(find.byType(LinearProgressIndicator), findsNothing);
        expect(find.text(button), findsOneWidget);
      });
    }

    for (final (action, button, field, typed) in [
      (strings.recordPayment, strings.recordPayment, 'Amount (EUR)', '12.5'),
      (strings.changeAmount, 'Save', 'Amount (EUR)', '99'),
    ]) {
      testWidgets('the sheet "$action" keeps what was typed when it fails', (tester) async {
        var answer = Completer<http.Response>();
        final server = _Server(bills: [openBill], onChange: (_) => answer.future);
        await pumpScreen(tester, server);
        await tap(tester, 'Electricity');
        await tap(tester, action);
        final input = find.widgetWithText(TextField, field);
        await tester.enterText(input, typed);
        final save = find.widgetWithText(FilledButton, button);
        await tester.tap(save);
        await tester.pump();
        await tester.tap(save);
        await tester.tapAt(const Offset(5, 5));
        await pumpAnimations(tester);
        expect(spinnerIn<FilledButton>(button), findsOneWidget);
        expect(tester.widget<TextField>(input).enabled, isFalse);
        expect(server.changes, hasLength(1));

        answer.complete(json({'error': 'validation_failed', 'message': 'Refused'}, 422));
        await tester.pumpAndSettle();
        expect(find.text('Refused'), findsOneWidget);
        expect(find.byType(SnackBar), findsNothing);
        expect(find.descendant(of: input, matching: find.text(typed)), findsOneWidget);

        answer = Completer()..complete(json(openBill));
        await tester.tap(save);
        await tester.pumpAndSettle();
        expect(server.changes, hasLength(2));
        expect(input, findsNothing);
        expect(find.byType(SnackBar), findsOneWidget);
      });

      testWidgets('the sheet "$action" stays open while the server is off', (tester) async {
        var isOff = true;
        final server = _Server(bills: [openBill]);
        server.onChange = (_) => isOff ? throw refused : json(openBill);
        await pumpScreen(tester, server);
        await tap(tester, 'Electricity');
        await tap(tester, action);
        final input = find.widgetWithText(TextField, field);
        await tester.enterText(input, typed);
        await tester.tap(find.widgetWithText(FilledButton, button));
        await tester.pumpAndSettle();
        expect(find.text(strings.neverSent), findsOneWidget);
        expect(find.byType(SnackBar), findsNothing);
        expect(find.descendant(of: input, matching: find.text(typed)), findsOneWidget);

        isOff = false;
        await tester.tap(find.widgetWithText(FilledButton, button));
        await tester.pumpAndSettle();
        expect(server.changes, hasLength(2));
        expect(input, findsNothing);
        expect(find.text(strings.offline), findsNothing);
      });

      testWidgets('the sheet "$action" closes when the outcome is unknown', (tester) async {
        final server = _Server(bills: [openBill], onChange: (_) => json({}, 502));
        await pumpScreen(tester, server);
        await tap(tester, 'Electricity');
        await tap(tester, action);
        await tester.enterText(find.widgetWithText(TextField, field), typed);
        await tester.tap(find.widgetWithText(FilledButton, button));
        await tester.pumpAndSettle();
        expect(find.widgetWithText(TextField, field), findsNothing);
        expect(find.text(strings.answerLost), findsOneWidget);
      });
    }

    testWidgets('the page shows an action of the sheet, and its undo', (tester) async {
      var answer = Completer<http.Response>();
      final server = _Server(bills: [openBill], onChange: (_) => answer.future);
      await pumpScreen(tester, server);
      await tap(tester, 'Electricity');
      expect(find.byType(LinearProgressIndicator), findsNothing);
      await tester.tap(find.text(strings.markPaid));
      await pumpAnimations(tester);
      expect(find.byType(LinearProgressIndicator), findsOneWidget);

      answer.complete(json({...paidBill, 'recorded_payment_id': 'p1'}));
      await tester.pumpAndSettle();
      expect(find.byType(LinearProgressIndicator), findsNothing);

      answer = Completer();
      await tester.tap(find.text('Undo'));
      await pumpAnimations(tester);
      expect(find.byType(LinearProgressIndicator), findsOneWidget);
      answer.complete(json(openBill));
      await tester.pumpAndSettle();
      expect(find.text(strings.reopened), findsOneWidget);
    });

    for (final (answer, message) in [
      (json({'error': 'forbidden', 'message': 'Not allowed'}, 403), 'Not allowed'),
      (json({'error': 'bad_gateway'}, 502), strings.outcomeUnknown),
    ]) {
      testWidgets('the user can leave and is told "$message"', (tester) async {
        final pending = Completer<http.Response>();
        final server = _Server(bills: [openBill], onChange: (_) => pending.future);
        await pumpScreen(tester, server);
        await tap(tester, 'Electricity');
        await tester.tap(find.text(strings.markPaid));
        await pumpAnimations(tester);

        await leaveScreen(tester);
        pending.complete(answer);
        await tester.pumpAndSettle();
        expect(find.text(message), findsOneWidget);
      });
    }
  });

  testWidgets('leaving during a change still caches and publishes it', (tester) async {
    final answer = Completer<http.Response>();
    final server = _Server(
      bills: [billJson('b1', payments: [suggestedPayment])],
      onChange: (_) => answer.future,
    );
    await pumpScreen(tester, server);
    await tester.tap(find.text(strings.linkPayment));
    await tester.pump();

    await tester.pumpWidget(const SizedBox());
    answer.complete(json(paidBill));
    await tester.pumpAndSettle();

    expect(published, ['token']);
    expect((await BillsCache().load())?.single['state'], 'paid');
  });

  testWidgets('hides the amounts of payments, matches, suggestions and candidates', (tester) async {
    final server = _Server(
      bills: [billJson('b1', payments: [suggestedPayment, paymentJson('p2', cents: 100)])],
      suggestions: [suggestionJson('s1')],
      onCandidates: (_) => json({
        'ranked': [transactionJson('t1', cents: 8250, reasons: ['amount'], remaining: 100)],
        'others': [],
      }),
    );
    await pumpScreen(tester, server, hideAmounts: true);
    final amounts = find.textContaining(RegExp(r'€\d'));

    await tap(tester, strings.possibleBills(1));
    expect(amounts, findsNothing);
    await tap(tester, 'Electricity');
    expect(amounts, findsNothing);
    await tap(tester, strings.linkTransaction);
    expect(find.textContaining('€••••'), findsWidgets);
    expect(amounts, findsNothing);
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();

    await tap(tester, 'Electricity');
    await tap(tester, strings.recordPayment);
    expect(tester.widget<TextField>(find.byType(TextField)).controller?.text, isEmpty);
  });

  test('German speaks of payments in the words of the web', () {
    const german = BillsStrings(Locale('de'));

    expect(german.seenTimes(1), 'einmal gesehen');
    expect(german.seenTimes(3), '3-mal gesehen');
    expect(german.daysBeforeDue(1), '1 Tag vor Fälligkeit');
    expect(german.daysAfterDue(2), '2 Tage nach Fälligkeit');
    expect(german.paymentRefusal('entry_exhausted'), contains('schon anderen fälligen Zahlungen'));
    expect(german.paymentRefusal('forbidden'), isNull);
  });
}
