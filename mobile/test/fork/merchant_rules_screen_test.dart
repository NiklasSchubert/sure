import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:sure_mobile/fork/managed_merchant.dart';
import 'package:sure_mobile/fork/merchant_rule.dart';
import 'package:sure_mobile/fork/merchant_rule_form_screen.dart';
import 'package:sure_mobile/fork/merchant_rule_transactions_screen.dart';
import 'package:sure_mobile/fork/merchant_rules_screen.dart';
import 'package:sure_mobile/fork/recurring_form_fields.dart';

import '../support/messages.dart';
import 'support/account_entries_harness.dart';

const _path = '/api/v1/merchant_aliases';
const _merchants = [
  ManagedMerchant(id: 'netflix', name: 'Netflix'),
  ManagedMerchant(id: 'amazon', name: 'Amazon'),
];

Map<String, dynamic> _rule(
  String id, {
  String kind = 'contains',
  String name = 'netflix',
  String origin = 'user',
  ManagedMerchant? merchant,
}) {
  final target = merchant ?? _merchants.first;
  return {
    'id': id,
    'match_kind': kind,
    'name': name,
    'origin': origin,
    'merchant': {'id': target.id, 'name': target.name, 'logo_url': null},
  };
}

Map<String, dynamic> _transaction(String name, {String? merchantName}) => {
      'id': name,
      'name': name,
      'date': '2026-11-15',
      'amount_cents': 1250,
      'currency': 'EUR',
      'merchant_name': merchantName,
    };

void main() {
  late List<Map<String, dynamic>> rules;
  late List<Map<String, dynamic>> matching;
  late int matchedCount;
  late bool canChange;
  bool? recognizesBrands;
  late int syncs;
  late AccountServer server;
  FutureOr<http.Response>? Function(http.Request request)? intercept;

  setUp(() {
    rules = [
      _rule('own'),
      _rule('merged', kind: 'exact', name: 'AMZN MKTP', origin: 'merge', merchant: _merchants.last),
    ];
    matching = [];
    matchedCount = 0;
    canChange = true;
    recognizesBrands = true;
    syncs = 0;
    intercept = null;
    server = AccountServer((request) {
      final answer = intercept?.call(request);
      if (answer != null) return answer;
      final path = request.url.path;
      if (path.endsWith('/existing_transactions')) {
        if (request.method == 'GET') {
          return jsonResponse({
            'matching_count': matching.length,
            'matched_count': matchedCount,
            'transactions': matching,
          });
        }
        final isApply = request.method == 'POST';
        final changed = isApply ? matching.length : matchedCount;
        matchedCount = isApply ? changed : 0;
        matching = [];
        return jsonResponse({'changed_count': changed});
      }
      if (path == '/api/v1/merchant_matching') {
        recognizesBrands = server.bodyOf(request)['auto_merge'] as bool;
        return jsonResponse({'auto_merge': recognizesBrands});
      }
      switch (request.method) {
        case 'GET':
          return jsonResponse({
            'can_change': canChange,
            if (recognizesBrands != null) 'auto_merge': recognizesBrands,
            'merchant_aliases': rules,
          });
        case 'DELETE':
          rules = [for (final rule in rules) if (rule['id'] != request.url.pathSegments.last) rule];
          return http.Response('', 204);
        default:
          final sent = server.bodyOf(request)['merchant_alias'] as Map<String, dynamic>;
          final saved = _rule('saved', kind: sent['match_kind'] as String, name: sent['name'] as String);
          rules = [...rules, saved];
          return jsonResponse(saved, 201);
      }
    });
  });

  Future<void> pump(WidgetTester tester, {bool hideAmounts = false}) => server.pump(
        tester,
        MerchantRulesScreen(
          merchants: _merchants,
          service: MerchantRuleService(client: server.client),
          syncTransactions: (_) => syncs++,
        ),
        hideAmounts: hideAmounts,
      );

  Future<void> tap(WidgetTester tester, Finder target) async {
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  Future<void> tapText(WidgetTester tester, String text) => tap(tester, find.text(text).last);

  Future<void> openMenu(WidgetTester tester) =>
      tap(tester, find.byWidgetPredicate((widget) => widget is PopupMenuButton).first);

  testWidgets('lists what each rule does and where it came from', (tester) async {
    await pump(tester);

    expect(find.text('Name contains "netflix"'), findsOneWidget);
    expect(find.text('Name is "AMZN MKTP"\nFrom a merge'), findsOneWidget);
    expect(find.text('Netflix'), findsOneWidget);
  });

  testWidgets('names the rules for known brands', (tester) async {
    rules = [_rule('brand', kind: 'exact', name: 'NETFLIX.COM', origin: 'brand')];
    await pump(tester);

    expect(find.text('Name is "NETFLIX.COM"\nKnown brand'), findsOneWidget);
  });

  testWidgets('switches the recognition of brands', (tester) async {
    await pump(tester);
    expect(tester.widget<SwitchListTile>(find.byType(SwitchListTile)).value, isTrue);

    await tap(tester, find.byType(SwitchListTile));
    expect(server.bodyOf(server.sent('PATCH').single), {'auto_merge': false});
    expect(tester.widget<SwitchListTile>(find.byType(SwitchListTile)).value, isFalse);
  });

  testWidgets('a guest cannot switch, and an older server has no switch', (tester) async {
    canChange = false;
    await pump(tester);
    expect(tester.widget<SwitchListTile>(find.byType(SwitchListTile)).onChanged, isNull);

    recognizesBrands = null;
    await tester.pumpWidget(const SizedBox());
    await pump(tester);
    expect(find.byType(SwitchListTile), findsNothing);
    expect(find.text('Netflix'), findsOneWidget);
  });

  testWidgets('says that there are no rules yet', (tester) async {
    rules = [];
    await pump(tester);

    expect(find.text('No rules yet'), findsOneWidget);
    expect(find.text('New rule'), findsOneWidget);
  });

  testWidgets('a guest sees the rules without actions', (tester) async {
    canChange = false;
    await pump(tester);

    expect(find.text('Netflix'), findsOneWidget);
    expect(find.text('New rule'), findsNothing);
    expect(find.byWidgetPredicate((widget) => widget is PopupMenuButton), findsNothing);
    await tapText(tester, 'Netflix');
    expect(find.byType(MerchantRuleFormScreen), findsNothing);
  });

  testWidgets('a new rule shows what it would change before changing it', (tester) async {
    matching = [_transaction('PAYPAL *NETFLIX', merchantName: 'NETFLIX.COM'), _transaction('Netflix')];
    await pump(tester);
    await tapText(tester, 'New rule');

    await tapText(tester, 'Save');
    expect(find.text('Enter a text'), findsOneWidget);
    expect(find.text('Choose a merchant'), findsOneWidget);
    expect(server.sent('POST'), isEmpty);

    await tester.enterText(find.byType(TextFormField), ' n ');
    await tapText(tester, 'Save');
    expect(find.text('Enter at least 2 characters'), findsOneWidget);
    expect(server.sent('POST'), isEmpty);

    await tester.enterText(find.byType(TextFormField), ' netflix ');
    await tap(tester, find.widgetWithText(RecurringTapField, 'Use this merchant'));
    await tapText(tester, 'Netflix');
    await tapText(tester, 'Save');

    expect(server.sent('POST').single.url.path, _path);
    expect(server.bodyOf(server.sent('POST').single), {
      'merchant_alias': {'match_kind': 'contains', 'name': 'netflix', 'merchant_id': 'netflix'},
    });
    expect(find.byType(MerchantRuleTransactionsScreen), findsOneWidget);
    expect(find.text('2 existing transactions would get the merchant Netflix.'), findsOneWidget);
    expect(find.text('NETFLIX.COM\n15. Nov. 2026'), findsOneWidget);
    expect(find.text('No merchant\n15. Nov. 2026'), findsOneWidget);
    expect(find.textContaining('-12,50'), findsNWidgets(2));
    expect(syncs, 0);

    await tapText(tester, 'Change 2 transactions');
    expect(server.sent('POST').last.url.path, '$_path/saved/existing_transactions');
    expect(find.text('2 transactions changed'), findsOneWidget);
    expect(find.text('The rule changes no existing transaction'), findsOneWidget);
    expect(syncs, 1);
  });

  testWidgets('a rule for nothing that is there returns to the list', (tester) async {
    await pump(tester);
    await tapText(tester, 'Netflix');
    await tester.enterText(find.byType(TextFormField), 'nflx');
    await tapText(tester, 'Save');

    expect(server.sent('PATCH').single.url.path, '$_path/own');
    expect(find.byType(MerchantRuleTransactionsScreen), findsNothing);
    expect(find.text('Name contains "nflx"'), findsOneWidget);
    expect(find.text('Rule saved'), findsOneWidget);
  });

  testWidgets('a whole name may be a single character', (tester) async {
    await pump(tester);
    await tapText(tester, 'Amazon');
    await tester.enterText(find.byType(TextFormField), 'X');
    await tapText(tester, 'Save');

    expect(server.bodyOf(server.sent('PATCH').single), {
      'merchant_alias': {'match_kind': 'exact', 'name': 'X', 'merchant_id': 'amazon'},
    });
  });

  testWidgets('the form keeps the input when the server refuses it', (tester) async {
    intercept = (request) => request.method == 'PATCH'
        ? jsonResponse({'error': 'unprocessable_entity', 'message': 'Text has already been taken'}, 422)
        : null;
    await pump(tester);
    await tapText(tester, 'Netflix');
    await tester.enterText(find.byType(TextFormField), 'taken');
    await tapText(tester, 'Save');

    expectErrorInSaveBar(tester, 'Text has already been taken');
    expect(find.text('taken'), findsOneWidget);
  });

  testWidgets('undoes the matches of a rule after asking', (tester) async {
    matchedCount = 3;
    await pump(tester);
    await openMenu(tester);
    await tapText(tester, 'Existing transactions');
    expect(find.text('3 transactions have their merchant because of this rule.'), findsOneWidget);

    await tapText(tester, 'Change 3 transactions back');
    await tapText(tester, 'Cancel');
    expect(server.sent('DELETE'), isEmpty);

    await tapText(tester, 'Change 3 transactions back');
    await tapText(tester, 'Change 3 transactions back');
    expect(server.sent('DELETE').single.url.path, '$_path/own/existing_transactions');
    expect(find.text('3 transactions changed back'), findsOneWidget);
    expect(syncs, 1);
  });

  testWidgets('a lost answer to applying shows what became of the transactions', (tester) async {
    matching = [_transaction('Netflix')];
    intercept = (request) {
      if (request.method != 'POST') return null;
      matching = [];
      matchedCount = 1;
      throw http.ClientException('gone');
    };
    await pump(tester);
    await openMenu(tester);
    await tapText(tester, 'Existing transactions');
    await tapText(tester, 'Change 1 transaction');

    expect(find.text('No connection to the server'), findsOneWidget);
    expect(find.text('1 transaction has its merchant because of this rule.'), findsOneWidget);
    expect(find.text('Change 1 transaction'), findsNothing);
    expect(syncs, 1);
  });

  testWidgets('a rule deleted elsewhere is said to be gone and leaves the list', (tester) async {
    await pump(tester);
    rules = [rules.last];
    intercept = (request) => request.url.path.contains('/own')
        ? jsonResponse({'error': 'not_found', 'message': 'Merchant rule not found'}, 404)
        : null;
    await openMenu(tester);
    await tapText(tester, 'Delete');

    expect(find.text('This no longer exists'), findsOneWidget);
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.text('Netflix'), findsNothing);
    expect(find.text('Amazon'), findsOneWidget);
  });

  testWidgets('hides the amounts of the preview', (tester) async {
    matching = [_transaction('Netflix')];
    await pump(tester, hideAmounts: true);
    await openMenu(tester);
    await tapText(tester, 'Existing transactions');

    expect(find.textContaining('12,50'), findsNothing);
    expect(find.textContaining('••••'), findsOneWidget);
  });

  for (final undoes in [false, true]) {
    testWidgets('deletes a rule, undoing its matches: $undoes', (tester) async {
      matchedCount = 1;
      await pump(tester);
      await openMenu(tester);
      await tapText(tester, 'Delete');
      if (undoes) await tap(tester, find.byType(CheckboxListTile));
      await tapText(tester, 'Delete');

      final sent = server.sent('DELETE').single;
      expect(sent.url.path, '$_path/own');
      expect(sent.url.queryParameters, undoes ? {'undo': 'true'} : isEmpty);
      expect(find.text('Netflix'), findsNothing);
      expect(syncs, undoes ? 1 : 0);
    });
  }

  testWidgets('deleting offers no undo without matches, and can be cancelled', (tester) async {
    await pump(tester);
    await openMenu(tester);
    await tapText(tester, 'Delete');
    expect(find.byType(CheckboxListTile), findsNothing);
    await tapText(tester, 'Cancel');

    expect(server.sent('DELETE'), isEmpty);
    expect(find.text('Netflix'), findsOneWidget);
  });

  for (final (description, answer, message) in <(String, http.Response Function(), String)>[
    (
      'an older server',
      () => jsonResponse({'status': 404, 'error': 'Not Found'}, 404),
      'The server cannot merge merchants automatically yet',
    ),
    ('no connection', () => throw http.ClientException('offline'), 'No connection to the server'),
    ('a failing server', () => jsonResponse({'error': 'boom'}, 500), 'Could not load the rules'),
  ]) {
    testWidgets('$description is explained, and can be tried again', (tester) async {
      intercept = (_) => answer();
      await pump(tester);
      expect(find.text(message), findsOneWidget);
      expect(find.text('New rule'), findsNothing);

      intercept = null;
      await tapText(tester, 'Try Again');
      expect(find.text('Netflix'), findsOneWidget);
    });
  }
}
