import 'fork_strings.dart';
import 'transaction_meta_store.dart';

String transactionSubtitle({
  required TransactionMeta meta,
  required bool isInflow,
  required String categoryName,
  String? accountName,
}) {
  final otherAccount = meta.otherAccountName;
  if (otherAccount != null && accountName != null) {
    return isInflow
        ? '$otherAccount → $accountName'
        : '$accountName → $otherAccount';
  }

  final leading = meta.isTransfer ? ForkStrings.transfer : categoryName;
  return [leading, accountName].whereType<String>().join(' · ');
}
