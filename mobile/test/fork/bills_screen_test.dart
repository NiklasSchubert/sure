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
import 'package:sure_mobile/fork/strings/bills_strings.dart';
import 'package:sure_mobile/l10n/app_localizations.dart';
import 'package:sure_mobile/providers/privacy_provider.dart';
import 'package:sure_mobile/theme/sure_theme.dart';

import '../support/bills_fixtures.dart';
import '../support/unsaved_edits.dart';

void main() {
  const strings = BillsStrings(Locale('en'));

  setUp(() => SharedPreferences.setMockInitialValues({}));

  http.Response json(Object body, [int status = 200]) => http.Response(
        jsonEncode(body),
        status,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );

  http.Response listOf(List<Map<String, dynamic>> bills) => json({
        'recurring_occurrences': bills,
        'pagination': {'page': 1, 'total_pages': 1},
      });

  /// Serves [bills] and answers a change with [onChange], recording the changes.
  (MockClient, List<http.Request>) server(
    List<Map<String, dynamic>> bills, {
    http.Response Function(String action)? onChange,
  }) {
    final changes = <http.Request>[];
    final client = MockClient((request) async {
      if (request.method == 'GET') return listOf(bills);
      changes.add(request);
      return onChange?.call(request.url.pathSegments.last) ?? json({'error': 'unexpected'}, 500);
    });
    return (client, changes);
  }

  Future<void> pumpScreen(
    WidgetTester tester,
    http.Client client, {
    bool hideAmounts = false,
    String? token = 'token',
    Future<bool> Function(Uri uri)? openLink,
  }) async {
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
            service: BillsService(client: client),
            accessTokenLoader: () async => token,
            openLink: openLink ?? (_) async => true,
            clock: () => DateTime(2026, 6, 15),
            publishLinkedPayment: (_) async {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> choose(WidgetTester tester, String action, {String bill = 'Electricity'}) async {
    await tester.tap(find.text(bill));
    await tester.pumpAndSettle();
    await tester.tap(find.text(action));
    await tester.pumpAndSettle();
  }

  final openBill = billJson('b1');
  final paidBill = billJson('b1', state: 'paid', paid: 8000);

  testWidgets('shows the sections and what is left per currency', (tester) async {
    final (client, _) = server([
      billJson('late', name: 'Rent', due: '2026-06-01', state: 'overdue', expected: 100000),
      billJson('soon', name: 'Water', state: 'partial', expected: 5000, paid: 2000),
      billJson('usd', name: 'Hosting', due: '2026-06-15', currency: 'USD', expected: 700),
      billJson('later', name: 'Insurance', due: '2026-07-20', state: 'upcoming'),
      billJson('paid', name: 'Phone', due: '2026-06-02', state: 'paid', expected: 1500, paid: 1500),
      billJson('skipped', name: 'Gym', due: '2026-06-03', state: 'skipped'),
      billJson('paused', name: 'Magazine', due: '2026-05-03', state: 'paused'),
    ]);
    await pumpScreen(tester, client);

    for (final text in [
      strings.overdue, strings.thisMonth, strings.later, strings.paidThisMonth,
      'Rent', 'Water', 'Hosting', 'Insurance', 'Phone',
      '14 days overdue · due Mon, Jun 1', strings.dueToday, 'Was due Tue, Jun 2',
    ]) {
      expect(find.text(text), findsOneWidget, reason: text);
    }
    // Rent 1000.00 + what is left of Water, 30.00
    expect(find.text('€1,030.00'), findsOneWidget);
    expect(find.text('\$7.00'), findsNWidgets(2));
    expect(find.textContaining('€20.00 of €50.00 paid'), findsOneWidget);

    expect(find.text('Gym'), findsNothing);
    await tester.tap(find.text('Skipped (1)'));
    await tester.pumpAndSettle();
    expect(find.text('Gym'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Paused (1)'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
  });

  testWidgets('marks a bill paid and undoes it with its payment', (tester) async {
    final (client, changes) = server(
      [openBill],
      onChange: (action) =>
          json(action == 'mark_paid' ? {...paidBill, 'recorded_payment_id': 'p1'} : openBill),
    );
    await pumpScreen(tester, client);
    expect(find.text(strings.nothingLeft), findsNothing);

    await choose(tester, strings.markPaid);

    expect(find.text(strings.markedPaid), findsOneWidget);
    expect(find.text(strings.paidThisMonth), findsOneWidget);
    expect(find.text(strings.nothingLeft), findsOneWidget);

    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();

    expect(changes.map((r) => r.url.pathSegments.last), ['mark_paid', 'reopen']);
    expect(jsonDecode(changes.last.body), {'discard_payment_id': 'p1', 'restore_amount': true});
    expect(find.text(strings.reopened), findsOneWidget);
    expect(find.text(strings.thisMonth), findsOneWidget);
    expect(find.text(strings.nothingLeft), findsNothing);
  });

  testWidgets('skips a bill and undoes it', (tester) async {
    final (client, changes) = server(
      [openBill],
      onChange: (action) => json(action == 'skip' ? billJson('b1', state: 'skipped') : openBill),
    );
    await pumpScreen(tester, client);

    await choose(tester, strings.skip);
    expect(find.text(strings.billSkipped), findsOneWidget);
    expect(find.text('Electricity'), findsNothing);

    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();

    expect(changes.last.url.pathSegments.last, 'reopen');
    expect(jsonDecode(changes.last.body), {'restore_amount': true});
    expect(find.text('Electricity'), findsOneWidget);
  });

  testWidgets('an undo keeps an amount that was overridden before', (tester) async {
    final (client, changes) = server(
      [billJson('b1', amountOverridden: true)],
      onChange: (action) => json(
        action == 'reopen'
            ? billJson('b1', amountOverridden: true)
            : {...paidBill, 'recorded_payment_id': 'p1'},
      ),
    );
    await pumpScreen(tester, client);

    await choose(tester, strings.markPaid);
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();

    expect(jsonDecode(changes.last.body), {'discard_payment_id': 'p1'});
  });

  testWidgets('a failed undo stays on offer with its payment', (tester) async {
    var isOnline = true;
    final undos = <Object?>[];
    final client = MockClient((request) async {
      if (!isOnline) throw http.ClientException('offline');
      if (request.method == 'GET') return listOf([openBill]);
      if (request.url.path.endsWith('mark_paid')) return json({...paidBill, 'recorded_payment_id': 'p1'});
      undos.add(jsonDecode(request.body));
      return json(openBill);
    });
    await pumpScreen(tester, client);
    await choose(tester, strings.markPaid);

    isOnline = false;
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(find.text(strings.outcomeUnknown), findsOneWidget);

    // Another failure in between must not take it away
    await tester.fling(find.byType(CustomScrollView), const Offset(0, 400), 1000);
    await tester.pumpAndSettle();
    expect(find.text(strings.loadFailed), findsOneWidget);

    isOnline = true;
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();

    expect(undos, [
      {'discard_payment_id': 'p1', 'restore_amount': true},
    ]);
    expect(find.text(strings.reopened), findsOneWidget);
    expect(find.text('Undo'), findsNothing);
  });

  testWidgets('a refused undo is not offered again', (tester) async {
    final (client, _) = server(
      [openBill],
      onChange: (action) =>
          action == 'skip' ? json(billJson('b1', state: 'skipped')) : json({'error': 'forbidden'}, 403),
    );
    await pumpScreen(tester, client);

    await choose(tester, strings.skip);
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();

    expect(find.text(strings.actionFailed), findsOneWidget);
    expect(find.text('Undo'), findsNothing);
  });

  testWidgets('an older list does not overwrite an action', (tester) async {
    final olderList = Completer<http.Response>();
    var listRequests = 0;
    final client = MockClient((request) async {
      if (request.method != 'GET') return json(paidBill);
      if (!request.url.path.endsWith('recurring_occurrences')) return json({});
      listRequests++;
      if (listRequests == 2) return olderList.future;
      return listOf([listRequests == 1 ? openBill : paidBill]);
    });
    Future<Object?> cachedState() async => (await BillsCache().load())?.single['state'];
    await pumpScreen(tester, client);
    expect(await cachedState(), 'due');

    await tester.fling(find.byType(CustomScrollView), const Offset(0, 400), 1000);
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(listRequests, 2);

    // The pull's spinner keeps turning, so this cannot settle
    Future<void> tapAndWait(String text) async {
      await tester.tap(find.text(text));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
    }

    await tapAndWait('Electricity');
    await tapAndWait(strings.markPaid);
    expect(find.text(strings.paidThisMonth), findsOneWidget);

    olderList.complete(listOf([openBill]));
    await tester.pump();
    await tester.pump();
    expect(find.text(strings.paidThisMonth), findsOneWidget);
    expect(find.text(strings.thisMonth), findsNothing);
    expect(await cachedState(), 'paid');

    await tester.pumpAndSettle();
    expect(listRequests, 3);
    expect(find.text(strings.paidThisMonth), findsOneWidget);
    expect(await cachedState(), 'paid');
  });

  testWidgets('losing the connection during an action keeps the list and blocks changes', (tester) async {
    var isOnline = true;
    final client = MockClient((request) async {
      if (request.method != 'GET') isOnline = false;
      if (!isOnline) throw http.ClientException('connection lost');
      return listOf([openBill]);
    });
    await pumpScreen(tester, client);
    expect(find.text(strings.offline), findsNothing);

    await choose(tester, strings.markPaid);

    expect(find.text(strings.outcomeUnknown), findsOneWidget);
    expect(find.text('Undo'), findsNothing);
    expect(find.text(strings.offline), findsOneWidget);
    expect(find.text(strings.thisMonth), findsOneWidget);

    await tester.tap(find.text('Electricity'));
    await tester.pumpAndSettle();
    expect(tester.widget<FilledButton>(find.byType(FilledButton)).onPressed, isNull);
  });

  testWidgets('a change whose answer got lost shows once the list is reloaded', (tester) async {
    var bill = openBill;
    final client = MockClient((request) async {
      if (request.method == 'GET') return listOf([bill]);
      bill = paidBill;
      throw http.ClientException('connection lost');
    });
    await pumpScreen(tester, client);

    await choose(tester, strings.markPaid);

    expect(find.text(strings.answerLost), findsOneWidget);
    expect(find.text(strings.paidThisMonth), findsOneWidget);
    expect(find.text(strings.offline), findsNothing);
  });

  testWidgets('leaving the amount asks only when it was edited', (tester) async {
    final (client, changes) = server([openBill], onChange: (_) => json(openBill));
    final sheet = find.text(strings.changeAmountHint);
    await pumpScreen(tester, client);
    await choose(tester, strings.changeAmount);
    await expectNoQuestionBeforeLeaving(tester, sheet, leave: tapBesideSheet);

    await choose(tester, strings.changeAmount);
    await tester.enterText(find.byType(TextField), '12');
    await tester.pump();
    await expectQuestionBeforeLeaving(tester, sheet, leave: tapBesideSheet);
    expect(changes, isEmpty);
  });

  for (final (currency, centsPerUnit, cents, shown, prefilled) in [
    ('HUF', 1, 8000, '8,000', '8,000'),
    ('RSD', 100, 800000, '8,000.00', '8,000.00'),
    ('MGA', 5, 40000, '8,000.0', '8,000.0'),
  ]) {
    testWidgets('shows and prefills $currency by the factor of the server', (tester) async {
      final bill = billJson('b1', currency: currency, centsPerUnit: centsPerUnit, expected: cents);
      final (client, changes) = server([bill], onChange: (_) => json(bill));
      await pumpScreen(tester, client);
      // In the header and in the row
      expect(find.textContaining(RegExp('(^|[^0-9,.])${RegExp.escape(shown)}\$')), findsNWidgets(2));

      await choose(tester, strings.changeAmount);
      expect(find.widgetWithText(TextField, prefilled), findsOneWidget);
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();

      expect(jsonDecode(changes.single.body), {'amount': '8000'});
    });
  }

  testWidgets('a paid bill only reopens, and says that its payment stays', (tester) async {
    final (client, changes) = server(
      [paidBill],
      onChange: (_) => json(billJson('b1', state: 'due', paid: 8000)),
    );
    await pumpScreen(tester, client);

    await tester.tap(find.text('Electricity'));
    await tester.pumpAndSettle();
    expect(find.text(strings.markPaid), findsNothing);
    expect(find.text(strings.snooze), findsNothing);

    await tester.tap(find.text(strings.reopen));
    await tester.pumpAndSettle();

    expect(changes.single.url.pathSegments.last, 'reopen');
    expect(find.text(strings.reopenedStillPaid), findsOneWidget);
  });

  testWidgets('snoozes to the picked day, a week later by default', (tester) async {
    final (client, changes) = server(
      [openBill],
      onChange: (_) => json(billJson('b1', snoozedUntil: '2026-06-23', state: 'upcoming')),
    );
    await pumpScreen(tester, client);

    await choose(tester, strings.snooze);
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();

    expect(jsonDecode(changes.single.body), {'until': '2026-06-23'});
    expect(find.text('Snoozed until Tue, Jun 23'), findsNWidgets(2));
  });

  testWidgets('changes the amount, with a comma as decimal separator', (tester) async {
    final (client, changes) = server(
      [openBill],
      onChange: (_) => json(billJson('b1', expected: 9250)),
    );
    await pumpScreen(tester, client);

    await choose(tester, strings.changeAmount);
    expect(find.widgetWithText(TextField, '80.00'), findsOneWidget);

    for (final invalid in ['', '-5', 'abc']) {
      await tester.enterText(find.byType(TextField), invalid);
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(find.text(strings.amountNotValid), findsOneWidget, reason: invalid);
    }
    expect(changes, isEmpty);

    await tester.enterText(find.byType(TextField), '92,5');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(jsonDecode(changes.single.body), {'amount': '92.5'});
    expect(find.text('€92.50'), findsNWidgets(2));
  });

  testWidgets('opens the payment page, or says that it could not', (tester) async {
    final opened = <Uri>[];
    var succeeds = true;
    final (client, _) = server([billJson('b1', paymentUrl: 'https://pay.example.com')]);
    await pumpScreen(tester, client, openLink: (uri) async {
      opened.add(uri);
      return succeeds;
    });

    await choose(tester, strings.pay);
    expect(opened, [Uri.parse('https://pay.example.com')]);
    expect(find.text(strings.openLinkFailed), findsNothing);

    succeeds = false;
    await choose(tester, strings.pay);
    expect(find.text(strings.openLinkFailed), findsOneWidget);
  });

  testWidgets('a bill on a read-only account can be paid at its page but not changed', (tester) async {
    final (client, _) = server([
      billJson('b1', canChange: false, paymentUrl: 'https://pay.example.com'),
    ]);
    await pumpScreen(tester, client);

    await tester.tap(find.text('Electricity'));
    await tester.pumpAndSettle();

    expect(find.text(strings.readOnly), findsOneWidget);
    expect(find.text(strings.markPaid), findsNothing);
    expect(find.text(strings.snooze), findsNothing);
    expect(find.text(strings.pay), findsOneWidget);
  });

  testWidgets('hides amounts in the list, the sheet and the amount field', (tester) async {
    final (client, _) = server([billJson('b1', state: 'partial', paid: 2000)]);
    await pumpScreen(tester, client, hideAmounts: true);
    expect(find.textContaining(RegExp(r'€\d')), findsNothing);
    expect(find.textContaining('€••••'), findsWidgets);

    await tester.tap(find.text('Electricity'));
    await tester.pumpAndSettle();
    expect(find.textContaining(RegExp(r'€\d')), findsNothing);

    await tester.tap(find.text(strings.changeAmount));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(find.byType(TextField)).controller?.text, isEmpty);
  });

  testWidgets('shows the server\'s reason when a change is refused', (tester) async {
    final (client, _) = server(
      [openBill],
      onChange: (_) => json({'error': 'forbidden', 'message': 'No permission'}, 403),
    );
    await pumpScreen(tester, client);

    await choose(tester, strings.markPaid);

    expect(find.text('No permission'), findsOneWidget);
    expect(find.text('Undo'), findsNothing);
    expect(find.text(strings.thisMonth), findsOneWidget);
  });

  testWidgets('reloads when the bill was changed elsewhere', (tester) async {
    var bills = [openBill];
    final client = MockClient((request) async {
      if (request.method == 'GET') return listOf(bills);
      bills = [paidBill];
      return json({'error': 'invalid_state', 'message': 'This bill is already closed'}, 422);
    });
    await pumpScreen(tester, client);

    await choose(tester, strings.markPaid);

    expect(find.text(strings.billChangedElsewhere), findsOneWidget);
    expect(find.text(strings.paidThisMonth), findsOneWidget);
  });

  group('bills are not available', () {
    final answers = {
      strings.previewFeaturesOff: json({'error': 'feature_disabled', 'message': 'x'}, 403),
      strings.recurringOff: json({'error': 'recurring_disabled', 'message': 'x'}, 403),
      strings.unsupportedByServer: json({'status': 404, 'error': 'Not Found'}, 404),
    };
    for (final MapEntry(key: text, value: answer) in answers.entries) {
      testWidgets(text, (tester) async {
        var isAvailable = false;
        await pumpScreen(
          tester,
          MockClient((_) async => isAvailable ? listOf([openBill]) : answer),
        );
        expect(find.text(text), findsOneWidget);

        isAvailable = true;
        await tester.tap(find.text('Try Again'));
        await tester.pumpAndSettle();
        expect(find.text(text), findsNothing);
        expect(find.text('Electricity'), findsOneWidget);
      });
    }
  });

  testWidgets('says when there are no bills', (tester) async {
    final (client, _) = server([]);
    await pumpScreen(tester, client);

    expect(find.text(strings.noBills), findsOneWidget);
    expect(find.text(strings.leftThisMonth), findsNothing);
  });

  testWidgets('a failed first load can be tried again', (tester) async {
    await pumpScreen(tester, MockClient((_) async => json({'message': 'Internal server error'}, 500)));

    expect(find.text(strings.loadFailed), findsWidgets);
    expect(find.text('Internal server error'), findsNothing);
    expect(find.text('Try Again'), findsOneWidget);
    expect(find.text(strings.noBills), findsNothing);
  });

  testWidgets('asks to sign in again without a token', (tester) async {
    final (client, _) = server([openBill]);
    await pumpScreen(tester, client, token: null);

    expect(find.text(strings.signInAgain), findsOneWidget);
  });

  group('offline', () {
    final offline = MockClient((_) async => throw http.ClientException('offline'));

    testWidgets('opens from the last loaded list with changes disabled', (tester) async {
      final (client, _) = server([openBill]);
      await pumpScreen(tester, client);
      await tester.pumpWidget(const SizedBox());

      await pumpScreen(tester, offline);
      expect(find.text(strings.offline), findsOneWidget);

      await tester.tap(find.text('Electricity'));
      await tester.pumpAndSettle();
      final markPaid = tester.widget<FilledButton>(find.byType(FilledButton));
      expect(markPaid.onPressed, isNull);
    });

    testWidgets('says so when no list was ever loaded', (tester) async {
      await pumpScreen(tester, offline);

      expect(find.text(strings.offlineWithoutList), findsOneWidget);
      expect(find.text(strings.noBills), findsNothing);
    });
  });

  test('German counts the days a bill is late', () {
    const german = BillsStrings(Locale('de'));

    expect(german.overdueSince(1, '1. Juni'), 'Seit 1 Tag überfällig · fällig am 1. Juni');
    expect(german.overdueSince(3, '1. Juni'), 'Seit 3 Tagen überfällig · fällig am 1. Juni');
  });
}
