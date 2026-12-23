import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../providers/privacy_provider.dart';
import '../utils/money_masker.dart';
import '../widgets/money_text.dart';
import 'device_locale.dart';

/// One transaction of a transfer, with what tells it from the other.
class TransferSideTile extends StatelessWidget {
  final String label;
  final String accountName;
  final String name;
  final String isoDate;

  /// As shown while amounts are not hidden.
  final String amount;

  const TransferSideTile({
    super.key,
    required this.label,
    required this.accountName,
    required this.name,
    required this.isoDate,
    required this.amount,
  });

  @override
  Widget build(BuildContext context) {
    final date = DateTime.tryParse(isoDate);
    final shownDate = date == null ? isoDate : DateFormat.yMMMd(deviceLocale).format(date);
    final hideAmounts = context.watch<PrivacyProvider>().hidden;
    return ListTile(
      contentPadding: EdgeInsets.zero,
      title: Text('$label: $accountName'),
      subtitle: Text('$name · $shownDate'),
      trailing: Text(
        MoneyMasker.mask(amount, hidden: hideAmounts),
        style: SureMoney.tabular(Theme.of(context).textTheme.bodyMedium),
      ),
    );
  }
}
