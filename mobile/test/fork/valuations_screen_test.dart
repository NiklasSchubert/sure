import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:sure_mobile/fork/account_valuation.dart';
import 'package:sure_mobile/fork/busy.dart';
import 'package:sure_mobile/fork/valuation_form_screen.dart';
import 'package:sure_mobile/fork/valuations_screen.dart';
import 'package:sure_mobile/widgets/sure_card.dart';

import '../support/feedback.dart';
import 'support/account_entries_harness.dart';
import '../support/refused_connection.dart';
import '../support/unsaved_edits.dart';

Map<String, dynamic> _valuation(
  String id, {
  String amount = '950.0',
  String date = '2026-11-02',
  String kind = 'reconciliation',
  String? notes,
}) =>
    {'id': id, 'date': date, 'amount': amount, 'currency': 'EUR', 'kind': kind, 'notes': notes};

void main() {
  late Object refused;
  setUpAll(() async => refused = await refusedConnection());

  late List<Map<String, dynamic>> valuations;
  late int totalPages;
  late bool canEdit;
  late bool canAdd;
  late Map<String, dynamic>? replaced;
  late Respond onWrite;
  late AccountServer server;

  http.Response list() => jsonResponse({
        'account': {
          'id': 'acc',
          'balance': '1000.0',
          'currency': 'EUR',
          'can_edit': canEdit,
          'can_add': canAdd,
        },
        'valuations': valuations,
        'pagination': {'total_pages': totalPages},
      });

  setUp(() {
    valuations = [
      _valuation('new', notes: 'Statement'),
      _valuation('old', amount: '20.5', date: '2026-01-01', kind: 'opening_anchor'),
    ];
    totalPages = 1;
    canEdit = true;
    canAdd = true;
    replaced = null;
    onWrite = (_) => jsonResponse(const {}, 201);
    server = AccountServer((request) {
      if (request.url.path.endsWith('/preview')) {
        return jsonResponse({
          'date': '2026-12-01',
          'currency': 'EUR',
          'new_balance': '1200.5',
          'old_balance': '1000.0',
          'holdings_value': null,
          'cash_balance': null,
          'replaces': replaced,
        });
      }
      return request.method == 'GET' ? list() : onWrite(request);
    });
  });

  Future<void> open(
    WidgetTester tester, {
    bool hideAmounts = false,
    bool settles = true,
    String accountType = 'depository',
  }) =>
      server.pump(
        tester,
        ValuationsScreen(
          account: testAccount(type: accountType),
          service: ValuationService(client: server.client),
          recalculations: server.recalculations,
        ),
        hideAmounts: hideAmounts,
        settles: settles,
      );

  Future<void> enterNewBalance(WidgetTester tester, String amount) async {
    await tester.tap(find.byType(FloatingActionButton));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextFormField, 'New balance'), amount);
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
  }

  // The notice about a running recalculation spins on
  Future<void> pumpAwhile(WidgetTester tester) async {
    for (var frame = 0; frame < 10; frame++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  testWidgets('lists the balance and its updates', (tester) async {
    await open(tester);

    expect(find.text('1.000,00\u00a0€'), findsOneWidget);
    expect(find.text('950,00\u00a0€'), findsOneWidget);
    expect(find.text('20,50\u00a0€'), findsOneWidget);
    expect(find.text('Opening balance'), findsOneWidget);
    expect(find.textContaining('Statement'), findsOneWidget);
    expect(server.requests.single.url.path, '/api/v1/accounts/acc/valuations');
  });

  testWidgets('hides amounts', (tester) async {
    await open(tester, hideAmounts: true);

    expect(find.text('••••\u00a0€'), findsNWidgets(3));
    expect(find.textContaining('950'), findsNothing);
  });

  testWidgets('a read-only account offers no changes', (tester) async {
    canEdit = canAdd = false;
    await open(tester);
    expect(find.text('You can view this account, but not change it.'), findsOneWidget);
    expect(find.byType(FloatingActionButton), findsNothing);

    await tester.tap(find.text('950,00\u00a0€'));
    await tester.pumpAndSettle();
    expect(find.byType(ValuationFormScreen), findsNothing);
  });

  testWidgets('a bank account offers edits but no new balance', (tester) async {
    canAdd = false;
    await open(tester);
    expect(find.byType(FloatingActionButton), findsNothing);

    await tester.tap(find.text('950,00\u00a0€'));
    await tester.pumpAndSettle();
    expect(find.byType(ValuationFormScreen), findsOneWidget);
  });

  testWidgets('asks before saving and sends the amount as text', (tester) async {
    replaced = {'id': 'old', 'amount': '950.0', 'kind': 'opening_anchor'};
    await open(tester);
    await enterNewBalance(tester, '1.200,50');

    expect(server.sent('POST').map((request) => request.url.path), ['/api/v1/accounts/acc/valuations/preview']);
    expect(find.text('1.200,50\u00a0€'), findsOneWidget);
    expect(find.textContaining('same day: Opening balance, 950,00\u00a0€'), findsOneWidget);

    await tester.tap(find.widgetWithText(TextButton, 'Update balance'));
    await tester.pumpAndSettle();

    final now = DateTime.now();
    expect(server.sent('POST').last.url.path, '/api/v1/valuations');
    expect(server.bodyOf(server.sent('POST').last), {
      'valuation': {'account_id': 'acc', 'amount': '1200.5', 'date': isoDate(now)},
    });
    expect(find.text('Balance updated'), findsOneWidget);
    expect(find.byType(ValuationFormScreen), findsNothing);
  });

  testWidgets('backing out of the confirmation saves nothing', (tester) async {
    await open(tester);
    await enterNewBalance(tester, '5');
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    expect(server.sent('POST'), hasLength(1));
    expect(find.byType(ValuationFormScreen), findsOneWidget);
  });

  testWidgets('marks the old balance until it is recalculated', (tester) async {
    server.recalculationStatus = 'syncing';
    await open(tester);
    await enterNewBalance(tester, '5');
    await tester.tap(find.widgetWithText(TextButton, 'Update balance'));
    await pumpAwhile(tester);

    expect(find.text('The balance is being recalculated'), findsOneWidget);
  });

  for (final (typed, problem) in [
    ('', 'Enter a number'),
    ('12x', 'Enter a number'),
    ('1,234', 'At most 2 decimals'),
    ('1234567890123456', 'The number is too large'),
  ]) {
    testWidgets('refuses "$typed" as a balance', (tester) async {
      await open(tester);
      await enterNewBalance(tester, typed);

      expect(find.text(problem), findsOneWidget);
      expect(server.sent('POST'), isEmpty);
    });
  }

  testWidgets('names the day of the old balance when an update moves', (tester) async {
    await open(tester);
    await tester.tap(find.text('950,00\u00a0€'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('2. Nov. 2026'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('1'));
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(find.text('Previous balance on 2. Nov. 2026'), findsOneWidget);
    expect(find.text('New balance on 1. Nov. 2026'), findsOneWidget);
  });

  testWidgets('the delete dialog names an opening balance', (tester) async {
    await open(tester);
    await tester.tap(find.text('20,50\u00a0€'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();

    expect(find.textContaining('Opening balance\n1. Jan. 2026 · 20,50\u00a0€'), findsOneWidget);
  });

  testWidgets('shows no old balance while the new one loads', (tester) async {
    await open(tester);
    expect(find.text('1.000,00\u00a0€'), findsOneWidget);

    var lists = 0;
    server.respond = (request) {
      if (request.url.path.endsWith('/preview')) {
        return jsonResponse({'new_balance': '5.0', 'currency': 'EUR'});
      }
      if (request.method != 'GET') return jsonResponse(const {}, 201);
      // The one after the write is quick, the one after the recalculation is not
      if (++lists == 1) return list();
      return Completer<http.Response>().future;
    };
    await enterNewBalance(tester, '5');
    await tester.tap(find.widgetWithText(TextButton, 'Update balance'));
    await pumpAwhile(tester);

    expect(lists, 2);
    expect(find.text('Current balance'), findsOneWidget);
    expect(find.text('1.000,00\u00a0€'), findsNothing);
    // The load that never ends holds a timeout
    await tester.pump(const Duration(seconds: 31));
  });

  for (final (type, title, opening) in [
    ('loan', 'Principal updates', 'Original principal'),
    ('property', 'Value updates', 'Original purchase price'),
    ('vehicle', 'Value updates', 'Original purchase price'),
  ]) {
    testWidgets('speaks of a $type as the web does', (tester) async {
      await open(tester, accountType: type);

      expect(find.text(title), findsOneWidget);
      expect(find.text(opening), findsOneWidget);
      expect(find.textContaining('alance update'), findsNothing);
    });
  }

  testWidgets('new notes alone change no balance', (tester) async {
    await open(tester);
    await tester.tap(find.text('950,00\u00a0€'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextFormField, 'Notes'), 'Letter');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(server.sent('POST'), isEmpty);
    expect(server.sent('PATCH').single.url.path, '/api/v1/valuations/new');
    expect(server.bodyOf(server.sent('PATCH').single), {
      'valuation': {'notes': 'Letter'},
    });
  });

  testWidgets('an edit without a change sends nothing', (tester) async {
    await open(tester);
    await tester.tap(find.text('950,00\u00a0€'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(find.byType(ValuationFormScreen), findsNothing);
    expect(server.requests, hasLength(1));
  });

  testWidgets('a deleted update is gone before the list has loaded again', (tester) async {
    await open(tester);
    await tester.tap(find.text('950,00\u00a0€'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Balance update\n2. Nov. 2026 · 950,00\u00a0€'), findsOneWidget);
    expect(find.textContaining('Statement'), findsWidgets);
    expect(server.sent('DELETE'), isEmpty);

    server.respond = (request) {
      if (request.method == 'GET') return Completer<http.Response>().future;
      return jsonResponse(const {});
    };
    await tester.tap(find.widgetWithText(TextButton, 'Delete').last);
    await pumpAwhile(tester);

    expect(server.sent('DELETE').single.url.path, '/api/v1/valuations/new');
    expect(find.text('950,00\u00a0€'), findsNothing);
    expect(find.text('20,50\u00a0€'), findsOneWidget);

    // The load that never ends holds a timeout
    await tester.pump(const Duration(seconds: 31));
  });

  testWidgets('a lost answer reloads the list and says so', (tester) async {
    onWrite = (_) {
      valuations = [_valuation('saved', amount: '5.0'), ...valuations];
      throw http.ClientException('lost');
    };
    await open(tester);
    await enterNewBalance(tester, '5');
    await tester.tap(find.widgetWithText(TextButton, 'Update balance'));
    await pumpAwhile(tester);

    expect(find.textContaining('No answer from the server'), findsOneWidget);
    expect(find.text('5,00\u00a0€'), findsOneWidget);
  });

  testWidgets('leaving while it saves still updates the list, once', (tester) async {
    final answer = Completer<http.Response>();
    onWrite = (_) => answer.future;
    await open(tester);
    await enterNewBalance(tester, '5');
    expect(find.byType(BusySpinner), findsNothing);
    await tester.tap(find.widgetWithText(TextButton, 'Update balance'));
    await pumpAnimations(tester);
    expect(spinnerIn<FilledButton>('Save'), findsOneWidget);
    await tester.tap(find.byType(BackButton));
    await pumpAnimations(tester);
    final tokensBefore = server.auth.tokenRequests;

    valuations = [_valuation('saved', amount: '5.0'), ...valuations];
    answer.complete(jsonResponse(const {}, 201));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.byType(ValuationsScreen), findsOneWidget);
    expect(find.text('Balance updated'), findsOneWidget);
    expect(find.text('5,00\u00a0€'), findsOneWidget);
    // Only the reload after the recalculation asks for a new one
    expect(server.auth.tokenRequests - tokensBefore, lessThanOrEqualTo(1));
    expect(server.sent('POST'), hasLength(2));
  });

  testWidgets('the form stays with what was typed while the server is off', (tester) async {
    await open(tester);
    await enterNewBalance(tester, '5');
    server.respond = (_) => throw refused;
    await tester.tap(find.widgetWithText(TextButton, 'Update balance'));
    await tester.pumpAndSettle();

    expect(find.text('Sure cannot be reached at the moment. Nothing was saved. Please try again.'), findsOneWidget);
    expect(find.text('5'), findsOneWidget);
    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets('a refusal stays on the form with what was typed', (tester) async {
    onWrite = (_) => jsonResponse({'error': 'validation_failed', 'errors': ['Date is locked']}, 422);
    await open(tester);
    await enterNewBalance(tester, '5');
    await tester.tap(find.widgetWithText(TextButton, 'Update balance'));
    await tester.pumpAndSettle();

    expect(find.text('Date is locked'), findsOneWidget);
    expect(find.text('5'), findsOneWidget);
  });

  testWidgets('tells an old server from a lost connection, and tries again', (tester) async {
    server.respond = (_) => jsonResponse({'status': 404, 'error': 'Not Found'}, 404);
    await open(tester);
    expect(find.text("Your server can't do this yet. Update it first."), findsOneWidget);

    server.respond = (_) => throw http.ClientException('offline');
    await tester.tap(find.text('Try Again'));
    await tester.pumpAndSettle();
    expect(find.text('No connection to the server'), findsOneWidget);

    server.respond = (_) => list();
    await tester.tap(find.text('Try Again'));
    await tester.pumpAndSettle();
    expect(find.text('950,00\u00a0€'), findsOneWidget);
  });

  testWidgets('loading more shows and fails below the entries', (tester) async {
    totalPages = 2;
    await open(tester);
    final answer = Completer<http.Response>();
    server.respond = (_) => answer.future;

    await tester.tap(find.text('Show more'));
    await tester.tap(find.text('Show more'));
    await tester.pump();
    expect(server.requests, hasLength(2));
    expect(spinnerIn<TextButton>('Show more'), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsNothing);

    answer.completeError(http.ClientException('offline'));
    await tester.pumpAndSettle();
    final entryBottom = tester.getBottomLeft(find.text('20,50\u00a0€')).dy;
    expect(
      tester.getTopLeft(find.text('No connection to the server')).dy,
      greaterThan(entryBottom),
    );
    double cardLeft(String text) => tester
        .getTopLeft(
          find.descendant(
            of: find.widgetWithText(SureCard, text),
            matching: find.byType(DecoratedBox),
          ),
        )
        .dx;
    expect(cardLeft('No connection to the server'), cardLeft('Current balance'));

    totalPages = 1;
    valuations = [_valuation('older', amount: '7.0')];
    server.respond = (_) => list();
    await tester.tap(find.text('Try Again'));
    await tester.pumpAndSettle();
    expect(server.requests.last.url.queryParameters['page'], '2');
    expect(find.text('950,00\u00a0€'), findsOneWidget);
    expect(find.text('7,00\u00a0€'), findsOneWidget);
  });

  testWidgets('shows that it loads, and an empty list', (tester) async {
    valuations = [];
    await open(tester, settles: false);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);

    await tester.pumpAndSettle();
    expect(find.text('No balance updates in this account yet'), findsOneWidget);
  });

  testWidgets('leaving asks only when something was edited', (tester) async {
    final form = find.byType(ValuationFormScreen);
    await open(tester);
    for (final (opener, field) in [
      (find.byType(FloatingActionButton), 'New balance'),
      (find.text('950,00\u00a0€'), 'Notes'),
    ]) {
      await tester.tap(opener);
      await tester.pumpAndSettle();
      await expectNoQuestionBeforeLeaving(tester, form);

      await tester.tap(opener);
      await tester.pumpAndSettle();
      await tester.enterText(find.widgetWithText(TextFormField, field), '12');
      await tester.pump();
      await expectQuestionBeforeLeaving(tester, form);
    }
  });
}
