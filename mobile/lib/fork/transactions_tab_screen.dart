import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../models/category.dart' as models;
import '../models/offline_transaction.dart';
import '../providers/accounts_provider.dart';
import '../providers/auth_provider.dart';
import '../providers/categories_provider.dart';
import '../providers/privacy_provider.dart';
import '../providers/transactions_provider.dart';
import '../screens/transaction_edit_screen.dart';
import '../services/offline_storage_service.dart';
import '../theme/sure_colors.dart';
import '../theme/sure_tokens.dart';
import '../utils/money_masker.dart';
import '../widgets/money_text.dart';
import '../widgets/sync_status_badge.dart';
import 'bank_sync_controller.dart';
import 'category_avatar.dart';
import 'category_cache.dart';
import 'category_picker_sheet.dart';
import 'fork_strings.dart';
import 'recurring_service.dart';
import 'transaction_filter.dart';
import 'transaction_filter_sheet.dart';
import 'transaction_meta_store.dart';
import 'transaction_subtitle.dart';
import 'transactions_app_bar.dart';
import 'transfer_pairs.dart';

/// One tab per month, like Cashew's transactions page, reading the whole offline
/// cache so it works without a connection.
class TransactionsTabScreen extends StatefulWidget {
  const TransactionsTabScreen({super.key});

  @override
  State<TransactionsTabScreen> createState() => _TransactionsTabScreenState();
}

class _TransactionsTabScreenState extends State<TransactionsTabScreen> {
  final _storage = OfflineStorageService();
  final _metaStore = TransactionMetaStore.instance;
  final _categoryCache = CategoryCache.instance;
  final _searchController = TextEditingController();
  final _recurringService = RecurringService();
  late final TransactionsProvider _transactionsProvider;
  late final CategoriesProvider _categoriesProvider;
  late final BankSyncController _bankSync;
  DateTime? _bankSyncedAt;

  List<OfflineTransaction> _transactions = [];
  bool _isSearching = false;
  String _query = '';
  TransactionFilter _filter = TransactionFilter.none;

  @override
  void initState() {
    super.initState();
    _transactionsProvider = context.read<TransactionsProvider>();
    // The provider's own list is scoped to whichever account screen loaded last,
    // so this screen only uses it as a signal that the cache changed.
    _transactionsProvider.addListener(_onCacheMayHaveChanged);
    _categoriesProvider = context.read<CategoriesProvider>();
    _categoriesProvider.addListener(_cacheCategories);
    _bankSync = context.read<BankSyncController>();
    _bankSyncedAt = _bankSync.lastSyncedAt;
    _bankSync.addListener(_onBankSyncChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) => _initialLoad());
  }

  @override
  void dispose() {
    _transactionsProvider.removeListener(_onCacheMayHaveChanged);
    _categoriesProvider.removeListener(_cacheCategories);
    _bankSync.removeListener(_onBankSyncChanged);
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _initialLoad() async {
    await _metaStore.load();
    await _categoryCache.load();
    await _reloadFromCache();
    await _loadCategories();
    if (_transactions.isEmpty) {
      await _pullFromSure();
    }
  }

  void _onCacheMayHaveChanged() {
    if (_transactionsProvider.isLoading) return;
    _reloadFromCache();
  }

  void _onBankSyncChanged() {
    final syncedAt = _bankSync.lastSyncedAt;
    if (syncedAt == _bankSyncedAt) return;
    _bankSyncedAt = syncedAt;
    _reloadFromCache();
  }

  Future<void> _reloadFromCache() async {
    final cached = await _storage.getTransactions();
    if (!mounted) return;
    setState(() => _transactions = cached);
  }

  void _cacheCategories() => _categoryCache.save(_categoriesProvider.categories);

  List<models.Category> _categoriesOrCached(List<models.Category> fromProvider) =>
      fromProvider.isNotEmpty ? fromProvider : _categoryCache.categories;

  Future<String?> _accessToken() async {
    final token = await context.read<AuthProvider>().getValidAccessToken();
    if (token == null && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text(ForkStrings.signInAgain)),
      );
    }
    return token;
  }

  Future<void> _loadCategories() async {
    final token = await _accessToken();
    if (token == null) return;
    await _categoriesProvider.fetchCategories(accessToken: token);
  }

  Future<void> _refreshFromBank() async {
    final hasFreshBankData = await _bankSync.refresh();
    if (hasFreshBankData) return;
    await _pullFromSure();
  }

  Future<void> _pullFromSure() async {
    final token = await _accessToken();
    if (token == null) return;
    await _transactionsProvider.fetchTransactions(
      accessToken: token,
      forceSync: true,
    );
    await _reloadFromCache();
  }

  Future<void> _openEditor(OfflineTransaction transaction) async {
    await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => TransactionEditScreen(transaction: transaction),
      ),
    );
    await _reloadFromCache();
  }

  Future<void> _changeCategory(OfflineTransaction transaction) async {
    final categories = _categoriesOrCached(_categoriesProvider.categories);
    final messenger = ScaffoldMessenger.of(context);

    final picked = await showCategoryPicker(
      context,
      categories: categories,
      selectedCategoryId: transaction.categoryId,
    );
    if (picked == null || picked.categoryId == transaction.categoryId) return;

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
      messenger.showSnackBar(
        SnackBar(content: Text(reason ?? ForkStrings.categoryChangeFailed)),
      );
    }
    await _reloadFromCache();
  }

  Future<void> _showRowActions(OfflineTransaction transaction) async {
    final transactionId = transaction.id;
    if (transactionId == null) return;

    final wantsRecurring = await showModalBottomSheet<bool>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: ListTile(
          leading: const Icon(Icons.event_repeat),
          title: const Text(ForkStrings.markAsRecurring),
          onTap: () => Navigator.of(context).pop(true),
        ),
      ),
    );
    if (wantsRecurring != true || !mounted) return;

    final messenger = ScaffoldMessenger.of(context);
    final token = await _accessToken();
    if (token == null) return;

    final String message;
    try {
      final outcome = await _recurringService.markAsRecurring(
        accessToken: token,
        transactionId: transactionId,
      );
      message = switch (outcome) {
        MarkRecurringOutcome.created => ForkStrings.markedAsRecurring,
        MarkRecurringOutcome.alreadyRecurring => ForkStrings.alreadyRecurring,
        MarkRecurringOutcome.transactionNotFound => ForkStrings.transactionNotFound,
        MarkRecurringOutcome.unsupportedByServer => ForkStrings.markRecurringUnsupported,
      };
    } on RecurringApiException catch (e) {
      final reason = e.isUnauthorized ? ForkStrings.signInAgain : ForkStrings.markRecurringFailed;
      messenger.showSnackBar(SnackBar(content: Text(reason)));
      return;
    }
    messenger.showSnackBar(SnackBar(content: Text(message)));
  }

  bool get _isFiltering => _query.trim().isNotEmpty || !_filter.isEmpty;

  List<OfflineTransaction> _visibleTransactions(
    Map<String, models.Category> categoriesById,
  ) {
    final needle = _query.trim().toLowerCase();

    bool matches(OfflineTransaction t) {
      final isDeleting = t.syncStatus == SyncStatus.pendingDelete;
      if (isDeleting) return false;

      final passesFilter = _filter.matches(
        t,
        meta: _metaStore.get(t.id),
        categoriesById: categoriesById,
      );
      if (!passesFilter) return false;
      if (needle.isEmpty) return true;

      final categoryName =
          categoriesById[t.categoryId]?.displayName ?? t.categoryName ?? '';
      final haystack = [t.name, t.merchantName, t.notes, categoryName]
          .whereType<String>()
          .join(' ')
          .toLowerCase();
      return haystack.contains(needle);
    }

    final visible = _transactions.where(matches).toList()
      ..sort((a, b) => b.date.compareTo(a.date));
    return collapseTransferPairs(visible, _metaStore.get);
  }

  FilterOptions _filterOptions(List<models.Category> categories) {
    final accounts = context.read<AccountsProvider>().accounts;
    final tagNamesById = <String, String>{};
    for (final transaction in _transactions) {
      final names = transaction.tagNames;
      for (final (index, id) in transaction.tagIds.indexed) {
        final name = index < names.length ? names[index] : '';
        if (name.isNotEmpty) tagNamesById[id] = name;
      }
    }

    return FilterOptions(
      accountNamesById: {for (final account in accounts) account.id: account.name},
      categories: categories,
      tagNamesById: tagNamesById,
    );
  }

  Future<void> _openFilters(FilterOptions options) async {
    final picked = await showTransactionFilterSheet(
      context,
      current: _filter,
      options: options,
    );
    if (picked == null || !mounted) return;
    setState(() => _filter = picked);
  }

  List<DateTime> _monthRange(List<OfflineTransaction> transactions) {
    final now = DateTime.now();
    final currentMonth = DateTime(now.year, now.month);
    final months = transactions
        .map((t) => DateTime.tryParse(t.date))
        .whereType<DateTime>()
        .map((d) => DateTime(d.year, d.month))
        .toList();

    var first = currentMonth;
    var last = currentMonth;
    for (final month in months) {
      if (month.isBefore(first)) first = month;
      if (month.isAfter(last)) last = month;
    }

    return [
      for (var m = first; !m.isAfter(last); m = DateTime(m.year, m.month + 1)) m,
    ];
  }

  @override
  Widget build(BuildContext context) {
    final categories =
        _categoriesOrCached(context.watch<CategoriesProvider>().categories);
    final categoriesById = {for (final c in categories) c.id: c};
    final visible = _visibleTransactions(categoriesById);
    final filterOptions = _filterOptions(categories);

    final months = _monthRange(_transactions);
    final now = DateTime.now();
    final currentMonthIndex = months.indexOf(DateTime(now.year, now.month));

    _TransactionList listOf(List<OfflineTransaction> transactions, String emptyText) {
      return _TransactionList(
        transactions: transactions,
        categoriesById: categoriesById,
        emptyText: emptyText,
        onRefresh: _refreshFromBank,
        onTap: _openEditor,
        onAvatarTap: _changeCategory,
        onLongPress: _showRowActions,
      );
    }

    final monthTabs = TabBar(
      isScrollable: true,
      tabAlignment: TabAlignment.center,
      tabs: [for (final month in months) Tab(text: _monthLabel(month))],
    );
    final monthPages = TabBarView(
      children: [
        for (final month in months)
          listOf(
            visible.where((t) => _isInMonth(t.date, month)).toList(),
            ForkStrings.noTransactionsThisMonth,
          ),
      ],
    );

    // Search results span all months, so the month tabs give way to one list
    return DefaultTabController(
      // Rebuilt only when the month range grows, so a sync keeps the selected tab
      key: ValueKey(months.length),
      length: months.length,
      initialIndex: currentMonthIndex,
      child: Scaffold(
        appBar: _buildAppBar(monthTabs, filterOptions),
        body: _isFiltering
            ? listOf(visible, ForkStrings.noMatchingTransactions)
            : monthPages,
      ),
    );
  }

  PreferredSizeWidget _buildAppBar(
    PreferredSizeWidget monthTabs,
    FilterOptions filterOptions,
  ) {
    final activeFilterCount = _filter.activeCount;
    final filterBar = _filter.isEmpty
        ? null
        : ActiveFilterBar(
            filter: _filter,
            options: filterOptions,
            onClear: (group) => setState(() => _filter = _filter.clear(group)),
          );

    return TransactionsAppBar(
      bankSyncStatus: _bankSyncStatus(context.watch<BankSyncController>()),
      isSearching: _isSearching,
      searchController: _searchController,
      onQueryChanged: (value) => setState(() => _query = value),
      onToggleSearch: () => setState(() {
        _isSearching = !_isSearching;
        _query = '';
        _searchController.clear();
      }),
      monthTabs: monthTabs,
      showMonthTabs: !_isFiltering,
      filterBar: filterBar,
      actions: [
        IconButton(
          tooltip: ForkStrings.filters,
          icon: Badge.count(
            count: activeFilterCount,
            isLabelVisible: activeFilterCount > 0,
            child: const Icon(Icons.filter_list),
          ),
          onPressed: () => _openFilters(filterOptions),
        ),
      ],
    );
  }

  static String? _bankSyncStatus(BankSyncController bankSync) {
    if (bankSync.isSyncing) return ForkStrings.bankSyncing;
    final syncedAt = bankSync.lastSyncedAt;
    if (syncedAt == null) return null;
    return ForkStrings.bankSyncedAgo(DateTime.now().difference(syncedAt));
  }

  String _monthLabel(DateTime month) {
    final locale = Localizations.localeOf(context).toString();
    final isThisYear = month.year == DateTime.now().year;
    final format = isThisYear ? DateFormat.MMMM(locale) : DateFormat.yMMM(locale);
    return format.format(month);
  }

  static bool _isInMonth(String isoDate, DateTime month) {
    final date = DateTime.tryParse(isoDate);
    if (date == null) return false;
    return date.year == month.year && date.month == month.month;
  }
}

class _TransactionList extends StatelessWidget {
  final List<OfflineTransaction> transactions;
  final Map<String, models.Category> categoriesById;
  final String emptyText;
  final Future<void> Function() onRefresh;
  final void Function(OfflineTransaction) onTap;
  final void Function(OfflineTransaction) onAvatarTap;
  final void Function(OfflineTransaction) onLongPress;

  const _TransactionList({
    required this.transactions,
    required this.categoriesById,
    required this.emptyText,
    required this.onRefresh,
    required this.onTap,
    required this.onAvatarTap,
    required this.onLongPress,
  });

  @override
  Widget build(BuildContext context) {
    final secondaryText = SureColors.of(context).palette.textSecondary;

    if (transactions.isEmpty) {
      return RefreshIndicator(
        onRefresh: onRefresh,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          children: [
            const SizedBox(height: 120),
            Center(
              child: Text(
                emptyText,
                style: TextStyle(color: secondaryText),
              ),
            ),
          ],
        ),
      );
    }

    final days = <String, List<OfflineTransaction>>{};
    for (final transaction in transactions) {
      days.putIfAbsent(transaction.date, () => []).add(transaction);
    }

    return RefreshIndicator(
      onRefresh: onRefresh,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.only(bottom: 96),
        children: [
          _TotalsBar(transactions: transactions),
          for (final MapEntry(key: date, value: dayTransactions) in days.entries) ...[
            _DayHeader(isoDate: date, transactions: dayTransactions),
            for (final transaction in dayTransactions)
              _TransactionRow(
                transaction: transaction,
                category: categoriesById[transaction.categoryId],
                onTap: () => onTap(transaction),
                onAvatarTap: () => onAvatarTap(transaction),
                onLongPress: () => onLongPress(transaction),
              ),
          ],
          Padding(
            padding: const EdgeInsets.all(16),
            child: Text(
              ForkStrings.transactionCount(transactions.length),
              textAlign: TextAlign.center,
              style: TextStyle(color: secondaryText),
            ),
          ),
        ],
      ),
    );
  }
}

/// Signed amounts in Sure's display convention: inflow positive, outflow negative.
class _Money {
  static double signedAmount(OfflineTransaction transaction) {
    final magnitude = transactionMagnitude(transaction) ?? 0;
    return transaction.isIncome ? magnitude : -magnitude;
  }

  static String format(BuildContext context, double amount, String currency) {
    final locale = Localizations.localeOf(context).toString();
    final formatter = NumberFormat.simpleCurrency(locale: locale, name: currency);
    return formatter.format(amount);
  }

  static Map<String, List<double>> countedByCurrency(
    List<OfflineTransaction> transactions,
  ) {
    final byCurrency = <String, List<double>>{};
    final metaStore = TransactionMetaStore.instance;
    for (final transaction in transactions) {
      if (!metaStore.get(transaction.id).countsTowardsTotals) continue;
      byCurrency
          .putIfAbsent(transaction.currency, () => [])
          .add(signedAmount(transaction));
    }
    return byCurrency;
  }
}

class _TotalsBar extends StatelessWidget {
  final List<OfflineTransaction> transactions;

  const _TotalsBar({required this.transactions});

  @override
  Widget build(BuildContext context) {
    final hideAmounts = context.watch<PrivacyProvider>().hidden;
    final colorScheme = Theme.of(context).colorScheme;
    final byCurrency = _Money.countedByCurrency(transactions);
    if (byCurrency.isEmpty) return const SizedBox.shrink();

    String money(double amount, String currency) => MoneyMasker.mask(
          _Money.format(context, amount, currency),
          hidden: hideAmounts,
        );

    return Container(
      margin: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(SureTokens.radiusMd),
      ),
      child: Column(
        children: [
          for (final MapEntry(key: currency, value: amounts) in byCurrency.entries)
            Builder(builder: (context) {
              final spent = amounts.where((a) => a < 0).fold(0.0, (s, a) => s - a);
              final earned = amounts.where((a) => a > 0).fold(0.0, (s, a) => s + a);
              final net = earned - spent;
              return Row(
                mainAxisAlignment: MainAxisAlignment.spaceAround,
                children: [
                  MoneyText('↓ ${money(spent, currency)}', trend: MoneyTrend.outflow),
                  MoneyText('↑ ${money(earned, currency)}', trend: MoneyTrend.inflow),
                  MoneyText(
                    '= ${money(net, currency)}',
                    trend: MoneyTrend.neutral,
                  ),
                ],
              );
            }),
        ],
      ),
    );
  }
}

class _DayHeader extends StatelessWidget {
  final String isoDate;
  final List<OfflineTransaction> transactions;

  const _DayHeader({required this.isoDate, required this.transactions});

  @override
  Widget build(BuildContext context) {
    final hideAmounts = context.watch<PrivacyProvider>().hidden;
    final palette = SureColors.of(context).palette;
    final locale = Localizations.localeOf(context).toString();
    final date = DateTime.tryParse(isoDate);
    final isThisYear = date?.year == DateTime.now().year;
    final dateFormat =
        isThisYear ? DateFormat.MMMMEEEEd(locale) : DateFormat.yMMMMEEEEd(locale);
    final label = date == null ? isoDate : dateFormat.format(date);

    final byCurrency = _Money.countedByCurrency(transactions);
    final hasSingleTotal = byCurrency.length == 1 && transactions.length > 1;
    String? dayTotal;
    if (hasSingleTotal) {
      final MapEntry(key: currency, value: amounts) = byCurrency.entries.first;
      final net = amounts.fold(0.0, (s, a) => s + a);
      dayTotal = MoneyMasker.mask(
        _Money.format(context, net, currency),
        hidden: hideAmounts,
      );
    }

    final style = Theme.of(context)
        .textTheme
        .labelMedium
        ?.copyWith(color: palette.textSubdued);

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
      child: Row(
        children: [
          Expanded(child: Text(label, style: style)),
          if (dayTotal != null) Text(dayTotal, style: style),
        ],
      ),
    );
  }
}

class _TransactionRow extends StatelessWidget {
  final OfflineTransaction transaction;
  final models.Category? category;
  final VoidCallback onTap;
  final VoidCallback onAvatarTap;
  final VoidCallback onLongPress;

  const _TransactionRow({
    required this.transaction,
    required this.category,
    required this.onTap,
    required this.onAvatarTap,
    required this.onLongPress,
  });

  @override
  Widget build(BuildContext context) {
    final hideAmounts = context.watch<PrivacyProvider>().hidden;
    final accounts = context.watch<AccountsProvider>().accounts;
    final palette = SureColors.of(context).palette;
    final textTheme = Theme.of(context).textTheme;
    final meta = TransactionMetaStore.instance.get(transaction.id);

    final isSynced =
        transaction.syncStatus == SyncStatus.synced && transaction.id != null;
    final accountName = accounts
        .where((a) => a.id == transaction.accountId)
        .map((a) => a.name)
        .firstOrNull;
    final categoryName =
        category?.displayName ?? transaction.categoryName ?? ForkStrings.uncategorized;
    final subtitle = transactionSubtitle(
      meta: meta,
      isInflow: transaction.isIncome,
      categoryName: categoryName,
      accountName: accountName,
    );
    // Transfers have no category and are not bills
    final isEditableSpending = isSynced && !meta.isTransfer;

    final signed = _Money.signedAmount(transaction);
    final trend = !meta.countsTowardsTotals
        ? MoneyTrend.neutral
        : SureMoney.trendForAmount(signed);
    final amountText = MoneyMasker.mask(
      _Money.format(context, signed, transaction.currency),
      hidden: hideAmounts,
    );

    return Opacity(
      opacity: meta.excluded ? 0.5 : 1,
      child: InkWell(
        onTap: isSynced ? onTap : null,
        onLongPress: isEditableSpending ? onLongPress : null,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Row(
            children: [
              InkResponse(
                onTap: isEditableSpending ? onAvatarTap : null,
                radius: 26,
                child: meta.isTransfer
                    ? const TransferAvatar()
                    : CategoryAvatar(category: category),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      transaction.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: textTheme.titleMedium?.copyWith(
                        fontWeight: SureTokens.weightMedium,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Row(
                      children: [
                        if (meta.pending) const _PendingBadge(),
                        Flexible(
                          child: Text(
                            subtitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: textTheme.bodySmall?.copyWith(
                              color: palette.textSecondary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              if (!isSynced)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: SyncStatusBadge(
                    syncStatus: transaction.syncStatus,
                    compact: true,
                  ),
                ),
              MoneyText(
                amountText,
                trend: trend,
                style: textTheme.titleMedium?.copyWith(
                  fontWeight: SureTokens.weightMedium,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PendingBadge extends StatelessWidget {
  const _PendingBadge();

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      margin: const EdgeInsets.only(right: 6),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(SureTokens.radiusMd),
        border: Border.all(color: colorScheme.tertiary),
      ),
      child: Text(
        ForkStrings.pending,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: colorScheme.tertiary,
            ),
      ),
    );
  }
}
