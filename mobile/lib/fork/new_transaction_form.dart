import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../l10n/app_localizations.dart';
import '../models/account.dart';
import '../providers/auth_provider.dart';
import '../providers/categories_provider.dart';
import '../providers/privacy_provider.dart';
import '../providers/transactions_provider.dart';
import '../services/connectivity_service.dart';
import '../services/log_service.dart';
import '../theme/sure_spacing.dart';
import '../utils/money_masker.dart';
import 'amount_calculator.dart';
import 'calculator_input.dart';
import 'category_picker_sheet.dart';
import 'category_source.dart';
import 'decimal_text.dart';
import 'draft_fields.dart';
import 'guided_create_steps.dart';
import 'recurring_form_fields.dart';
import 'saving_sheet.dart';
import 'strings/new_transaction_strings.dart';
import 'strings/transfer_strings.dart';
import 'snack_bars.dart';
import 'subcategory_chips.dart';
import 'system_bar_inset.dart';
import 'transaction_amount_text.dart';
import 'transaction_color_block.dart';
import 'transaction_draft.dart';
import 'transaction_figures.dart';
import 'transaction_label_fields.dart';
import 'unsaved_edits_guard.dart';

/// The content of a sheet that creates a transaction of [account]. Closes with
/// true once it is created.
class NewTransactionForm extends StatefulWidget {
  final Account account;

  /// What the form starts with. Null for an empty one.
  final TransactionTemplate? template;

  /// Leaves for a transfer instead. Null where none is offered.
  final VoidCallback? onTransfer;

  /// Whether to ask for one thing after the other first, on top of the form.
  final bool isGuided;

  const NewTransactionForm({
    super.key,
    required this.account,
    this.template,
    this.onTransfer,
    this.isGuided = false,
  });

  @override
  State<NewTransactionForm> createState() => _NewTransactionFormState();
}

class _NewTransactionFormState extends State<NewTransactionForm> {
  static const _logTag = 'NewTransactionForm';
  // What a field and the button need above the keyboard
  static const _minHeightWithButton = 260.0;

  late final _draft = TransactionDraft(widget.account, template: widget.template);
  late final _categorySource = CategorySource(context.read<CategoriesProvider>());
  bool _isSaving = false;
  bool _isSaved = false;
  String? _failure;

  @override
  void initState() {
    super.initState();
    unawaited(
      _categorySource.load(accessToken: context.read<AuthProvider>().getValidAccessToken),
    );
    if (widget.isGuided) WidgetsBinding.instance.addPostFrameCallback((_) => _guide());
  }

  @override
  void dispose() {
    _categorySource.dispose();
    _draft.dispose();
    super.dispose();
  }

  /// Goes through the steps until one is dismissed, which leaves the user on the
  /// form with everything entered so far.
  Future<void> _guide() async {
    final outcome = await showTitleStep(
      context,
      _draft,
      offersTransfer: widget.onTransfer != null,
    );
    if (outcome == TitleStepOutcome.transfer) widget.onTransfer?.call();
    if (outcome != TitleStepOutcome.next || !mounted) return;

    final isCategoryChosen = await askForCategory(context, _draft, _categorySource);
    if (!isCategoryChosen || !mounted) return;

    await showAmountStep(context, _draft, save: _save);
    if (_isSaved) _close();
  }

  void _close() {
    // A dismissed sheet stays mounted while it slides away
    final isOpen = mounted && (ModalRoute.of(context)?.isCurrent ?? true);
    if (isOpen) Navigator.of(context).pop(true);
  }

  Future<void> _pickCategory() async {
    final choice = await showCategoryPicker(
      context,
      categories: _categorySource.categories,
      selectedCategoryId: _draft.category?.id,
      marksUncategorized: _draft.isCategoryChosen,
      source: _categorySource,
    );
    if (choice == null || !mounted) return;
    _categorySource.remember(choice.categories);
    _draft.chooseCategory(choice.category);
  }

  Future<void> _enterAmount() async {
    final amount = await showAmountCalculator(
      context,
      initialInput: _draft.calculation,
      currency: _draft.currency,
      needsPositive: true,
      onInputChanged: (input) => _draft.calculation = input,
    );
    if (amount != null && mounted) _draft.calculation = CalculatorInput.startingWith(amount);
  }

  Future<void> _saveAndClose() async {
    if (_isSaving) return;
    await _save();
    if (_isSaved) _close();
  }

  /// Returns why the transaction was not created. The form says so too, or the
  /// page behind it once the form is gone.
  Future<String?> _save() async {
    final l = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final connectivity = context.read<ConnectivityService>();
    final route = ModalRoute.of(context);

    setState(() {
      _isSaving = true;
      _failure = null;
    });
    final failure = await _create(l);

    final isOpen = mounted && (route?.isActive ?? true);
    if (isOpen) {
      setState(() {
        _isSaving = false;
        _isSaved = failure == null;
        _failure = failure;
      });
    } else if (failure != null) {
      messenger.showError(failure);
    }
    if (failure != null) return failure;

    final created = connectivity.isOnline
        ? l.transactionFormCreateSuccessOnline
        : l.transactionFormCreateSuccessOffline;
    messenger.showSnackBar(SnackBar(content: Text(created)));
    return null;
  }

  Future<String?> _create(AppLocalizations l) async {
    final amount = _draft.amount;
    if (amount == null) return l.transactionFormAmountRequiredPrompt;

    final auth = context.read<AuthProvider>();
    final transactionsProvider = context.read<TransactionsProvider>();
    final account = _draft.account;
    final category = _draft.category;
    final labels = _draft.labels.value;
    final nature = _draft.nature;
    final date = toApiDate(_draft.date);
    final currency = _draft.currency;
    final notes = _draft.notes.text.trim();
    final name = NewTransactionStrings.of(context).nameOf(
      typed: _draft.title.text,
      merchant: labels.merchant?.name,
      nature: nature,
    );

    try {
      final accessToken = await auth.getValidAccessToken();
      if (accessToken == null) {
        if (mounted) unawaited(auth.logout());
        return l.transactionFormSessionExpired;
      }

      final isCreated = await transactionsProvider.createTransaction(
        accessToken: accessToken,
        accountId: account.id,
        name: name,
        date: date,
        amount: amount,
        currency: currency,
        nature: nature,
        notes: notes.isEmpty ? null : notes,
        categoryId: category?.id,
        categoryName: category?.name,
        merchantId: labels.merchant?.id,
        merchantName: labels.merchant?.name,
        tagIds: labels.tagIds,
        tagNames: labels.tagNames,
      );
      return isCreated ? null : l.transactionFormCreateFailed;
    } catch (e) {
      LogService.instance.error(_logTag, 'Creating failed with ${e.runtimeType}');
      return l.transactionFormCreateFailed;
    }
  }

  @override
  Widget build(BuildContext context) {
    return UnsavedEditsGuard(
      entries: [_draft.entries],
      hasUnsavedEdits: () => _draft.hasEntries,
      staysOpen: _isSaving,
      // Not a colored box, which would hide the ripples
      child: Material(
        color: Theme.of(context).scaffoldBackgroundColor,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        clipBehavior: Clip.antiAlias,
        child: DraggableScrollableSheet(
          initialChildSize: 0.9,
          minChildSize: 0.5,
          maxChildSize: 0.95,
          expand: false,
          builder: (context, scrollController) => ListenableBuilder(
            listenable: Listenable.merge([_draft, _categorySource]),
            builder: (context, _) => _content(context, scrollController),
          ),
        ),
      ),
    );
  }

  Widget _content(BuildContext context, ScrollController scrollController) {
    final keyboardHeight = MediaQuery.viewInsetsOf(context).bottom;
    final heightLeft = MediaQuery.sizeOf(context).height - keyboardHeight;
    final isKeyboardInTheWay = keyboardHeight > 0 && heightLeft < _minHeightWithButton;

    return Padding(
      padding: EdgeInsets.only(bottom: keyboardHeight),
      child: Column(
        children: [
          const _DragHandle(),
          Expanded(
            child: AbsorbPointer(
              absorbing: _isSaving,
              child: SingleChildScrollView(
                controller: scrollController,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [_header(context), _block(context), _fields(context)],
                ),
              ),
            ),
          ),
          if (!isKeyboardInTheWay)
            Padding(
              padding: const EdgeInsets.all(SureSpacing.xl).aboveSystemBar(context),
              child: SizedBox(width: double.infinity, child: _nextButton(context)),
            ),
        ],
      ),
    );
  }

  Widget _header(BuildContext context) {
    final l = AppLocalizations.of(context);
    final transferStrings = TransferStrings.of(context);
    final onTransfer = widget.onTransfer;

    return Padding(
      padding: const EdgeInsets.fromLTRB(SureSpacing.xl, 0, SureSpacing.xs, SureSpacing.md),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Semantics(
            header: true,
            child: Text(
              l.transactionFormNewTitle,
              style: Theme.of(context).textTheme.titleLarge,
            ),
          ),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (onTransfer != null)
                Tooltip(
                  message: transferStrings.transferInstead,
                  child: TextButton.icon(
                    icon: const Icon(Icons.swap_horiz),
                    label: Text(transferStrings.transfer),
                    onPressed: onTransfer,
                  ),
                ),
              IconButton(
                icon: const Icon(Icons.close),
                tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
                onPressed: () => Navigator.maybePop(context),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _block(BuildContext context) {
    final hidden = context.watch<PrivacyProvider>().hidden;
    final amount = _draft.amount;
    final currency = _draft.currency;

    return TransactionColorBlock(
      category: _draft.category,
      categoryName: draftCategoryName(context, _draft),
      onPickCategory: _pickCategory,
      onEditAmount: _enterAmount,
      tabs: DraftTypeTabs(draft: _draft),
      amount: amount == null
          ? TransactionAmountText(withCurrency('0', currency), isPlaceholder: true)
          : TransactionAmountText(
              MoneyMasker.mask(formatDecimalMoney(amount, currency), hidden: hidden),
            ),
    );
  }

  Widget _fields(BuildContext context) {
    final l = AppLocalizations.of(context);
    final strings = NewTransactionStrings.of(context);
    final category = _draft.category;
    final repeatsNotes = widget.template?.notes.isNotEmpty ?? false;
    const sides = EdgeInsets.symmetric(horizontal: SureSpacing.xl);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (category != null)
          SubcategoryChips(
            categories: _categorySource.categories,
            selected: category,
            onSelected: _draft.chooseCategory,
          ),
        const SizedBox(height: SureSpacing.xl),
        Padding(
          padding: sides,
          child: RecurringTapField(
            label: l.transactionFormDateLabel,
            text: draftDateText(_draft),
            leadingIcon: Icons.calendar_today,
            onTap: () => pickDraftDate(context, _draft),
          ),
        ),
        const SizedBox(height: SureSpacing.lg),
        Padding(
          padding: sides,
          child: Text(strings.account, style: Theme.of(context).textTheme.labelLarge),
        ),
        DraftAccountChips(draft: _draft, padding: sides),
        const SizedBox(height: SureSpacing.lg),
        Padding(
          padding: sides,
          child: Column(
            spacing: SureSpacing.xl,
            children: [
              DraftTitleField(draft: _draft),
              TransactionLabelFields(labels: _draft.labels),
              if (repeatsNotes)
                TextField(
                  controller: _draft.notes,
                  minLines: 1,
                  maxLines: 6,
                  decoration: InputDecoration(
                    labelText: l.transactionEditNotesLabel,
                    prefixIcon: const Icon(Icons.notes),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: SureSpacing.xl),
      ],
    );
  }

  /// Does what is missing, one step at a time, and saves in the end.
  Widget _nextButton(BuildContext context) {
    final strings = NewTransactionStrings.of(context);
    final (label, act) = switch (_draft.missingStep) {
      DraftStep.category => (strings.chooseCategory, _pickCategory),
      DraftStep.amount => (strings.enterAmount, _enterAmount),
      null => (AppLocalizations.of(context).commonSave, _saveAndClose),
    };
    return SheetSaveButton(label: label, isSaving: _isSaving, failure: _failure, onSave: act);
  }
}

class _DragHandle extends StatelessWidget {
  const _DragHandle();

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(top: 22, bottom: 8),
      width: 32,
      height: 4,
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.onSurfaceVariant,
        borderRadius: BorderRadius.circular(2),
      ),
    );
  }
}
