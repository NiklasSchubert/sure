import '../models/transaction.dart';
import 'transaction_meta_store.dart';

/// Shows a transfer whose two halves are both listed as one row, its outflow,
/// the way the web app does. A half listed alone, as in a single-account view,
/// stays, and so do both halves of an auto-match still waiting for review.
/// [pairedIds] are the outflows that now stand for both halves.
({List<T> rows, Set<String> pairedIds}) collapseTransferPairs<T extends Transaction>(
  List<T> transactions,
  TransactionMeta Function(String? transactionId) metaOf,
) {
  final halvesByTransfer = <String, int>{};
  for (final transaction in transactions) {
    final meta = metaOf(transaction.id);
    final transferId = meta.transferId;
    if (transferId == null || !meta.isConfirmedTransfer) continue;
    halvesByTransfer.update(transferId, (count) => count + 1,
        ifAbsent: () => 1);
  }

  final rows = <T>[];
  final pairedIds = <String>{};
  for (final transaction in transactions) {
    final transferId = metaOf(transaction.id).transferId;
    final bothHalvesListed = halvesByTransfer[transferId] == 2;
    if (!bothHalvesListed) {
      rows.add(transaction);
    } else if (!transaction.isIncome) {
      rows.add(transaction);
      final id = transaction.id;
      if (id != null) pairedIds.add(id);
    }
  }
  return (rows: rows, pairedIds: pairedIds);
}
