import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../fork/busy.dart';
import '../fork/category_avatar.dart';
import '../fork/category_picker_sheet.dart';
import '../fork/category_source.dart';
import '../fork/fold_away.dart';
import '../fork/form_page.dart';
import '../fork/managed_merchant.dart';
import '../fork/new_transaction_sheet.dart';
import '../fork/snack_bars.dart';
import '../fork/strings/pending_duplicate_strings.dart';
import '../fork/strings/transaction_edit_strings.dart';
import '../fork/strings/transfer_strings.dart';
import '../fork/subcategory_chips.dart';
import '../fork/system_bar_inset.dart';
import '../fork/transaction_deletion.dart';
import '../fork/transaction_details_section.dart';
import '../fork/transaction_draft.dart';
import '../fork/transaction_duplicate_section.dart';
import '../fork/transaction_edit_saver.dart';
import '../fork/transaction_figures.dart';
import '../fork/transaction_figures_section.dart';
import '../fork/transaction_label_fields.dart';
import '../fork/transaction_meta_store.dart';
import '../fork/transaction_merchant_match_section.dart';
import '../fork/transaction_recurring_section.dart';
import '../fork/transaction_reporting_section.dart';
import '../fork/transaction_transfer_section.dart';
import '../fork/unsaved_edits_guard.dart';
import '../models/account.dart';
import '../models/category.dart' as models;
import '../models/offline_transaction.dart';
import '../providers/accounts_provider.dart';
import '../providers/auth_provider.dart';
import '../providers/categories_provider.dart';
import '../providers/transaction_splits_provider.dart';
import '../widgets/transaction_split_section.dart';
import '../l10n/app_localizations.dart';

enum _SplitLock { none, splitChild, pending }

/// Where on the page a section belongs: above the fields when it asks for a
/// decision, below them, or folded away.
enum _Place { notice, details, more }

class TransactionEditScreen extends StatefulWidget {
  final OfflineTransaction transaction;

  const TransactionEditScreen({super.key, required this.transaction});

  @override
  State<TransactionEditScreen> createState() => _TransactionEditScreenState();
}

class _TransactionEditScreenState extends State<TransactionEditScreen> {
  static const _maxNameLength = 255;
  static const _maxNotesLength = 2000;
  // What the app bar, a field and the save button need above the keyboard
  static const _minHeightWithSaveButton = 260.0;

  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameController;
  late final TextEditingController _notesController;
  String? _selectedCategoryId;
  // Not in the list of categories yet when it was only just created
  models.Category? _pickedCategory;
  List<models.Category> _pickableCategories = const [];
  final _labels = ValueNotifier(const TransactionLabels());
  late final _figures = TransactionFigures.of(context, widget.transaction);
  late final _saver = TransactionEditSaver.of(context);
  bool _isSaving = false;
  bool _isSavingEdits = false; // fork: the user may leave meanwhile
  bool _isDeleting = false; // fork: locks the page like saving does
  // The server may hold what a failed save sent, so undoing it needs a save too
  bool _mayHaveSentChanges = false;
  bool _hasLabels = false;
  bool _showsMore = false;
  // Stays set when the transfer ends, for its section to say so
  late bool _wasTransfer = _meta.isConfirmedTransfer;

  TransactionMeta get _meta => TransactionMetaStore.instance.get(widget.transaction.id);

  late final _entries = [
    _nameController,
    _notesController,
    _labels,
    _figures,
  ];

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: widget.transaction.name);
    _notesController = TextEditingController(
      text: widget.transaction.notes ?? '',
    );
    _selectedCategoryId = widget.transaction.categoryId;
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadCategories());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // The names shown for unknown ones depend on the language
    if (!_hasLabels) _labels.value = _savedLabels();
    _hasLabels = true;
  }

  TransactionLabels _savedLabels() {
    final l = AppLocalizations.of(context);
    final transaction = widget.transaction;
    final merchantId = transaction.merchantId;
    final merchantName = transaction.merchantName ?? l.transactionEditCurrentMerchant;
    String tagNameAt(int index) {
      final name = transaction.tagNames.elementAtOrNull(index) ?? '';
      return name.isEmpty ? l.transactionEditUnknownTag : name;
    }

    return TransactionLabels(
      merchant: merchantId == null ? null : ManagedMerchant(id: merchantId, name: merchantName),
      tagNamesById: {
        for (final (index, id) in transaction.tagIds.indexed) id: tagNameAt(index),
      },
    );
  }

  @override
  void dispose() {
    _nameController.dispose();
    _notesController.dispose();
    _labels.dispose();
    _figures.dispose();
    super.dispose();
  }

  Future<void> _loadCategories() async {
    final authProvider = Provider.of<AuthProvider>(context, listen: false);
    final categoriesProvider = Provider.of<CategoriesProvider>(
      context,
      listen: false,
    );
    final accessToken = await authProvider.getValidAccessToken();
    if (accessToken == null || !mounted) return;
    await categoriesProvider.fetchCategories(accessToken: accessToken);
  }

  Future<void> _save() async {
    final l = AppLocalizations.of(context);
    final id = widget.transaction.id;
    if (_isSaving || id == null) return;
    // fork: scrolls to the first problem
    if (!validateInView(_formKey)) {
      final reason = TransactionEditStrings.of(context).checkFields;
      ScaffoldMessenger.of(context).showError(reason);
      return;
    }
    // Re-check: the API rejects direct edits to split children.
    final splits = Provider.of<TransactionSplitsProvider>(
      context,
      listen: false,
    );
    if (_splitLockFrom(splits) != _SplitLock.none) return;

    setState(() {
      _isSaving = true;
      _isSavingEdits = true;
    });

    final authProvider = Provider.of<AuthProvider>(context, listen: false);
    final saver = _saver;
    final accessToken = await authProvider.getValidAccessToken();

    if (accessToken == null) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showError(l.transactionEditSessionExpired);
      setState(() {
        _isSaving = false;
        _isSavingEdits = false;
      });
      return;
    }

    // Empty notes intentionally clear the server-side note.
    final notesText = _notesController.text.trim();

    final success = await saver.save(
      accessToken: accessToken,
      transaction: widget.transaction,
      edits: TransactionEdits(
        figures: _figures,
        name: _nameController.text.trim(),
        notes: notesText,
        categoryId: _selectedCategoryId,
        merchantId: _labels.value.merchant?.id,
        tagIds: _labels.value.tagIds.toSet(),
      ),
    );

    if (!mounted) return;

    setState(() {
      _isSaving = false;
      _isSavingEdits = false;
      _mayHaveSentChanges = saver.mayHaveSentChanges;
    });

    if (success) {
      saver.leavePage();
    }
  }

  /// Split children are owned by their parent's split: the API rejects
  /// direct edits to them, so only the split editor can change them. A row
  /// cached before the index flagged split children stays locked until its
  /// split lookup has answered.
  _SplitLock _splitLockFrom(TransactionSplitsProvider splits) {
    final id = widget.transaction.id;
    if (id == null) return _SplitLock.none;
    return switch (splits.splitChildStatus(widget.transaction)) {
      true => _SplitLock.splitChild,
      false => _SplitLock.none,
      null => splits.canEditAfterLookup(id) ? _SplitLock.none : _SplitLock.pending,
    };
  }

  bool get _hasUnsavedEdits => _isSaving || _hasEdits;

  bool get _hasEdits =>
      _nameController.text.trim() != widget.transaction.name.trim() ||
      _notesController.text.trim() != (widget.transaction.notes ?? '').trim() ||
      _selectedCategoryId != widget.transaction.categoryId ||
      _labels.value.merchant?.id != widget.transaction.merchantId ||
      !setEquals(_labels.value.tagIds.toSet(), widget.transaction.tagIds.toSet()) ||
      _figures.hasChanges;

  Future<void> _delete() async {
    if (_isSaving) return;
    final saver = _saver;
    final deleted = await confirmAndDeleteTransaction(
      context,
      widget.transaction,
      onWorkingChanged: (isDeleting) {
        if (mounted) setState(() => _isSaving = _isDeleting = isDeleting);
      },
    );
    if (deleted) saver.leavePage();
  }

  /// Starts from what is saved, like the web.
  Future<void> _duplicate(Account account) async {
    final transaction = widget.transaction;
    final categoryId = transaction.categoryId;
    final category = _categoriesFrom(context.read<CategoriesProvider>())
        .where((category) => category.id == categoryId)
        .firstOrNull;
    final unlistedCategory = categoryId == null
        ? null
        : models.Category(id: categoryId, name: transaction.categoryName ?? '');

    await showDuplicateTransactionSheet(
      context,
      account,
      TransactionTemplate(
        name: transaction.name,
        amount: exactAmountOf(transaction),
        currency: transaction.currency,
        isIncome: transaction.isIncome,
        category: category ?? unlistedCategory,
        labels: _savedLabels(),
        notes: transaction.notes ?? '',
      ),
    );
  }

  Account? _accountIn(AccountsProvider? provider) {
    final accounts = provider?.accounts ?? const <Account>[];
    return accounts.where((account) => account.id == widget.transaction.accountId).firstOrNull;
  }

  String? _validateName(String? value) {
    final l = AppLocalizations.of(context);
    if (value == null || value.trim().isEmpty) {
      return l.transactionEditNameRequired;
    }

    if (value.trim().length > _maxNameLength) {
      return l.transactionEditNameMaxLength(_maxNameLength);
    }

    if (_containsControlCharacter(value)) {
      return l.transactionEditNameInvalidChars;
    }

    return null;
  }

  String? _validateNotes(String? value) {
    final l = AppLocalizations.of(context);
    if (value == null || value.trim().isEmpty) {
      return null;
    }

    if (value.trim().length > _maxNotesLength) {
      return l.transactionEditNotesMaxLength(_maxNotesLength);
    }

    if (_containsControlCharacter(value, allowWhitespace: true)) {
      return l.transactionEditNotesInvalidChars;
    }

    return null;
  }

  bool _containsControlCharacter(
    String value, {
    bool allowWhitespace = false,
  }) {
    for (final codeUnit in value.codeUnits) {
      if (codeUnit == 127) return true;
      if (codeUnit < 32) {
        final allowedWhitespace = allowWhitespace &&
            (codeUnit == 9 || codeUnit == 10 || codeUnit == 13);
        if (!allowedWhitespace) return true;
      }
    }

    return false;
  }

  List<models.Category> _categoriesFrom(CategoriesProvider provider) =>
      knownCategories(provider, seen: _pickableCategories);

  models.Category? _selectedCategoryIn(List<models.Category> categories) {
    final id = _selectedCategoryId;
    if (id == null) return null;
    final listed = categories.where((category) => category.id == id).firstOrNull;
    return listed ?? (_pickedCategory?.id == id ? _pickedCategory : null);
  }

  String _categoryName(models.Category? selected) {
    if (selected != null) return selected.displayName;

    final l = AppLocalizations.of(context);
    if (_selectedCategoryId != null) {
      return widget.transaction.categoryName ?? l.transactionEditCurrentCategory;
    }
    return _meta.isTransfer
        ? TransactionEditStrings.of(context).transfer
        : l.transactionEditNoCategory;
  }

  void _selectCategory(models.Category? category) => setState(() {
        _selectedCategoryId = category?.id;
        _pickedCategory = category;
      });

  Future<void> _pickCategory() async {
    final choice = await showCategoryPicker(
      context,
      categories: _categoriesFrom(context.read<CategoriesProvider>()),
      selectedCategoryId: _selectedCategoryId,
    );
    if (choice == null || !mounted) return;
    _pickableCategories = choice.categories;
    _selectCategory(choice.category);
  }

  @override
  Widget build(BuildContext context) {
    return UnsavedEditsGuard(
      entries: _entries,
      hasUnsavedEdits: () => !_isSavingEdits && _hasEdits,
      child: _buildForm(context),
    );
  }

  Widget _buildForm(BuildContext context) {
    final splits = context.watch<TransactionSplitsProvider>();
    final isSynced = widget.transaction.id != null &&
        widget.transaction.syncStatus == SyncStatus.synced;
    final splitLock = _splitLockFrom(splits);
    final isSplitChild = splitLock == _SplitLock.splitChild;
    final canEdit = isSynced && splitLock == _SplitLock.none;
    final sections = _sections(
      splits,
      splitLock: splitLock,
      hasActions: isSynced && !isSplitChild,
      canEdit: canEdit,
    );
    List<Widget> sectionsAt(_Place place) =>
        sections.where((section) => section.place == place).toList();
    final moreActions = [
      for (final section in sections)
        if (section.place == _Place.more && section.isOffered) section.name,
    ];

    final l = AppLocalizations.of(context);
    final account = _accountIn(context.watch<AccountsProvider?>());
    final isTransfer = _meta.isTransfer || _meta.transferId != null;
    final canSave = canEdit && !_isKeyboardInTheWay;
    final entries = Listenable.merge(_entries);

    return Scaffold(
      appBar: AppBar(
        title: Text(l.transactionEditTitle),
        actions: [
          if (isSynced && !isTransfer && account != null)
            IconButton(
              tooltip: TransactionEditStrings.of(context).duplicate,
              icon: const Icon(Icons.copy_outlined),
              onPressed: _isSaving ? null : () => _duplicate(account),
            ),
          if (isSynced)
            IconButton(
              tooltip: l.commonDelete,
              icon: _isDeleting ? const BusySpinner() : const Icon(Icons.delete_outline),
              onPressed: _isSaving ? null : _delete,
            ),
        ],
      ),
      body: Form(
        key: _formKey,
        // Not a lazy list: every field has to be there to be validated, and
        // the split lookup runs in a section that may be folded away
        child: ListenableBuilder(
          listenable: entries,
          builder: (context, content) {
            // The button gets a strip of its own, so that it covers no field
            final hasSaveButton = canSave && _hasSomethingToSave;
            final buttonStrip =
                const EdgeInsets.only(bottom: floatingButtonClearance).aboveSystemBar(context);
            const endGap = EdgeInsets.only(bottom: 16);
            return Padding(
              padding: hasSaveButton ? buttonStrip : EdgeInsets.zero,
              child: SingleChildScrollView(
                padding: hasSaveButton ? endGap : endGap.aboveSystemBar(context),
                child: content,
              ),
            );
          },
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            // Keyed, as they keep their state when a section changes its place
            children: [
              KeyedSubtree(
                key: const ValueKey('figures-section'),
                child: _buildHead(canEdit: canEdit),
              ),
              if (_lockNotice(isSynced: isSynced, splitLock: splitLock) case final notice?)
                Padding(
                  key: const ValueKey('lock-notice'),
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                  child: notice,
                ),
              ...sectionsAt(_Place.notice),
              KeyedSubtree(
                key: const ValueKey('fields'),
                child: _buildFields(canEdit: canEdit),
              ),
              if (isSynced && widget.transaction.merchantId != null)
                TransactionMerchantMatchSection(
                  key: const ValueKey('merchant-match-section'),
                  transaction: widget.transaction,
                  hasUnsavedEdits: () => _hasUnsavedEdits,
                  isSaving: _isSaving,
                  onWorkingChanged: (isWorking) => setState(() => _isSaving = isWorking),
                  onMerchantChanged: () => Navigator.pop(context, true),
                ),
              Padding(
                key: const ValueKey('reporting-section'),
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: TransactionReportingSection(
                  figures: _figures,
                  isEditable: canEdit,
                  isSaving: _isSaving,
                  onSavingChanged: (isSaving) => setState(() => _isSaving = isSaving),
                ),
              ),
              if (isSynced)
                Padding(
                  key: const ValueKey('details-section'),
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: TransactionDetailsSection(
                    transaction: widget.transaction,
                    isSaving: _isSaving,
                    onSavingChanged: (isSaving) => setState(() => _isSaving = isSaving),
                  ),
                ),
              ...sectionsAt(_Place.details),
              if (moreActions.isNotEmpty)
                Padding(
                  key: const ValueKey('more'),
                  padding: const EdgeInsets.only(top: 16),
                  child: _buildMoreToggle(moreActions),
                ),
              ...sectionsAt(_Place.more),
            ],
          ),
        ),
      ),
      floatingActionButtonLocation: FloatingActionButtonLocation.centerFloat,
      floatingActionButton: canSave
          ? ListenableBuilder(
              listenable: entries,
              builder: (context, _) =>
                  _hasSomethingToSave ? _buildSaveButton(l) : const SizedBox.shrink(),
            )
          : null,
    );
  }

  Widget _buildHead({required bool canEdit}) {
    final l = AppLocalizations.of(context);
    final categories = _categoriesFrom(context.watch<CategoriesProvider>());
    final category = _selectedCategoryIn(categories);
    final isTransferWithoutCategory = _selectedCategoryId == null && _meta.isTransfer;
    final account = _accountIn(context.watch<AccountsProvider?>());

    return TransactionFiguresSection(
      figures: _figures,
      isEditable: canEdit,
      isSaving: _isSaving,
      category: category,
      categoryName: _categoryName(category),
      iconName: isTransferWithoutCategory ? TransferAvatar.iconName : null,
      onPickCategory: canEdit && !_isSaving ? _pickCategory : null,
      accountName: account?.name,
      onOriginChecked: _placeSectionsAgain,
      nameField: TextFormField(
        controller: _nameController,
        enabled: canEdit && !_isSaving,
        validator: _validateName,
        maxLength: _maxNameLength,
        buildCounter: _counterNearLimit,
        // Bank texts are long, but a line break is not allowed
        keyboardType: TextInputType.text,
        textInputAction: TextInputAction.done,
        inputFormatters: [FilteringTextInputFormatter.singleLineFormatter],
        minLines: 1,
        maxLines: 3,
        style: Theme.of(context).textTheme.titleLarge,
        decoration: InputDecoration(labelText: l.transactionEditNameLabel),
      ),
    );
  }

  Widget _buildFields({required bool canEdit}) {
    final l = AppLocalizations.of(context);
    final categories = _categoriesFrom(context.watch<CategoriesProvider>());
    final category = _selectedCategoryIn(categories);
    final isEnabled = canEdit && !_isSaving;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (canEdit && category != null)
          SubcategoryChips(
            categories: categories,
            selected: category,
            onSelected: isEnabled ? _selectCategory : null,
          ),
        Padding(
          key: const ValueKey('labels-and-notes'),
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
          child: Column(
            spacing: 16,
            children: [
              TransactionLabelFields(labels: _labels, isEnabled: isEnabled),
              TextFormField(
                controller: _notesController,
                enabled: isEnabled,
                validator: _validateNotes,
                maxLength: _maxNotesLength,
                buildCounter: _counterNearLimit,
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
      ],
    );
  }

  /// Why nothing on the page can be edited.
  Widget? _lockNotice({required bool isSynced, required _SplitLock splitLock}) {
    final l = AppLocalizations.of(context);
    if (splitLock == _SplitLock.splitChild) {
      return SplitNoticeBanner(text: l.splitChildEditLocked, icon: Icons.lock_outline);
    }
    if (!isSynced) {
      return SplitNoticeBanner(text: l.transactionEditSyncedOnly, icon: Icons.cloud_off);
    }
    return splitLock == _SplitLock.pending
        ? SplitNoticeBanner(text: l.splitStatusUnknownLocked)
        : null;
  }

  List<_PlacedSection> _sections(
    TransactionSplitsProvider splits, {
    required _SplitLock splitLock,
    required bool hasActions,
    required bool canEdit,
  }) {
    final strings = TransactionEditStrings.of(context);
    final transaction = widget.transaction;
    final id = transaction.id;
    final meta = _meta;
    final isSplitKnown =
        id != null && (!splits.needsSplitLookup(transaction) || splits.isSplitStatusKnown(id));
    final canBeSplit = isSplitKnown && splits.splitFor(id) == null;

    _Place placeOfSplit() {
      if (splitLock == _SplitLock.pending) return _Place.notice;
      return canBeSplit ? _Place.more : _Place.details;
    }

    _Place placeOfTransfer() {
      if (_wasTransfer) return _Place.details;
      return TransactionTransferSection.asksAbout(meta) ? _Place.notice : _Place.more;
    }

    return [
      if (id != null)
        _PlacedSection(
          key: const ValueKey('split-section'),
          name: strings.split,
          place: placeOfSplit(),
          isOffered: !canBeSplit || TransactionSplitSection.canSplit(meta),
          isUnfolded: _showsMore,
          child: TransactionSplitSection(
            transaction: transaction,
            hasUnsavedEdits: () => _hasUnsavedEdits,
            // After a split write the list behind this screen is reloading;
            // close when this transaction itself was replaced or removed.
            onChanged: (removed) {
              if (removed && mounted) Navigator.pop(context, true);
            },
          ),
        ),
      if (hasActions)
        _PlacedSection(
          key: const ValueKey('duplicate-section'),
          name: PendingDuplicateStrings.of(context).findBooking,
          place: meta.possibleDuplicate ? _Place.notice : _Place.more,
          isOffered: meta.possibleDuplicate || meta.pending,
          isUnfolded: _showsMore,
          child: TransactionDuplicateSection(
            transaction: transaction,
            onRemoved: () => Navigator.pop(context, true),
            onSuggestionResolved: _placeSectionsAgain,
            isSaving: _isSaving,
            hasUnsavedEdits: () => _hasUnsavedEdits,
          ),
        ),
      if (hasActions && transaction.splitParent != true)
        _PlacedSection(
          key: const ValueKey('transfer-section'),
          name: TransferStrings.of(context).matchTransfer,
          place: placeOfTransfer(),
          isOffered: _wasTransfer || TransactionTransferSection.canBecomeTransfer(meta),
          isUnfolded: _showsMore,
          child: TransactionTransferSection(
            transaction: transaction,
            onTransferChanged: () => Navigator.pop(context, true),
            onHintDismissed: _placeSectionsAgain,
            isSaving: _isSaving,
            hasUnsavedEdits: () => _hasUnsavedEdits,
          ),
        ),
      if (hasActions)
        _PlacedSection(
          key: const ValueKey('recurring-section'),
          name: strings.recurring,
          place: _Place.more,
          isOffered: TransactionRecurringSection.isOfferedFor(meta),
          isUnfolded: _showsMore,
          child: TransactionRecurringSection(transaction: transaction, enabled: canEdit),
        ),
    ];
  }

  void _placeSectionsAgain() {
    if (!mounted) return;
    setState(() => _wasTransfer = _wasTransfer || _meta.isConfirmedTransfer);
  }

  Widget _buildMoreToggle(List<String> actions) {
    return Semantics(
      expanded: _showsMore,
      child: ListTile(
        title: Text(TransactionEditStrings.of(context).more),
        subtitle: Text(actions.join(' · ')),
        trailing: AnimatedRotation(
          turns: _showsMore ? 0.5 : 0,
          duration: FoldAway.durationOf(context),
          child: const Icon(Icons.expand_more),
        ),
        onTap: () => setState(() => _showsMore = !_showsMore),
      ),
    );
  }

  bool get _hasSomethingToSave => _hasEdits || _isSavingEdits || _mayHaveSentChanges;

  /// Whether a phone on its side leaves no room for the button and a field
  /// above the keyboard. The button comes back once the keyboard closes.
  bool get _isKeyboardInTheWay {
    final keyboardHeight = MediaQuery.viewInsetsOf(context).bottom;
    final heightLeft = MediaQuery.sizeOf(context).height - keyboardHeight;
    return keyboardHeight > 0 && heightLeft < _minHeightWithSaveButton;
  }

  Widget _buildSaveButton(AppLocalizations l) {
    return FloatingActionButton.extended(
      onPressed: _isSaving ? null : _save,
      icon: _isSavingEdits ? const BusySpinner() : const Icon(Icons.save),
      label: Text(_isSavingEdits ? l.transactionEditSaving : l.commonSave),
    );
  }
}

/// A section that stays mounted while it is folded away or not offered.
class _PlacedSection extends StatelessWidget {
  /// Listed under "More" while it is folded away.
  final String name;
  final _Place place;

  /// False when the section has nothing to show.
  final bool isOffered;

  /// Whether "More" is open.
  final bool isUnfolded;
  final Widget child;

  const _PlacedSection({
    super.key,
    required this.name,
    required this.place,
    required this.isOffered,
    required this.isUnfolded,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    return Visibility(
      visible: isOffered,
      maintainState: true,
      child: FoldAway(
        isFoldable: place == _Place.more,
        isUnfolded: place != _Place.more || isUnfolded,
        child: Padding(padding: const EdgeInsets.fromLTRB(16, 16, 16, 0), child: child),
      ),
    );
  }
}

/// Says nothing while there is plenty of room left.
Widget? _counterNearLimit(
  BuildContext context, {
  required int currentLength,
  required bool isFocused,
  required int? maxLength,
}) {
  const nearLimit = 0.9;
  final isNearLimit = maxLength != null && currentLength >= maxLength * nearLimit;
  return isNearLimit ? Text('$currentLength/$maxLength') : null;
}
