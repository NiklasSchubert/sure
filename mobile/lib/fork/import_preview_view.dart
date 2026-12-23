import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../utils/money_masker.dart';
import '../widgets/money_text.dart';
import 'automatic_import.dart';
import 'decimal_text.dart';
import 'device_locale.dart';
import 'strings/automatic_import_strings.dart';

/// What publishing an import will do.
class ImportPreviewView extends StatelessWidget {
  final ImportPreview preview;
  final int transactionsCount;
  final bool hidesAmounts;

  const ImportPreviewView({
    super.key,
    required this.preview,
    required this.transactionsCount,
    required this.hidesAmounts,
  });

  String _amount(ImportMoney money) => MoneyMasker.mask(
        formatDecimalMoney(money.amount, money.currency),
        hidden: hidesAmounts,
      );

  @override
  Widget build(BuildContext context) {
    final strings = AutomaticImportStrings.of(context);
    final colors = Theme.of(context).colorScheme;
    final date = DateFormat.yMMMd(deviceLocale);
    final period = '${date.format(preview.startDate)} – ${date.format(preview.endDate)}';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (preview.doubledCount > 0)
          Card(
            color: colors.errorContainer,
            margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: ListTile(
              textColor: colors.onErrorContainer,
              iconColor: colors.onErrorContainer,
              leading: const Icon(Icons.warning_amber),
              title: Text(strings.doubledTitle(preview.doubledCount)),
              subtitle: Text(strings.doubledExplanation),
            ),
          ),
        _Heading(strings.previewTitle),
        _Line(strings.transactions(transactionsCount)),
        _Line(strings.period, detail: period),
        for (final total in preview.totals) ...[
          _Line(strings.income, detail: _amount(total.income)),
          _Line(strings.expenses, detail: _amount(total.expenses)),
        ],
        for (final account in preview.accounts)
          _Line(
            account.id == null ? '${strings.newAccount}: ${account.name}' : account.name,
            detail: strings.transactions(account.transactionsCount),
          ),
        if (preview.newCategories.isNotEmpty)
          ListTile(
            title: Text('${strings.newCategories} (${preview.newCategories.length})'),
            subtitle: Text(preview.newCategories.join(', ')),
          ),
        if (preview.newTags.isNotEmpty)
          ListTile(
            title: Text('${strings.newTags} (${preview.newTags.length})'),
            subtitle: Text(preview.newTags.join(', ')),
          ),
        if (preview.updatedCount > 0)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Text(
              strings.updatedHint(preview.updatedCount),
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
        _Heading(strings.firstTransactions),
        for (final sample in preview.samples)
          ListTile(
            title: Text(sample.name),
            subtitle: Text(
              [
                date.format(sample.date),
                if (sample.accountName case final account?) account,
                if (sample.categoryName case final category?) category,
              ].join(' · '),
            ),
            trailing: Text(
              '${sample.isIncome ? '+' : '-'}${_amount(sample.amount)}',
              style: SureMoney.tabular(Theme.of(context).textTheme.titleSmall),
            ),
          ),
      ],
    );
  }
}

class _Heading extends StatelessWidget {
  final String text;

  const _Heading(this.text);

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
        child: Text(text, style: Theme.of(context).textTheme.titleMedium),
      );
}

class _Line extends StatelessWidget {
  final String label;
  final String? detail;

  const _Line(this.label, {this.detail});

  @override
  Widget build(BuildContext context) {
    final detail = this.detail;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        spacing: 12,
        children: [
          Flexible(child: Text(label)),
          if (detail != null)
            Flexible(
              flex: 2,
              child: Text(
                detail,
                textAlign: TextAlign.end,
                style: SureMoney.tabular(Theme.of(context).textTheme.bodyMedium),
              ),
            ),
        ],
      ),
    );
  }
}
