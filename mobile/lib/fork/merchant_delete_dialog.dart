import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';
import 'managed_merchant.dart';
import 'strings/merchant_strings.dart';

/// Asks whether to delete [merchant], or to take it off the transactions when
/// it comes from a provider.
Future<bool> confirmMerchantDeletion(
  BuildContext context, {
  required ManagedMerchant merchant,
  required Future<int?> transactionCount,
}) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (context) {
      final l = AppLocalizations.of(context);
      final strings = MerchantStrings.of(context);
      final isRemoval = merchant.isFromProvider;

      return AlertDialog(
        title: Text(
          isRemoval ? strings.removeQuestion(merchant.name) : strings.deleteQuestion(merchant.name),
        ),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              FutureBuilder<int?>(
                future: transactionCount,
                builder: (_, snapshot) {
                  final count = snapshot.data;
                  if (count == null) return const SizedBox.shrink();
                  return Text(strings.affectedTransactions(count));
                },
              ),
              Text(isRemoval ? strings.removeExplanation : strings.deleteExplanation),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(l.commonCancel),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            style: TextButton.styleFrom(foregroundColor: Theme.of(context).colorScheme.error),
            child: Text(isRemoval ? strings.remove : l.commonDelete),
          ),
        ],
      );
    },
  );
  return confirmed == true;
}
