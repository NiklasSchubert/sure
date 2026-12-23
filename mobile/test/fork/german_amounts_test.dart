import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sure_mobile/fork/app_language.dart';
import 'package:sure_mobile/fork/pending_duplicate_service.dart';
import 'package:sure_mobile/fork/transaction_edit_service.dart';
import 'package:sure_mobile/fork/transaction_figures.dart';
import 'package:sure_mobile/fork/transfer_match_service.dart';
import 'package:sure_mobile/fork/transfer_service.dart';
import 'package:sure_mobile/models/transaction.dart';
import 'package:sure_mobile/utils/amount_parser.dart';

import 'support/transfer_fixtures.dart';

/// How the server writes an amount in German, and what it is.
const _amounts = [
  ('EUR', '1.234,50 €', '1234.5', 1234.5),
  ('HUF', '1.234 Ft', '1234.0', 1234.0),
  ('JPY', '-1.234 ¥', '-1234.0', -1234.0),
  ('KWD', '1,234 د.ك', '1.234', 1.234),
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => debugAppLocale = const Locale('de'));
  tearDown(() => debugAppLocale = null);

  for (final (currency, german, exact, value) in _amounts) {
    final transaction = {
      ...transactionJson('one'),
      'amount': german,
      'amount_decimal': exact,
      'currency': currency,
    };
    final transfer = {
      ...transferDetailsJson(),
      'transactions': [transaction, transaction],
      'removed_transaction_ids': <String>[],
    };

    http.Client answering(Object body) => MockClient((request) async {
          expect(request.headers['Accept-Language'], 'de');
          return http.Response.bytes(utf8.encode(jsonEncode(body)), 200);
        });

    test('every service that keeps transactions reads $german right', () async {
      final transfers = TransferService(client: answering(transfer));
      final matches = TransferMatchService(client: answering(transaction));

      final kept = <Transaction>[
        ...(await transfers.create(accessToken: 't', fields: {})).transactions,
        ...(await transfers.updateDetails(accessToken: 't', id: 'x', fields: {})).transactions,
        ...(await transfers.remove(accessToken: 't', id: 'x')).transactions,
        await matches.matchToAccount(accessToken: 't', transactionId: 'one', targetAccountId: 'a'),
        await matches.dismissHint(accessToken: 't', transactionId: 'one'),
        await TransactionEditService(client: answering(transaction))
            .update(accessToken: 't', id: 'one', changes: {}),
        await TransactionEditService(client: answering(transaction))
            .updateReporting(accessToken: 't', id: 'one', changes: {'excluded': true}),
        await PendingDuplicateService(client: answering(transaction))
            .merge(accessToken: 't', transactionId: 'one', bookedTransactionId: 'two'),
      ];

      expect(kept, hasLength(11));
      expect(kept.map((one) => AmountParser.parse(one.amount).value), everyElement(value));
    });
  }

  test('only ForkApiClient asks for another language, as only it corrects the amounts', () {
    final asking = Directory('lib')
        .listSync(recursive: true)
        .whereType<File>()
        .where((file) => file.path.endsWith('.dart'))
        .where((file) => file.readAsStringSync().toLowerCase().contains('accept-language'))
        .map((file) => file.path);

    expect(asking, ['lib/fork/api/fork_api_client.dart']);
  });

  test('a plain number is shown with its currency, any other text as it is', () {
    Transaction transaction(String amount) => Transaction.fromJson({'amount': amount, 'currency': 'JPY'});

    expect(shownAmountOf(transaction('-1234.0')), '-¥1,234');
    expect(shownAmountOf(transaction('¥1,234')), '¥1,234');
  });
}
