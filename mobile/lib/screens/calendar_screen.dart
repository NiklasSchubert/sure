import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:intl/intl.dart';
import '../fork/busy.dart';
import '../fork/device_locale.dart';
import '../fork/downloaded_accounts.dart';
import '../fork/ink_above.dart';
import '../fork/minor_units.dart';
import '../fork/not_downloaded_view.dart';
import '../fork/strings/upstream_texts.dart';
import '../fork/system_bar_inset.dart';
import '../fork/transaction_figures.dart';
import '../models/account.dart';
import '../models/transaction.dart';
import '../providers/accounts_provider.dart';
import '../providers/transaction_splits_provider.dart';
import '../providers/transactions_provider.dart';
import '../providers/auth_provider.dart';
import '../providers/privacy_provider.dart';
import '../services/log_service.dart';
import '../utils/amount_parser.dart';
import '../l10n/app_localizations.dart';
import '../utils/money_masker.dart';
import '../widgets/money_text.dart';

class CalendarScreen extends StatefulWidget {
  const CalendarScreen({super.key});

  @override
  State<CalendarScreen> createState() => _CalendarScreenState();
}

class _CalendarScreenState extends State<CalendarScreen> {
  final LogService _log = LogService.instance;
  Account? _selectedAccount;
  DateTime _currentMonth = DateTime.now();
  Map<String, double> _dailyChanges = {};
  // fork: from the start, so that nothing passes for an empty month
  bool _isLoading = true;
  String? _loadError;
  String _accountType = 'asset'; // 'asset' or 'liability'
  DateTime? _selectedDate; // Track selected date for tap interaction
  List<Transaction> _transactions = []; // Store transactions for filtering

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _loadInitialData();
    });
  }

  Future<void> _loadInitialData() async {
    if (!mounted) return;
    final accountsProvider = context.read<AccountsProvider>();
    final authProvider = context.read<AuthProvider>();

    final accessToken = await authProvider.getValidAccessToken();

    if (accountsProvider.accounts.isEmpty && accessToken != null) {
      await accountsProvider.fetchAccounts(
        accessToken: accessToken,
        forceSync: false,
      );
    }

    if (!mounted) return;
    if (accountsProvider.accounts.isEmpty) {
      final error = accountsProvider.errorMessage;
      final isRefused = error == 'unauthorized';
      if (isRefused) await authProvider.signOutIfRefused();
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _loadError = isRefused ? 'Failed to fetch accounts' : error;
      });
      return;
    }

    if (accountsProvider.accounts.isNotEmpty) {
      // Select first account of the selected type
      final filteredAccounts = _getFilteredAccounts(accountsProvider.accounts);
      setState(() {
        _selectedAccount =
            filteredAccounts.isNotEmpty ? filteredAccounts.first : null;
        _isLoading = _selectedAccount != null;
        _loadError = null;
      });
      if (_selectedAccount != null) {
        await _loadTransactionsForAccount();
      }
    }
  }

  List<Account> _getFilteredAccounts(List<Account> accounts) {
    if (_accountType == 'asset') {
      return accounts.where((a) => a.isAsset).toList();
    } else {
      return accounts.where((a) => a.isLiability).toList();
    }
  }

  // fork: without rows, but not known to be empty
  bool get _isNotDownloaded {
    final account = _selectedAccount;
    return account != null &&
        _transactions.isEmpty &&
        !DownloadedAccounts.instance.covers(account.id);
  }

  Future<void> _loadTransactionsForAccount() async {
    final account = _selectedAccount;
    if (account == null) return;

    setState(() {
      _isLoading = true;
    });

    final authProvider = context.read<AuthProvider>();
    final transactionsProvider = context.read<TransactionsProvider>();

    final downloaded = DownloadedAccounts.instance;
    if (!downloaded.covers(account.id)) await downloaded.load();
    final accessToken = await authProvider.getValidAccessToken();

    if (accessToken != null) {
      await transactionsProvider.fetchTransactions(
        accessToken: accessToken,
        accountId: account.id,
        forceSync: !downloaded.covers(account.id),
      );
    }
    if (!mounted) return;

    // fork: another account can be selected by now
    if (accessToken != null && _selectedAccount == account) {
      final transactions = transactionsProvider.transactions;
      _log.info(
        'CalendarScreen',
        'Loaded ${transactions.length} transactions for selected account',
      );

      // Store transactions for date filtering
      _transactions = List.from(transactions);

      _calculateDailyChanges(transactions);
      _log.info('CalendarScreen',
          'Calculated ${_dailyChanges.length} days with changes');
    }

    setState(() {
      final isOtherLoading =
          _selectedAccount != null && _selectedAccount != account;
      _isLoading = isOtherLoading;
    });
  }

  void _calculateDailyChanges(List<Transaction> transactions) {
    final changes = <String, double>{};

    _log.debug('CalendarScreen',
        'Starting to calculate daily changes for ${transactions.length} transactions');

    // A split parent's amount is carried by its children, which are cached
    // too, so counting both doubles the day. The index flags split parents
    // (`split_parent`); servers without the flag fall back to the splits this
    // device knows about.
    final splits = Provider.of<TransactionSplitsProvider?>(
      context,
      listen: false,
    );

    for (var transaction in transactions) {
      final id = transaction.id;
      if (transaction.splitParent == true) continue;
      if (id != null && splits != null && splits.isSplitParent(id)) continue;
      try {
        final date = DateTime.parse(transaction.date);
        final dateKey = DateFormat('yyyy-MM-dd').format(date);

        var amount = AmountParser.parse(transaction.amount).value;

        // For asset accounts, flip the sign to match accounting conventions
        // For liability accounts, also flip the sign
        if (_selectedAccount?.isAsset == true ||
            _selectedAccount?.isLiability == true) {
          amount = -amount;
        }

        changes[dateKey] = (changes[dateKey] ?? 0.0) + amount;
      } catch (e) {
        final sanitizedError = LogService.sanitize(e.toString());
        final errorSummary = sanitizedError.length > 120
            ? '${sanitizedError.substring(0, 120)}...'
            : sanitizedError;
        _log.error('CalendarScreen',
            'Failed to process transaction for calendar: $errorSummary');
      }
    }

    _log.info(
        'CalendarScreen', 'Final changes map has ${changes.length} entries');

    setState(() {
      _dailyChanges = changes;
    });
  }

  void _previousMonth() {
    setState(() {
      _currentMonth = DateTime(_currentMonth.year, _currentMonth.month - 1);
      _selectedDate = null; // Clear selection when changing month
    });
  }

  void _nextMonth() {
    setState(() {
      _currentMonth = DateTime(_currentMonth.year, _currentMonth.month + 1);
      _selectedDate = null; // Clear selection when changing month
    });
  }

  void _onDayCellTap(DateTime date) {
    if (_selectedDate != null &&
        _selectedDate!.year == date.year &&
        _selectedDate!.month == date.month &&
        _selectedDate!.day == date.day) {
      // Second tap on same date - show transactions dialog
      _showTransactionsDialog(date);
    } else {
      // First tap - select the date
      setState(() {
        _selectedDate = date;
      });
    }
  }

  List<Transaction> _getTransactionsForDate(DateTime date) {
    final dateKey = DateFormat('yyyy-MM-dd').format(date);
    return _transactions.where((transaction) {
      try {
        final transactionDate = DateTime.parse(transaction.date);
        final transactionDateKey =
            DateFormat('yyyy-MM-dd').format(transactionDate);
        return transactionDateKey == dateKey;
      } catch (e) {
        return false;
      }
    }).toList();
  }

  void _showTransactionsDialog(DateTime date) {
    final transactions = _getTransactionsForDate(date);
    final formattedDate = DateFormat.yMMMd(
      Localizations.localeOf(context).toString(),
    ).format(date);
    final colorScheme = Theme.of(context).colorScheme;
    final l = AppLocalizations.of(context);
    showDialog(
      context: context,
      builder: (BuildContext context) {
        // Watch inside the dialog builder so the amounts re-mask if the user
        // toggles privacy while the dialog is open.
        final hideAmounts = context.watch<PrivacyProvider>().hidden;
        return AlertDialog(
          title: Text(
            formattedDate,
            style: Theme.of(context).textTheme.titleLarge,
          ),
          content: SizedBox(
            width: double.maxFinite,
            child: transactions.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(16.0),
                      child: Text(
                        l.calendarNoTransactions,
                        style: TextStyle(
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  )
                : ListView.builder(
                    shrinkWrap: true,
                    itemCount: transactions.length,
                    itemBuilder: (context, index) {
                      final transaction = transactions[index];
                      return _buildTransactionTile(transaction, hideAmounts);
                    },
                  ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: Text(l.commonClose),
            ),
          ],
        );
      },
    );
  }

  Widget _buildTransactionTile(Transaction transaction, bool hideAmounts) {
    // Parse amount to determine if positive or negative
    var isNegative = false;
    try {
      isNegative = AmountParser.parse(transaction.amount).value < 0;
    } on FormatException {
      // Keep the dialog renderable if the server returns a malformed amount.
    }

    // For asset accounts, flip the sign interpretation
    if (_selectedAccount?.isAsset == true ||
        _selectedAccount?.isLiability == true) {
      isNegative = !isNegative;
    }

    final isExpense = isNegative;
    final iconData = isExpense ? Icons.remove_circle : Icons.add_circle;
    final iconColor = isExpense ? Colors.red : Colors.green;
    final amountColor = isExpense ? Colors.red.shade700 : Colors.green.shade700;

    return ListTile(
      leading: Icon(
        iconData,
        color: iconColor,
        size: 28,
      ),
      title: Text(
        transaction.name,
        style: const TextStyle(
          fontWeight: FontWeight.w500,
        ),
      ),
      subtitle: transaction.notes != null && transaction.notes!.isNotEmpty
          ? Text(
              transaction.notes!,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
                fontSize: 12,
              ),
            )
          : null,
      trailing: Text(
        MoneyMasker.mask(
          shownAmountOf(transaction),
          hidden: hideAmounts,
        ),
        style: TextStyle(
          color: amountColor,
          fontWeight: FontWeight.bold,
        ),
      ),
    );
  }

  double _getTotalForMonth() {
    double total = 0.0;
    final yearMonth = DateFormat('yyyy-MM').format(_currentMonth);

    _dailyChanges.forEach((date, change) {
      if (date.startsWith(yearMonth)) {
        total += change;
      }
    });

    return total;
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    final accountsProvider = context.watch<AccountsProvider>();
    final hideAmounts = context.watch<PrivacyProvider>().hidden;

    return Scaffold(
      appBar: AppBar(
        title: Text(l.calendarTitle),
      ),
      body: Column(
        children: [
          // Account type selector
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: colorScheme.surface,
              border: Border(
                bottom: BorderSide(
                  color: colorScheme.outlineVariant,
                  width: 1,
                ),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  l.calendarAccountTypeSection,
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                ),
                const SizedBox(height: 8),
                SegmentedButton<String>(
                  segments: [
                    ButtonSegment<String>(
                      value: 'asset',
                      label: Text(l.calendarSegmentAssets),
                      icon: const Icon(Icons.account_balance_wallet),
                    ),
                    ButtonSegment<String>(
                      value: 'liability',
                      label: Text(l.calendarSegmentLiabilities),
                      icon: const Icon(Icons.credit_card),
                    ),
                  ],
                  selected: {_accountType},
                  onSelectionChanged: (Set<String> newSelection) {
                    setState(() {
                      _accountType = newSelection.first;
                      // Switch to first account of new type
                      final filteredAccounts =
                          _getFilteredAccounts(accountsProvider.accounts);
                      _selectedAccount = filteredAccounts.isNotEmpty
                          ? filteredAccounts.first
                          : null;
                      _dailyChanges = {};
                      _transactions = [];
                      _selectedDate =
                          null; // Clear selection when changing account type
                      // fork: an older load is about the other type
                      _isLoading = false;
                    });
                    if (_selectedAccount != null) {
                      _loadTransactionsForAccount();
                    }
                  },
                ),
              ],
            ),
          ),

          // Account selector
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: colorScheme.surface,
              border: Border(
                bottom: BorderSide(
                  color: colorScheme.outlineVariant,
                  width: 1,
                ),
              ),
            ),
            child: DropdownButtonFormField<Account>(
              isExpanded: true,
              value: _selectedAccount,
              style: Theme.of(context).textTheme.bodyLarge,
              decoration: InputDecoration(
                labelText: l.calendarSelectAccount,
              ),
              items: _getFilteredAccounts(accountsProvider.accounts)
                  .map((account) {
                return DropdownMenuItem(
                  value: account,
                  child: Text('${account.name} (${account.currency})'),
                );
              }).toList(),
              onChanged: (Account? newAccount) {
                setState(() {
                  _selectedAccount = newAccount;
                  _dailyChanges = {};
                  _transactions = [];
                  _selectedDate = null; // Clear selection when changing account
                });
                _loadTransactionsForAccount();
              },
            ),
          ),

          // Month selector
          Container(
            padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 16),
            decoration: BoxDecoration(
              color: colorScheme.surfaceContainerHighest,
              border: Border(
                bottom: BorderSide(
                  color: colorScheme.outlineVariant,
                  width: 1,
                ),
              ),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                IconButton(
                  icon: const Icon(Icons.chevron_left),
                  onPressed: _previousMonth,
                ),
                Text(
                  DateFormat.yMMM(
                    Localizations.localeOf(context).toString(),
                  ).format(_currentMonth),
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                IconButton(
                  icon: const Icon(Icons.chevron_right),
                  onPressed: _nextMonth,
                ),
              ],
            ),
          ),

          // Monthly total
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: colorScheme.surfaceContainerHighest,
              border: Border(
                bottom: BorderSide(
                  color: colorScheme.outlineVariant,
                  width: 1,
                ),
              ),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Text(
                    l.calendarMonthlyChange,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                const SizedBox(width: 12),
                Text(
                  _isNotDownloaded
                      ? '–'
                      : MoneyMasker.mask(
                          _formatCurrency(_getTotalForMonth()),
                          hidden: hideAmounts,
                        ),
                  style: SureMoney.tabular(
                    Theme.of(context).textTheme.titleLarge?.copyWith(
                          color: _getTotalForMonth() >= 0
                              ? Colors.green
                              : Colors.red,
                          fontWeight: FontWeight.bold,
                        ),
                  ),
                ),
              ],
            ),
          ),

          // Calendar
          Expanded(
            child: _buildContent(colorScheme, hideAmounts),
          ),
        ],
      ),
    );
  }

  Widget _buildContent(ColorScheme colorScheme, bool hideAmounts) {
    if (_isLoading) return const Center(child: CircularProgressIndicator());

    final loadError = _loadError;
    if (loadError != null) {
      return LoadFailedView(
        message: translated(context, loadError),
        onRetry: _loadInitialData,
      );
    }
    if (_isNotDownloaded) {
      return SingleChildScrollView(
        padding: EdgeInsets.zero.aboveSystemBar(context),
        child: Center(
          child: NotDownloadedView(
            isOpening: false,
            onLoad: _loadTransactionsForAccount,
          ),
        ),
      );
    }
    return _buildCalendar(colorScheme, hideAmounts);
  }

  Widget _buildCalendar(ColorScheme colorScheme, bool hideAmounts) {
    final firstDayOfMonth =
        DateTime(_currentMonth.year, _currentMonth.month, 1);
    final lastDayOfMonth =
        DateTime(_currentMonth.year, _currentMonth.month + 1, 0);
    final daysInMonth = lastDayOfMonth.day;
    // fork: weeks start on the phone's first weekday
    final startWeekday = (firstDayOfMonth.weekday - firstWeekday) % 7;

    // Localized narrow weekday labels to match the grid math above.
    // 2024-01-01 is a Monday.
    final localeName = Localizations.localeOf(context).toString();
    final weekdayLabels = List.generate(
      7,
      (i) => DateFormat.E(localeName)
          .format(DateTime(2024, 1, firstWeekday + i))
          .substring(0, 1),
    );

    return SingleChildScrollView(
      child: Padding(
        padding: const EdgeInsets.all(8).aboveSystemBar(context),
        child: Column(
          children: [
            // Weekday headers
            SizedBox(
              height: 40,
              child: Row(
                children: weekdayLabels.map((day) {
                  return Expanded(
                    child: Center(
                      child: Text(
                        day,
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  );
                }).toList(),
              ),
            ),

            // Calendar grid
            ...List.generate((daysInMonth + startWeekday + 6) ~/ 7,
                (weekIndex) {
              return SizedBox(
                height: 70,
                child: Row(
                  children: List.generate(7, (dayIndex) {
                    final dayNumber =
                        weekIndex * 7 + dayIndex - startWeekday + 1;

                    if (dayNumber < 1 || dayNumber > daysInMonth) {
                      return const Expanded(child: SizedBox.shrink());
                    }

                    final date = DateTime(
                        _currentMonth.year, _currentMonth.month, dayNumber);
                    final dateKey = DateFormat('yyyy-MM-dd').format(date);
                    final change = _dailyChanges[dateKey] ?? 0.0;
                    final hasChange = _dailyChanges.containsKey(dateKey);

                    return Expanded(
                      child: _buildDayCell(
                        date,
                        dayNumber,
                        change,
                        hasChange,
                        colorScheme,
                        hideAmounts,
                      ),
                    );
                  }).toList(),
                ),
              );
            }),
          ],
        ),
      ),
    );
  }

  Widget _buildDayCell(DateTime date, int day, double change, bool hasChange,
      ColorScheme colorScheme, bool hideAmounts) {
    Color? backgroundColor;
    Color? textColor;

    // Check if this date is selected
    final isSelected = _selectedDate != null &&
        _selectedDate!.year == date.year &&
        _selectedDate!.month == date.month &&
        _selectedDate!.day == date.day;

    if (hasChange) {
      if (change > 0) {
        backgroundColor = Colors.green.withValues(alpha: 0.2);
        textColor = Colors.green.shade700;
      } else if (change < 0) {
        backgroundColor = Colors.red.withValues(alpha: 0.2);
        textColor = Colors.red.shade700;
      }
    }

    final cell = InkAbove(
      onTap: () => _onDayCellTap(date),
      margin: const EdgeInsets.all(2),
      borderRadius: BorderRadius.circular(8),
      child: Container(
        decoration: BoxDecoration(
          color: backgroundColor ?? colorScheme.surface,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: isSelected
                ? Theme.of(context).primaryColor
                : colorScheme.outlineVariant,
            width: isSelected ? 3 : 1,
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.all(4),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                day.toString(),
                softWrap: false,
                overflow: TextOverflow.visible,
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 14,
                  color: colorScheme.onSurface,
                ),
              ),
              if (hasChange) ...[
                const SizedBox(height: 2),
                Flexible(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      MoneyMasker.mask(
                        _formatAmount(change),
                        hidden: hideAmounts,
                      ),
                      style: TextStyle(
                        fontSize: 10,
                        color: textColor,
                        fontWeight: FontWeight.bold,
                      ),
                      textAlign: TextAlign.center,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
    return MergeSemantics(
      child: Semantics(button: true, selected: isSelected, child: cell),
    );
  }

  String _formatAmount(double amount) {
    // Support up to 8 decimal places, but omit unnecessary trailing zeros
    final formatter = NumberFormat('#,##0.########', deviceLocale);
    final sign = amount >= 0 ? '+' : '';
    return '$sign${formatter.format(amount)}';
  }

  String _formatCurrency(double amount) {
    final currency = _selectedAccount?.currency ?? '';
    final decimals = decimalsForMinorUnits(minorUnitsOf(currency));
    final sign = amount >= 0 ? '+' : '';
    return '$sign${formatMajorUnits(amount, currency, decimals: decimals)}';
  }
}
