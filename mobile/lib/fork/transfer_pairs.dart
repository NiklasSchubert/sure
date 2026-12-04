import '../models/transaction.dart';
import 'transaction_meta_store.dart';

/// Shows a transfer whose two halves are both listed as one row, its outflow,
/// the way the web app does. A half listed alone, as in a single-account view,
/// stays.
List<T> collapseTransferPairs<T extends Transaction>(
  List<T> transactions,
  TransactionMeta Function(String? transactionId) metaOf,
) {
  final halvesByTransfer = <String, int>{};
  for (final transaction in transactions) {
    final transferId = metaOf(transaction.id).transferId;
    if (transferId == null) continue;
    halvesByTransfer.update(transferId, (count) => count + 1,
        ifAbsent: () => 1);
  }

  bool isHiddenInflow(T transaction) {
    final transferId = metaOf(transaction.id).transferId;
    final bothHalvesListed = halvesByTransfer[transferId] == 2;
    return bothHalvesListed && transaction.isIncome;
  }

  return transactions.where((t) => !isHiddenInflow(t)).toList();
}
