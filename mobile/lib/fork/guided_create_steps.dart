import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';
import '../theme/sure_spacing.dart';
import 'amount_calculator.dart';
import 'calculator_input.dart';
import 'category_hierarchy.dart';
import 'category_picker_sheet.dart';
import 'category_source.dart';
import 'draft_fields.dart';
import 'form_sheet.dart';
import 'saving_sheet.dart';
import 'sheet_title.dart';
import 'strings/new_transaction_strings.dart';
import 'strings/transfer_strings.dart';
import 'transaction_color_block.dart';
import 'transaction_draft.dart';

enum TitleStepOutcome { next, transfer }

/// The first step of a new transaction. Completes with null when it is
/// dismissed. What was typed is in [draft] either way.
Future<TitleStepOutcome?> showTitleStep(
  BuildContext context,
  TransactionDraft draft, {
  required bool offersTransfer,
}) {
  return showFormSheet<TitleStepOutcome>(
    context,
    useSafeArea: true,
    builder: (context) => _TitleStep(draft: draft, offersTransfer: offersTransfer),
  );
}

/// Asks for a category, then for a subcategory if there are any. Completes with
/// false when one of both was dismissed. A chosen category is kept then.
Future<bool> askForCategory(
  BuildContext context,
  TransactionDraft draft,
  CategorySource source,
) async {
  final choice = await showCategoryPicker(
    context,
    categories: source.categories,
    source: source,
    selectedCategoryId: draft.category?.id,
    marksUncategorized: draft.isCategoryChosen,
    asksForSubcategory: false,
    titleAction: (_) => const _OpenFormButton(),
  );
  if (choice == null || !context.mounted) return false;
  final category = choice.category;
  // Those of the source can miss what was just created
  final categories = choice.categories;
  source.remember(categories);
  draft.chooseCategory(category);

  final hasSubcategories =
      category != null && subcategoriesOf(categories, category).isNotEmpty;
  if (!hasSubcategories) return true;

  final subcategoryChoice = await showSubcategoryPicker(
    context,
    parent: category,
    categories: categories,
    selectedCategoryId: category.id,
    titleAction: (_) => const _OpenFormButton(),
  );
  if (subcategoryChoice == null || !context.mounted) return false;
  draft.chooseCategory(subcategoryChoice.category);
  return true;
}

/// The last step, which saves the transaction. [save] completes with the reason
/// when that failed, and the step stays open. What was typed is in [draft] also
/// when the step is dismissed.
Future<void> showAmountStep(
  BuildContext context,
  TransactionDraft draft, {
  required Future<String?> Function() save,
}) {
  return showFormSheet<void>(
    context,
    useSafeArea: true,
    builder: (context) => _AmountStep(draft: draft, save: save),
  );
}

/// Leaves a step for the form below it.
class _OpenFormButton extends StatelessWidget {
  const _OpenFormButton();

  @override
  Widget build(BuildContext context) {
    final strings = NewTransactionStrings.of(context);
    return Tooltip(
      message: strings.openForm,
      child: TextButton.icon(
        icon: const Icon(Icons.edit_note),
        label: Text(strings.form),
        onPressed: () => Navigator.of(context).maybePop(),
      ),
    );
  }
}

class _TitleStep extends StatelessWidget {
  final TransactionDraft draft;
  final bool offersTransfer;

  const _TitleStep({required this.draft, required this.offersTransfer});

  void _finish(BuildContext context, TitleStepOutcome outcome) {
    // A second tap would close the form below
    final isOpen = ModalRoute.of(context)?.isCurrent ?? false;
    if (isOpen) Navigator.of(context).pop(outcome);
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final strings = NewTransactionStrings.of(context);

    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        SureSpacing.xl,
        0,
        SureSpacing.xl,
        SureSpacing.xl + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SheetTitle(l.transactionFormNewTitle, action: const _OpenFormButton()),
            DraftTitleField(
              draft: draft,
              onNext: () => _finish(context, TitleStepOutcome.next),
            ),
            const SizedBox(height: SureSpacing.xl),
            FilledButton(
              onPressed: () => _finish(context, TitleStepOutcome.next),
              child: Text(strings.next),
            ),
            if (offersTransfer) ...[
              const SizedBox(height: SureSpacing.md),
              TextButton.icon(
                icon: const Icon(Icons.swap_horiz),
                label: Text(TransferStrings.of(context).transferInstead),
                onPressed: () => _finish(context, TitleStepOutcome.transfer),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _AmountStep extends StatefulWidget {
  final TransactionDraft draft;
  final Future<String?> Function() save;

  const _AmountStep({required this.draft, required this.save});

  @override
  State<_AmountStep> createState() => _AmountStepState();
}

class _AmountStepState extends State<_AmountStep> with SavingSheet {
  TransactionDraft get _draft => widget.draft;

  void _saveWith(String amount) {
    if (isSaving) return;
    _draft.calculation = CalculatorInput.startingWith(amount);
    closeOnceSaved(widget.save);
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !isSaving,
      child: ListenableBuilder(
        listenable: _draft,
        builder: (context, _) => AmountCalculator(
          initialInput: _draft.calculation,
          currency: _draft.account.currency,
          needsPositive: true,
          confirmLabel: AppLocalizations.of(context).commonSave,
          isBusy: isSaving,
          failure: failure,
          onInputChanged: (input) => _draft.calculation = input,
          onConfirmed: _saveWith,
          displayBuilder: (context, display) =>
              AbsorbPointer(absorbing: isSaving, child: _surroundings(context, display)),
        ),
      ),
    );
  }

  Widget _surroundings(BuildContext context, Widget display) {
    const sides = EdgeInsets.symmetric(horizontal: SureSpacing.xl);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TransactionColorBlock(
          category: _draft.category,
          categoryName: draftCategoryName(context, _draft),
          onPickCategory: null,
          onEditAmount: null,
          tabs: DraftTypeTabs(draft: _draft),
          amount: display,
        ),
        const SizedBox(height: SureSpacing.xs),
        DraftAccountChips(draft: _draft, padding: sides),
        Padding(
          padding: sides,
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              ActionChip(
                avatar: const Icon(Icons.calendar_today, size: 18),
                label: Text(draftDateText(_draft)),
                tooltip: AppLocalizations.of(context).transactionFormDateLabel,
                onPressed: () => pickDraftDate(context, _draft),
              ),
              const _OpenFormButton(),
            ],
          ),
        ),
      ],
    );
  }
}
