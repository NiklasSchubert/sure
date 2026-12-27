import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../models/account.dart';
import '../models/category.dart' as models;
import '../models/offline_transaction.dart';
import '../providers/accounts_provider.dart';
import '../providers/auth_provider.dart';
import '../providers/categories_provider.dart';
import '../providers/tags_provider.dart';
import '../providers/transactions_provider.dart';
import '../screens/transaction_edit_screen.dart';
import '../services/offline_storage_service.dart';
import 'account_manage_screen.dart';
import 'account_overview.dart';
import 'bank_sync_controller.dart';
import 'bank_sync_scope.dart';
import 'bulk_fields_sheet.dart';
import 'bulk_transaction_edit.dart';
import 'busy.dart';
import 'category_cache.dart';
import 'category_picker_sheet.dart';
import 'device_locale.dart';
import 'downloaded_accounts.dart';
import 'failed_upload.dart';
import 'listed_transactions.dart';
import 'memo.dart';
import 'merchant_cache.dart';
import 'merchant_edit_service.dart';
import 'merchant_logo.dart';
import 'new_transaction_sheet.dart';
import 'not_downloaded_view.dart';
import 'quick_categorize_screen.dart';
import 'strings/category_strings.dart';
import 'strings/managed_account_strings.dart';
import 'strings/quick_categorize_strings.dart';
import 'strings/transaction_strings.dart';
import 'strings/upstream_texts.dart';
import 'snack_bars.dart';
import 'sync_banner.dart';
import 'sync_banner_controller.dart';
import 'sync_status.dart';
import 'tag_cache.dart';
import 'transaction_deletion.dart';
import 'transaction_filter.dart';
import 'transaction_filter_sheet.dart';
import 'transaction_list.dart';
import 'transaction_meta_store.dart';
import 'transactions_app_bar.dart';

/// One tab per month, like Cashew's transactions page, reading the offline
/// cache so it works without a connection. Given an [account], it lists only
/// that account's transactions under its balance.
class TransactionsTabScreen extends StatefulWidget {
  final Account? account;
  final OfflineStorageService? storage;
  final TransactionFilter initialFilter;

  const TransactionsTabScreen({
    super.key,
    this.account,
    this.storage,
    this.initialFilter = TransactionFilter.none,
  });

  @override
  State<TransactionsTabScreen> createState() => _TransactionsTabScreenState();
}

class _TransactionsTabScreenState extends State<TransactionsTabScreen> {
  late final _storage = widget.storage ?? OfflineStorageService();
  final _metaStore = TransactionMetaStore.instance;
  final _categoryCache = CategoryCache.instance;
  final _merchantCache = MerchantCache.instance;
  final _downloadedAccounts = DownloadedAccounts.instance;
  final _merchantService = MerchantEditService();
  final _searchController = TextEditingController();
  final _searchFocus = FocusNode();
  late final TransactionsProvider _transactionsProvider;
  late final CategoriesProvider _categoriesProvider;
  late final BankSyncController _bankSync;
  DateTime? _bankSyncedAt;

  final _listed = Memo<ListedTransactions>();
  final _months = Memo<List<DateTime>>();
  final _monthTabs = Memo<TabBar>();
  final _filterOptions = Memo<FilterOptions>();
  final _canCategorize = Memo<bool>();

  List<OfflineTransaction> _transactions = [];
  int? _readAtChange;
  bool _isOpening = true;
  bool _isSearching = false;
  String _query = '';
  late TransactionFilter _filter = widget.initialFilter;
  // Null while not selecting
  Set<String>? _selectedIds;
  SelectionAction? _runningAction;
  Set<String> _busyLocalIds = const {};

  @override
  void initState() {
    super.initState();
    _transactionsProvider = context.read<TransactionsProvider>();
    // The provider's own list is scoped to whichever account screen loaded last,
    // so this screen only uses it as a signal that the cache changed.
    _transactionsProvider.addListener(_onCacheMayHaveChanged);
    _categoriesProvider = context.read<CategoriesProvider>();
    _categoriesProvider.addListener(_onCategoriesChanged);
    _bankSync = context.read<BankSyncController>();
    _bankSyncedAt = _bankSync.lastSyncedAt;
    _bankSync.addListener(_onBankSyncChanged);
    _downloadedAccounts.addListener(_onDownloadedAccountsChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) => _initialLoad());
  }

  @override
  void dispose() {
    _transactionsProvider.removeListener(_onCacheMayHaveChanged);
    _categoriesProvider.removeListener(_onCategoriesChanged);
    _bankSync.removeListener(_onBankSyncChanged);
    _downloadedAccounts.removeListener(_onDownloadedAccountsChanged);
    _searchController.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  Future<void> _initialLoad() async {
    await Future.wait([
      _metaStore.load(),
      _categoryCache.load(),
      _merchantCache.load(),
      _downloadedAccounts.load(),
    ]);
    await _reloadFromCache();
    await _loadCategories();
    final isAccountScreen = widget.account != null;
    final needsDownload = _transactions.isEmpty || !_isDownloaded;
    if (needsDownload || isAccountScreen) {
      await _pullFromSure(forceSync: needsDownload);
    }
    if (mounted) setState(() => _isOpening = false);
  }

  bool get _isDownloaded => _downloadedAccounts.covers(widget.account?.id);

  void _onDownloadedAccountsChanged() => setState(() {});

  void _onCacheMayHaveChanged() {
    if (_transactionsProvider.isLoading) return;
    _reloadFromCache();
  }

  void _onBankSyncChanged() {
    final syncedAt = _bankSync.lastSyncedAt;
    if (syncedAt == _bankSyncedAt) return;
    _bankSyncedAt = syncedAt;
    _reloadFromCache();
    unawaited(_refreshMerchantLogos());
  }

  Future<void> _reloadFromCache() async {
    // Asked first, so that a change during the read leads to another one
    final changeCount = await _storage.changeCount();
    if (!mounted) return;
    final isUpToDate = changeCount != null && changeCount == _readAtChange;
    if (isUpToDate) {
      // What is kept beside the cache can still be new
      setState(() {});
      return;
    }

    final cached = await _storage.getTransactions(accountId: widget.account?.id);
    if (!mounted) return;
    setState(() {
      _readAtChange = changeCount;
      _transactions = cached;
      _filter = _filter.keepingTagsOf(cached);
    });
  }

  void _onCategoriesChanged() {
    _categoryCache.save(_categoriesProvider.categories);
    if (!_categoriesProvider.hasFetched) return;

    final existingIds = {for (final category in _categoryCache.categories) category.id};
    setState(() => _filter = _filter.keepingCategories(existingIds));
  }

  List<models.Category> _categoriesOrCached(List<models.Category> fromProvider) =>
      fromProvider.isNotEmpty ? fromProvider : _categoryCache.categories;

  Future<String?> _accessToken() async {
    final token = await context.read<AuthProvider>().getValidAccessToken();
    if (token == null && mounted) {
      ScaffoldMessenger.of(context).showError(TransactionStrings.of(context).signInAgain);
    }
    return token;
  }

  Future<void> _loadCategories() async {
    final token = await _accessToken();
    if (token == null) return;
    await _categoriesProvider.fetchCategories(accessToken: token);
    unawaited(_refreshMerchantLogos());
  }

  Future<void> _refreshMerchantLogos() async {
    if (!mounted) return;
    final token = await context.read<AuthProvider>().getValidAccessToken();
    if (token == null) return;
    await _merchantCache.refresh(() => _merchantService.fetchAll(accessToken: token));
    await storeMerchantLogos(_merchantCache.merchants, accessToken: token);
  }

  Future<void> _refresh() => SyncBannerController.followIn(context, _refreshFromBank);

  Future<void> _refreshFromBank() async {
    final token = await _accessToken();
    if (token == null) return;
    // The bank can take longer than the user keeps the app open
    final isReachable = await _transactionsProvider.uploadPending(accessToken: token);
    if (!isReachable) return;

    final hasFreshBankData = await _bankSync.refresh();
    if (hasFreshBankData) return;
    await _pullFromSure();
    if (!mounted) return;
    final accounts = context.read<AccountsProvider>();
    if (accounts.hasLoadFailed) await accounts.fetchAccounts(accessToken: token, forceSync: true);
  }

  Future<void> _pullFromSure({bool forceSync = true}) async {
    final token = await _accessToken();
    if (token == null) return;
    await _transactionsProvider.fetchTransactions(
      accessToken: token,
      accountId: widget.account?.id,
      forceSync: forceSync,
    );
    await _reloadFromCache();
    if (forceSync) unawaited(_refreshMerchantLogos());
  }

  Future<void> _onRowTap(OfflineTransaction transaction) async {
    if (_selectedIds != null) {
      _toggleSelected(transaction);
      return;
    }
    if (transaction.syncStatus == SyncStatus.pending) {
      await confirmAndUndoPendingTransaction(context, transaction);
    } else if (isFailedUpload(transaction)) {
      await resolveFailedUpload(
        context,
        transaction,
        onWorkingChanged: (isWorking) => _setBusy(transaction, isWorking),
      );
      await _reloadFromCache();
    }
  }

  void _toggleSearch() {
    setState(() {
      _isSearching = !_isSearching;
      _query = '';
      _searchController.clear();
    });
    if (_isSearching) _searchFocus.requestFocus();
  }

  void _endSelecting() => setState(() => _selectedIds = null);

  void _closeSelectionOrSearch() {
    if (_selectedIds != null) {
      _endSelecting();
    } else if (_isSearching) {
      _toggleSearch();
    }
  }

  void _setBusy(OfflineTransaction transaction, bool isBusy) {
    if (!mounted) return;
    final localId = transaction.localId;
    setState(() {
      _busyLocalIds =
          isBusy ? {..._busyLocalIds, localId} : _busyLocalIds.difference({localId});
    });
  }

  void _startSelecting(OfflineTransaction transaction) {
    setState(() => _selectedIds = {transaction.id!});
  }

  void _toggleSelected(OfflineTransaction transaction) {
    final selected = _selectedIds;
    final id = transaction.id;
    if (selected == null || id == null || _runningAction != null) return;

    final next = selected.contains(id) ? selected.difference({id}) : {...selected, id};
    setState(() => _selectedIds = next.isEmpty ? null : next);
  }

  List<OfflineTransaction> get _selectedTransactions {
    final selected = _selectedIds ?? const {};
    return _transactions.where((t) => selected.contains(t.id)).toList();
  }

  /// Shows [action] as running for as long as [change] says it works, and ends
  /// the selection when something was changed.
  Future<void> _changeSelected(
    SelectionAction action,
    Future<bool> Function(ValueChanged<bool> onWorkingChanged) change,
  ) async {
    if (_runningAction != null) return;
    final changed = await change((isWorking) {
      if (mounted) setState(() => _runningAction = isWorking ? action : null);
    });
    if (!changed || !mounted) return;
    setState(() => _selectedIds = null);
    await _reloadFromCache();
  }

  Future<void> _deleteSelected() => _changeSelected(
        SelectionAction.delete,
        (onWorkingChanged) => confirmAndDeleteTransactions(
          context,
          _selectedTransactions,
          onWorkingChanged: onWorkingChanged,
        ),
      );

  Future<void> _editFieldsOfSelected() async {
    final changed = await editFieldsOfTransactions(context, _selectedTransactions);
    if (!changed || !mounted) return;
    _endSelecting();
    await _reloadFromCache();
  }

  Future<void> _setCategoryOnSelected() => _changeSelected(
        SelectionAction.setCategory,
        (onWorkingChanged) => setCategoryOnTransactions(
          context,
          transactions: _selectedTransactions,
          categories: _categoriesOrCached(_categoriesProvider.categories),
          onWorkingChanged: onWorkingChanged,
        ),
      );

  Future<void> _setTagsOnSelected(Map<String, String> cachedTagNamesById) => _changeSelected(
        SelectionAction.setTags,
        (onWorkingChanged) => _pickAndSetTags(cachedTagNamesById, onWorkingChanged),
      );

  Future<bool> _pickAndSetTags(
    Map<String, String> cachedTagNamesById,
    ValueChanged<bool> onWorkingChanged,
  ) async {
    final tagsProvider = context.read<TagsProvider>();
    final isSignedIn = await tellingWork(onWorkingChanged, () async {
      final token = await _accessToken();
      if (token == null) return false;
      await tagsProvider.fetchTags(accessToken: token);
      await TagCache.instance.load();
      return true;
    });
    if (!isSignedIn || !mounted) return false;

    // Not fetched while a change to the tags is being published
    final tags = tagsProvider.hasFetched ? tagsProvider.tags : TagCache.instance.tags;
    return setTagsOnTransactions(
      context,
      transactions: _selectedTransactions,
      tagNamesById: {
        ...cachedTagNamesById,
        for (final tag in tags) tag.id: tag.name,
      },
      onWorkingChanged: onWorkingChanged,
    );
  }

  Future<void> _addTransaction(Account account) async {
    await showNewTransactionSheet(context, account);
    await _reloadFromCache();
  }

  Future<void> _changeCategory(OfflineTransaction transaction) async {
    final categories = _categoriesOrCached(_categoriesProvider.categories);
    final messenger = ScaffoldMessenger.of(context);
    final strings = CategoryStrings.of(context);
    final locale = Localizations.localeOf(context);

    final picked = await showCategoryPicker(
      context,
      categories: categories,
      selectedCategoryId: transaction.categoryId,
    );
    if (picked == null || picked.categoryId == transaction.categoryId) return;

    await tellingWork((isWorking) => _setBusy(transaction, isWorking), () async {
      final token = await _accessToken();
      if (token == null) return;

      final updated = await _transactionsProvider.updateTransaction(
        accessToken: token,
        transaction: transaction,
        categoryId: picked.categoryId,
        clearCategory: picked.categoryId == null,
      );
      if (!updated) {
        final reason = _transactionsProvider.error;
        messenger.showError(translatedTo(locale, reason ?? strings.changeFailed));
      }
      await _reloadFromCache();
    });
  }

  bool get _offersQuickCategorize {
    final isAccountScreen = widget.account != null;
    if (isAccountScreen) return false;
    return _canCategorize.of(
      [_transactions, _metaStore.revision],
      () => _transactions.any(
        (t) => t.isSynced && t.categoryId == null && _metaStore.get(t.id).countsTowardsTotals,
      ),
    );
  }

  void _openQuickCategorize() {
    Navigator.of(context).push(
      BankSyncScope.route<void>(context, (_) => const QuickCategorizeScreen()),
    );
  }

  Future<void> _manageAccount(Account account) async {
    final navigator = Navigator.of(context);
    final route = ModalRoute.of(context);
    final isDeleted = await openAccountManagement(context, account.id);
    if (isDeleted && (route?.isCurrent ?? false)) navigator.pop();
  }

  bool get _isFiltering => _query.trim().isNotEmpty || !_filter.isEmpty;

  FilterOptions _currentFilterOptions(List<models.Category> categories) {
    final accounts = context.read<AccountsProvider>().accounts;
    return _filterOptions.of(
      [_transactions, categories, accounts],
      () => _collectFilterOptions(categories, accounts),
    );
  }

  FilterOptions _collectFilterOptions(List<models.Category> categories, List<Account> accounts) {
    final tagNamesById = <String, String>{};
    for (final transaction in _transactions) {
      final names = transaction.tagNames;
      for (final (index, id) in transaction.tagIds.indexed) {
        final name = index < names.length ? names[index] : '';
        if (name.isNotEmpty) tagNamesById[id] = name;
      }
    }

    final isAccountScreen = widget.account != null;
    return FilterOptions(
      accountNamesById: {
        if (!isAccountScreen)
          for (final account in accounts) account.id: account.name,
      },
      categories: categories,
      tagNamesById: tagNamesById,
      amountCeiling: _transactions.map(transactionMagnitude).whereType<double>().fold(0, max),
    );
  }

  Future<void> _openFilters(FilterOptions options) async {
    final picked = await showTransactionFilterSheet(
      context,
      current: _filter,
      options: options,
    );
    if (picked == null || !mounted) return;
    // A tag can be gone since the sheet opened
    setState(() => _filter = picked.keepingTagsOf(_transactions));
  }

  @override
  Widget build(BuildContext context) {
    final strings = TransactionStrings.of(context);
    final categories =
        _categoriesOrCached(context.watch<CategoriesProvider>().categories);
    final categoriesById = {for (final c in categories) c.id: c};
    final listed = _listed.of(
      [_transactions, _metaStore.revision, categories, _filter, _query],
      () => ListedTransactions.from(
        _transactions,
        filter: _filter,
        query: _query,
        categoriesById: categoriesById,
        metaOf: _metaStore.get,
      ),
    );

    final now = DateTime.now();
    final currentMonth = DateTime(now.year, now.month);
    final months = _months.of(
      [_transactions, currentMonth],
      () => monthRangeOf(_transactions, currentMonth: currentMonth),
    );

    TransactionList listOf(List<OfflineTransaction> transactions, String emptyText) {
      return TransactionList(
        transactions: transactions,
        categoriesById: categoriesById,
        emptyText: emptyText,
        emptyView: _isDownloaded
            ? null
            : NotDownloadedView(isOpening: _isOpening, onLoad: _pullFromSure),
        onRefresh: _refresh,
        detailPageFor: (transaction) => TransactionEditScreen(transaction: transaction),
        onDetailClosed: _reloadFromCache,
        onTap: _onRowTap,
        onAvatarTap: _changeCategory,
        onLongPress: _startSelecting,
        selectedIds: _selectedIds,
        pairedTransferIds: listed.pairedIds,
        busyLocalIds: _busyLocalIds,
      );
    }

    // Kept, as Flutter builds the tabs of all months, also those out of sight
    final monthTabs = _monthTabs.of(
      [months, currentMonth, deviceLocale],
      () => TabBar(
        isScrollable: true,
        tabAlignment: TabAlignment.center,
        tabs: [for (final month in months) Tab(text: _monthLabel(month))],
      ),
    );
    final monthPages = TabBarView(
      children: [
        for (final month in months)
          listOf(listed.inMonth(month), strings.noTransactionsThisMonth),
      ],
    );

    // Search results span all months, so the month tabs give way to one list
    final list = _isFiltering ? listOf(listed.rows, strings.noMatchingTransactions) : monthPages;
    final account = _currentAccount();

    final page = DefaultTabController(
      // Rebuilt only when the month range grows, so a sync keeps the selected tab
      key: ValueKey(months.length),
      length: months.length,
      initialIndex: months.indexOf(currentMonth),
      child: Scaffold(
        appBar: _buildAppBar(monthTabs, categories, account),
        body: SafeArea(
          top: false,
          bottom: false,
          child: Column(
            children: [
              const SyncBanner(),
              if (account != null) AccountOverview(account: account),
              Expanded(child: list),
            ],
          ),
        ),
        floatingActionButton: account == null
            ? null
            : FloatingActionButton(
                onPressed: () => _addTransaction(account),
                child: const Icon(Icons.add),
              ),
      ),
    );
    final hasSomethingToClose = _selectedIds != null || _isSearching;
    return _BackInstead(
      // A running action goes on without the page
      isWanted: hasSomethingToClose && _runningAction == null,
      onBack: _closeSelectionOrSearch,
      child: page,
    );
  }

  PreferredSizeWidget _buildAppBar(
    PreferredSizeWidget monthTabs,
    List<models.Category> categories,
    Account? account,
  ) {
    final activeFilterCount = _filter.activeCount;
    final filterBar = _filter.isEmpty
        ? null
        : ActiveFilterBar(
            filter: _filter,
            options: _currentFilterOptions(categories),
            onClear: (group) => setState(() => _filter = _filter.clear(group)),
          );

    final selected = _selectedIds;
    if (selected != null) {
      return SelectionAppBar(
        selectedCount: selected.length,
        running: _runningAction,
        onCancel: _endSelecting,
        onSetCategory: _setCategoryOnSelected,
        onSetTags: () => _setTagsOnSelected(_currentFilterOptions(categories).tagNamesById),
        onEditFields: _editFieldsOfSelected,
        onDelete: _deleteSelected,
        bottom: _isFiltering ? filterBar : monthTabs,
      );
    }

    return TransactionsAppBar(
      title: account?.name,
      syncStatus: watchSyncStatusText(context),
      isSearching: _isSearching,
      searchController: _searchController,
      searchFocus: _searchFocus,
      onQueryChanged: (value) => setState(() => _query = value),
      onToggleSearch: _toggleSearch,
      monthTabs: monthTabs,
      showMonthTabs: !_isFiltering,
      filterBar: filterBar,
      menuEntries: [
        if (_offersQuickCategorize)
          (
            icon: Icons.playlist_add_check,
            label: QuickCategorizeStrings.of(context).title,
            onSelected: _openQuickCategorize,
          ),
        if (account != null)
          (
            icon: Icons.tune,
            label: ManagedAccountStrings.of(context).manageAccount,
            onSelected: () => _manageAccount(account),
          ),
      ],
      actions: [
        IconButton(
          tooltip: TransactionStrings.of(context).filters,
          icon: Badge.count(
            count: activeFilterCount,
            isLabelVisible: activeFilterCount > 0,
            child: const Icon(Icons.filter_list),
          ),
          onPressed: () => _openFilters(_currentFilterOptions(categories)),
        ),
      ],
    );
  }

  /// The account as it was loaded last, as its name and currency can change.
  Account? _currentAccount() {
    final opened = widget.account;
    if (opened == null) return null;
    final accounts = context.watch<AccountsProvider>().accounts;
    return accounts.where((account) => account.id == opened.id).firstOrNull ?? opened;
  }

  String _monthLabel(DateTime month) {
    final isThisYear = month.year == DateTime.now().year;
    final format = isThisYear ? DateFormat.MMMM(deviceLocale) : DateFormat.yMMM(deviceLocale);
    return format.format(month);
  }
}

/// Has back call [onBack] instead of leaving, while that [isWanted]. A widget of its
/// own, so that changing the tab does not rebuild the page.
class _BackInstead extends StatelessWidget {
  final bool isWanted;
  final VoidCallback onBack;
  final Widget child;

  const _BackInstead({required this.isWanted, required this.onBack, required this.child});

  @override
  Widget build(BuildContext context) {
    // The tabs stay mounted out of sight, where back is not meant for them
    final takesBack = isWanted && Visibility.of(context);
    return PopScope(
      canPop: !takesBack,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && takesBack) onBack();
      },
      child: child,
    );
  }
}
