import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../l10n/app_localizations.dart';
import '../models/account.dart';
import '../providers/accounts_provider.dart';
import 'chip_row.dart';
import 'device_locale.dart';
import 'strings/new_transaction_strings.dart';
import 'transaction_draft.dart';
import 'transaction_type_tabs.dart';

/// The accounts to choose from, in one row.
class DraftAccountChips extends StatelessWidget {
  final TransactionDraft draft;
  final EdgeInsets padding;

  const DraftAccountChips({super.key, required this.draft, required this.padding});

  @override
  Widget build(BuildContext context) {
    final loaded = context.watch<AccountsProvider?>()?.accounts ?? const <Account>[];
    final isListed = loaded.any((account) => account.id == draft.account.id);

    return ChipRow(
      padding: padding,
      chips: [
        for (final account in [if (!isListed) draft.account, ...loaded])
          RowChip(
            id: account.id,
            label: account.name,
            isSelected: account.id == draft.account.id,
            onSelected: (_) => draft.account = account,
          ),
      ],
    );
  }
}

class DraftTypeTabs extends StatelessWidget {
  final TransactionDraft draft;

  const DraftTypeTabs({super.key, required this.draft});

  @override
  Widget build(BuildContext context) {
    return TransactionTypeTabs(
      category: draft.category,
      isIncome: draft.isIncome,
      onIncomeChanged: (isIncome) => draft.isIncome = isIncome,
    );
  }
}

class DraftTitleField extends StatelessWidget {
  final TransactionDraft draft;

  /// For a step of its own, which this ends. The keyboard then stays until the
  /// step closes.
  final VoidCallback? onNext;

  const DraftTitleField({super.key, required this.draft, this.onNext});

  @override
  Widget build(BuildContext context) {
    final goOn = onNext;
    final isOwnStep = goOn != null;
    return TextField(
      controller: draft.title,
      textCapitalization: TextCapitalization.sentences,
      autofocus: isOwnStep,
      textInputAction: isOwnStep ? TextInputAction.next : TextInputAction.done,
      onEditingComplete: isOwnStep ? () {} : null,
      onSubmitted: isOwnStep ? (_) => goOn() : null,
      decoration: InputDecoration(
        labelText: AppLocalizations.of(context).transactionFormNameLabel,
        prefixIcon: const Icon(Icons.label),
        helperText: NewTransactionStrings.of(context).nameHint,
      ),
    );
  }
}

String draftCategoryName(BuildContext context, TransactionDraft draft) {
  final strings = NewTransactionStrings.of(context);
  if (!draft.isCategoryChosen) return strings.noCategoryYet;
  return draft.category?.displayName ?? strings.uncategorized;
}

String draftDateText(TransactionDraft draft) =>
    DateFormat.yMMMd(deviceLocale).format(draft.date);

Future<void> pickDraftDate(BuildContext context, TransactionDraft draft) async {
  final picked = await showDatePicker(
    context: context,
    initialDate: draft.date,
    firstDate: DateTime(2000),
    lastDate: DateTime(2100),
  );
  if (picked != null && context.mounted) draft.date = picked;
}
