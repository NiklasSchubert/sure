import 'package:flutter_test/flutter_test.dart';
import 'package:sure_mobile/fork/transaction_meta_store.dart';
import 'package:sure_mobile/fork/transfer_pairs.dart';
import 'package:sure_mobile/models/transaction.dart';

void main() {
  Transaction transaction(String id, {required String nature}) {
    return Transaction(
      id: id,
      accountId: 'account-$id',
      name: id,
      date: '2026-11-15',
      amount: '€50.00',
      currency: 'EUR',
      nature: nature,
    );
  }

  final outflow = transaction('out', nature: 'expense');
  final inflow = transaction('in', nature: 'income');
  final coffee = transaction('coffee', nature: 'expense');
  final metaById = {
    'out': const TransactionMeta(kind: 'funds_movement', transferId: 't1'),
    'in': const TransactionMeta(kind: 'funds_movement', transferId: 't1'),
  };
  TransactionMeta metaOf(String? id) => metaById[id] ?? TransactionMeta.unknown;

  test('both halves listed become the outflow alone', () {
    final rows = collapseTransferPairs([inflow, coffee, outflow], metaOf);

    expect(rows, [coffee, outflow]);
  });

  test('a half listed alone stays, whichever side it is', () {
    expect(collapseTransferPairs([inflow, coffee], metaOf), [inflow, coffee]);
    expect(collapseTransferPairs([outflow], metaOf), [outflow]);
  });

  test('halves without a known transfer id are both kept', () {
    final rows = collapseTransferPairs(
        [inflow, outflow], (_) => TransactionMeta.unknown);

    expect(rows, [inflow, outflow]);
  });
}
