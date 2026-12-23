import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:sure_mobile/fork/transaction_meta_store.dart';
import 'package:sure_mobile/models/offline_transaction.dart';
import 'package:sure_mobile/services/transactions_service.dart';

const manualOrigin = {'external_id': null, 'source': null};
const bankOrigin = {'external_id': 'bank-1', 'source': 'enable_banking'};
const appOrigin = {
  'external_id': 'local-1',
  'source': TransactionsService.mobileIdempotencySource,
};

void recordMeta(Map<String, Object?> fields) =>
    TransactionMetaStore.instance.record({'id': 'tx', ...fields});

OfflineTransaction cachedTransaction({
  String name = 'Bakery',
  String amount = '€12.50',
  String? amountDecimal = '12.5',
  String currency = 'EUR',
  String nature = 'expense',
  bool splitParent = false,
  String kind = 'standard',
  bool excluded = false,
}) =>
    OfflineTransaction(
      id: 'tx',
      localId: 'local',
      accountId: 'checking',
      name: name,
      date: '2026-11-15',
      amount: amount,
      amountDecimal: amountDecimal,
      currency: currency,
      nature: nature,
      categoryId: 'food',
      splitParent: splitParent,
      kind: kind,
      excluded: excluded,
      splitChild: false,
      syncStatus: SyncStatus.synced,
    );

/// [cachedTransaction] as the server answers it.
Map<String, Object?> transactionJson({
  String date = '2026-11-15',
  String amountDecimal = '12.5',
  String classification = 'expense',
  String name = 'Bakery',
  String? categoryId = 'food',
  String kind = 'standard',
  bool excluded = false,
  Map<String, Object?> origin = manualOrigin,
}) =>
    {
      'id': 'tx',
      'account': {'id': 'checking'},
      'name': name,
      'date': date,
      'amount': '€$amountDecimal',
      'amount_decimal': amountDecimal,
      'currency': 'EUR',
      'classification': classification,
      'category': categoryId == null ? null : {'id': categoryId, 'name': 'Food'},
      'merchant': null,
      'tags': <Object>[],
      'kind': kind,
      'excluded': excluded,
      'split_parent': false,
      'split_child': false,
      ...origin,
    };

http.Response jsonResponse(Object body, [int status = 200]) => http.Response(
      jsonEncode(body),
      status,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );
