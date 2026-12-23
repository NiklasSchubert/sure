import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../fork/busy.dart';
import '../fork/strings/transaction_edit_strings.dart';
import '../fork/system_bar_inset.dart';
import '../fork/transaction_deletion.dart';
import '../fork/transaction_duplicate_section.dart';
import '../fork/transaction_edit_saver.dart';
import '../fork/transaction_figures.dart';
import '../fork/transaction_figures_section.dart';
import '../fork/transaction_recurring_section.dart';
import '../fork/transaction_reporting_section.dart';
import '../fork/transaction_transfer_section.dart';
import '../fork/unsaved_edits_guard.dart';
import '../models/category.dart' as models;
import '../models/merchant.dart';
import '../models/offline_transaction.dart';
import '../models/transaction_tag.dart';
import '../providers/auth_provider.dart';
import '../providers/categories_provider.dart';
import '../providers/merchants_provider.dart';
import '../providers/tags_provider.dart';
import '../providers/transaction_splits_provider.dart';
import '../widgets/transaction_split_section.dart';
import '../l10n/app_localizations.dart';

enum _SplitLock { none, splitChild, pending }

class TransactionEditScreen extends StatefulWidget {
  final OfflineTransaction transaction;

  const TransactionEditScreen({super.key, required this.transaction});

  @override
  State<TransactionEditScreen> createState() => _TransactionEditScreenState();
}

class _TransactionEditScreenState extends State<TransactionEditScreen> {
  static const _maxNameLength = 255;
  static const _maxNotesLength = 2000;
  // Room under the last field for the floating save button to rest on
  static const _saveButtonClearance = 96.0;

  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameController;
  late final TextEditingController _notesController;
  String? _selectedCategoryId;
  String? _selectedMerchantId;
  late Set<String> _selectedTagIds;
  late final _figures = TransactionFigures.of(context, widget.transaction);
  late final _saver = TransactionEditSaver.of(context);
  bool _isSaving = false;
  bool _isSavingEdits = false; // fork: the user may leave meanwhile
  bool _isDeleting = false; // fork: locks the page like saving does

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: widget.transaction.name);
    _notesController = TextEditingController(
      text: widget.transaction.notes ?? '',
    );
    _selectedCategoryId = widget.transaction.categoryId;
    _selectedMerchantId = widget.transaction.merchantId;
    _selectedTagIds = widget.transaction.tagIds.toSet();
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadMetadata());
  }

  @override
  void dispose() {
    _nameController.dispose();
    _notesController.dispose();
    _figures.dispose();
    super.dispose();
  }

  Future<void> _loadMetadata() async {
    final authProvider = Provider.of<AuthProvider>(context, listen: false);
    final categoriesProvider = Provider.of<CategoriesProvider>(
      context,
      listen: false,
    );
    final merchantsProvider = Provider.of<MerchantsProvider>(
      context,
      listen: false,
    );
    final tagsProvider = Provider.of<TagsProvider>(context, listen: false);
    final accessToken = await authProvider.getValidAccessToken();
    if (accessToken == null || !mounted) return;

    try {
      await Future.wait([
        categoriesProvider.fetchCategories(accessToken: accessToken),
        merchantsProvider.fetchMerchants(accessToken: accessToken),
        tagsProvider.fetchTags(accessToken: accessToken),
      ]);
    } catch (_) {
      // Providers expose their own error state; avoid an uncaught async error.
    }
  }

  Future<void> _save() async {
    final l = AppLocalizations.of(context);
    final id = widget.transaction.id;
    if (_isSaving || id == null) return;
    if (!_formKey.currentState!.validate()) {
      // fork: the marked field can be scrolled away
      final reason = TransactionEditStrings.of(context).checkFields;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(reason)));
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

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(l.transactionEditSessionExpired),
          backgroundColor: Colors.red,
        ),
      );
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
        merchantId: _selectedMerchantId,
        tagIds: _selectedTagIds,
      ),
    );

    if (!mounted) return;

    setState(() {
      _isSaving = false;
      _isSavingEdits = false;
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
      _selectedMerchantId != widget.transaction.merchantId ||
      !setEquals(_selectedTagIds, widget.transaction.tagIds.toSet()) ||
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

  List<DropdownMenuItem<String?>> _categoryItems(
    List<models.Category> categories,
  ) {
    final l = AppLocalizations.of(context);
    final items = <DropdownMenuItem<String?>>[
      DropdownMenuItem<String?>(
        value: null,
        child: Text(l.transactionEditNoCategory),
      ),
    ];

    final hasCurrent = _selectedCategoryId == null ||
        categories.any((category) => category.id == _selectedCategoryId);
    if (!hasCurrent) {
      items.add(
        DropdownMenuItem<String?>(
          value: _selectedCategoryId,
          child: Text(widget.transaction.categoryName ?? l.transactionEditCurrentCategory),
        ),
      );
    }

    items.addAll(
      categories.map((category) {
        return DropdownMenuItem<String?>(
          value: category.id,
          child: Text(category.displayName),
        );
      }),
    );

    return items;
  }

  List<DropdownMenuItem<String?>> _merchantItems(List<Merchant> merchants) {
    final l = AppLocalizations.of(context);
    final items = <DropdownMenuItem<String?>>[
      DropdownMenuItem<String?>(
        value: null,
        child: Text(l.transactionEditNoMerchant),
      ),
    ];

    final hasCurrent = _selectedMerchantId == null ||
        merchants.any((merchant) => merchant.id == _selectedMerchantId);
    if (!hasCurrent) {
      items.add(
        DropdownMenuItem<String?>(
          value: _selectedMerchantId,
          child: Text(widget.transaction.merchantName ?? l.transactionEditCurrentMerchant),
        ),
      );
    }

    items.addAll(
      merchants.map((merchant) {
        return DropdownMenuItem<String?>(
          value: merchant.id,
          child: Text(merchant.name),
        );
      }),
    );

    return items;
  }

  Widget _buildTags(List<TransactionTag> tags, {required bool enabled}) {
    final l = AppLocalizations.of(context);
    if (tags.isEmpty && _selectedTagIds.isEmpty) {
      return Text(l.transactionEditNoTags);
    }

    final tagById = {for (final tag in tags) tag.id: tag};
    final combinedTags = [...tags];
    for (final selectedId in _selectedTagIds) {
      if (!tagById.containsKey(selectedId)) {
        final nameIndex = widget.transaction.tagIds.indexOf(selectedId);
        final fallbackName =
            nameIndex >= 0 && nameIndex < widget.transaction.tagNames.length
                ? widget.transaction.tagNames[nameIndex]
                : '';
        combinedTags.add(
          TransactionTag(
            id: selectedId,
            name: fallbackName.isNotEmpty ? fallbackName : l.transactionEditUnknownTag,
          ),
        );
      }
    }

    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: combinedTags.map((tag) {
        final selected = _selectedTagIds.contains(tag.id);
        return FilterChip(
          label: Text(tag.name),
          selected: selected,
          onSelected: enabled
              ? (value) {
                  setState(() {
                    if (value) {
                      _selectedTagIds.add(tag.id);
                    } else {
                      _selectedTagIds.remove(tag.id);
                    }
                  });
                }
              : null,
        );
      }).toList(),
    );
  }

  @override
  Widget build(BuildContext context) {
    return UnsavedEditsGuard(
      entries: [_nameController, _notesController, _figures, _figures.amountInput],
      hasUnsavedEdits: () => !_isSavingEdits && _hasEdits,
      child: _buildForm(context),
    );
  }

  Widget _buildForm(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final transactionId = widget.transaction.id;
    final splits = context.watch<TransactionSplitsProvider>();
    final isSynced = transactionId != null &&
        widget.transaction.syncStatus == SyncStatus.synced;
    final splitLock = _splitLockFrom(splits);
    final isSplitChild = splitLock == _SplitLock.splitChild;
    final splitStatusPending = isSynced && splitLock == _SplitLock.pending;
    final canEdit = isSynced && !splitStatusPending && !isSplitChild;

    final l = AppLocalizations.of(context);

    return Scaffold(
      appBar: AppBar(
        title: Text(l.transactionEditTitle),
        actions: [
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
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, _saveButtonClearance)
              .aboveSystemBar(context),
          children: [
            if (isSplitChild) ...[
              SplitNoticeBanner(
                text: l.splitChildEditLocked,
                icon: Icons.lock_outline,
              ),
              const SizedBox(height: 16),
            ] else if (splitStatusPending) ...[
              SplitNoticeBanner(text: l.splitStatusUnknownLocked),
              const SizedBox(height: 16),
            ] else if (!isSynced) ...[
              Card(
                color: colorScheme.errorContainer,
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(
                    l.transactionEditSyncedOnly,
                    style: TextStyle(color: colorScheme.onErrorContainer),
                  ),
                ),
              ),
              const SizedBox(height: 16),
            ],
            TextFormField(
              controller: _nameController,
              enabled: canEdit && !_isSaving,
              validator: _validateName,
              maxLength: _maxNameLength,
              decoration: InputDecoration(
                labelText: l.transactionEditNameLabel,
                prefixIcon: const Icon(Icons.label),
              ),
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _notesController,
              enabled: canEdit && !_isSaving,
              validator: _validateNotes,
              maxLength: _maxNotesLength,
              minLines: 2,
              maxLines: 4,
              decoration: InputDecoration(
                labelText: l.transactionEditNotesLabel,
                prefixIcon: const Icon(Icons.notes),
              ),
            ),
            const SizedBox(height: 16),
            TransactionFiguresSection(
              key: const ValueKey('figures-section'),
              figures: _figures,
              isEditable: canEdit,
              isSaving: _isSaving,
            ),
            TransactionReportingSection(
              key: const ValueKey('reporting-section'),
              figures: _figures,
              isEditable: canEdit,
              isSaving: _isSaving,
              onSavingChanged: (isSaving) => setState(() => _isSaving = isSaving),
            ),
            const SizedBox(height: 16),
            Consumer<CategoriesProvider>(
              builder: (context, categoriesProvider, _) {
                return DropdownButtonFormField<String?>(
                  value: _selectedCategoryId,
                  style: Theme.of(context).textTheme.bodyLarge,
                  decoration: InputDecoration(
                    enabled: canEdit && !_isSaving,
                    labelText: l.transactionEditCategoryLabel,
                    prefixIcon: const Icon(Icons.category),
                    helperText: l.transactionEditCategoryHelper,
                  ),
                  isExpanded: true,
                  items: _categoryItems(categoriesProvider.categories),
                  onChanged: canEdit && !_isSaving
                      ? (value) => setState(() => _selectedCategoryId = value)
                      : null,
                );
              },
            ),
            const SizedBox(height: 16),
            Consumer<MerchantsProvider>(
              builder: (context, merchantsProvider, _) {
                return DropdownButtonFormField<String?>(
                  value: _selectedMerchantId,
                  style: Theme.of(context).textTheme.bodyLarge,
                  decoration: InputDecoration(
                    enabled: canEdit && !_isSaving,
                    labelText: l.transactionEditMerchantLabel,
                    prefixIcon: const Icon(Icons.storefront),
                    helperText: l.transactionEditMerchantHelper,
                  ),
                  isExpanded: true,
                  items: _merchantItems(merchantsProvider.merchants),
                  onChanged: canEdit && !_isSaving
                      ? (value) => setState(() => _selectedMerchantId = value)
                      : null,
                );
              },
            ),
            const SizedBox(height: 24),
            Text(l.transactionEditTagsLabel, style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            Consumer<TagsProvider>(
              builder: (context, tagsProvider, _) =>
                  _buildTags(tagsProvider.tags, enabled: canEdit && !_isSaving),
            ),
            const SizedBox(height: 24),
            TransactionSplitSection(
              // Keeps its state, and its lookup, when the banner above goes
              key: const ValueKey('split-section'),
              transaction: widget.transaction,
              hasUnsavedEdits: () => _hasUnsavedEdits,
              // After a split write the list behind this screen is reloading;
              // close when this transaction itself was replaced or removed.
              onChanged: (removed) {
                if (removed && mounted) Navigator.pop(context, true);
              },
            ),
            if (isSynced && !isSplitChild)
              TransactionDuplicateSection(
                key: const ValueKey('duplicate-section'),
                transaction: widget.transaction,
                onRemoved: () => Navigator.pop(context, true),
                isSaving: _isSaving,
                hasUnsavedEdits: () => _hasUnsavedEdits,
              ),
            if (isSynced && !isSplitChild && widget.transaction.splitParent != true) ...[
              const SizedBox(height: 16),
              TransactionTransferSection(
                key: const ValueKey('transfer-section'),
                transaction: widget.transaction,
                onTransferChanged: () => Navigator.pop(context, true),
                isSaving: _isSaving,
                hasUnsavedEdits: () => _hasUnsavedEdits,
              ),
            ],
            if (isSynced && !isSplitChild) ...[
              const SizedBox(height: 16),
              TransactionRecurringSection(
                key: const ValueKey('recurring-section'),
                transaction: widget.transaction,
                enabled: canEdit,
              ),
            ],
          ],
        ),
      ),
      floatingActionButtonLocation: FloatingActionButtonLocation.centerFloat,
      floatingActionButton: canEdit
          ? FloatingActionButton.extended(
              onPressed: _isSaving ? null : _save,
              icon: _isSaving && !_isDeleting
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.save),
              label: Text(_isSaving && !_isDeleting ? l.transactionEditSaving : l.commonSave),
            )
          : null,
    );
  }
}
