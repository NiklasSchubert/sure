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

  test('both halves listed become the outflow alone, marked as paired', () {
    final collapsed = collapseTransferPairs([inflow, coffee, outflow], metaOf);

    expect(collapsed.rows, [coffee, outflow]);
    expect(collapsed.pairedIds, {'out'});
  });

  test('a half listed alone stays unpaired, whichever side it is', () {
    final inflowAlone = collapseTransferPairs([inflow, coffee], metaOf);
    final outflowAlone = collapseTransferPairs([outflow], metaOf);

    expect(inflowAlone.rows, [inflow, coffee]);
    expect(inflowAlone.pairedIds, isEmpty);
    expect(outflowAlone.rows, [outflow]);
    expect(outflowAlone.pairedIds, isEmpty);
  });

  test('both halves of an auto-match waiting for review are kept', () {
    const pending = TransactionMeta(transferId: 't1', transferPending: true);
    final collapsed = collapseTransferPairs([inflow, outflow], (_) => pending);

    expect(collapsed.rows, [inflow, outflow]);
    expect(collapsed.pairedIds, isEmpty);
  });

  test('halves without a known transfer id are both kept', () {
    final collapsed = collapseTransferPairs(
        [inflow, outflow], (_) => TransactionMeta.unknown);

    expect(collapsed.rows, [inflow, outflow]);
    expect(collapsed.pairedIds, isEmpty);
  });
}
