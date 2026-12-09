// English only; kept out of upstream's app_en.arb, which changes with every upstream feature
abstract final class ForkStrings {
  static const transactionsTab = 'Transactions';
  static const searchTransactions = 'Search transactions';
  static const searchCategories = 'Search categories';
  static const pending = 'Pending';
  static const transferHint = 'Transfer?';
  static const autoMatched = 'Auto-matched';
  static const pendingOnly = 'Pending only';
  static const uncategorized = 'Uncategorized';
  static const transfer = 'Transfer';
  static const noTransactionsThisMonth = 'No transactions this month';
  static const noMatchingTransactions = 'No matching transactions';
  static const signInAgain = 'Session expired, sign in again';
  static const categoryChangeFailed = 'Could not change the category';
  static const assistantSubtitle = 'Ask questions about your finances';

  static const filters = 'Filters';
  static const apply = 'Apply';
  static const reset = 'Reset';
  static const date = 'Date';
  static const accounts = 'Accounts';
  static const categories = 'Categories';
  static const includeSubcategories = 'Include subcategories';
  static const type = 'Type';
  static const amount = 'Amount';
  static const tags = 'Tags';
  static const income = 'Income';
  static const expense = 'Expense';
  static const minAmount = 'Min';
  static const maxAmount = 'Max';
  static const thisMonth = 'This month';
  static const lastMonth = 'Last month';
  static const last30Days = 'Last 30 days';
  static const thisYear = 'This year';
  static const customRange = 'Custom…';
  static const noTagsYet = 'No tagged transactions yet';

  static const recurring = 'Recurring';
  static const recurringSubtitle = 'Bills, subscriptions and income on a schedule';
  static const overdue = 'Overdue';
  static const nextSevenDays = 'Next 7 days';
  static const later = 'Later';
  static const pausedSeries = 'Paused';
  static const dueNext30Days = 'Due in the next 30 days';
  static const nothingDue = 'Nothing due';
  static const noRecurring = 'No active recurring transactions';
  static const recurringOffline = 'Offline, showing the last loaded list';
  static const recurringLoadFailed = 'Could not load recurring transactions';
  static const autopay = 'Autopay';
  static const pause = 'Pause';
  static const resume = 'Resume';
  static const delete = 'Delete';
  static const cancel = 'Cancel';
  static const recurringActionFailed = 'Could not update the recurring transaction';
  static const noNextDate = 'No next date';

  static const editBudget = 'Edit budget';
  static const budgetedSpending = 'Budgeted spending';
  static const expectedIncome = 'Expected income';
  static const save = 'Save';
  static const amountNotValid = 'Enter an amount of 0 or more';
  static const budgetSaveFailed = 'Could not save the budget';
  static const budgetNotEditable = 'This budget is shared with you read-only';

  static String editCategoryBudget(String name) => 'Budget for $name';

  static const recurringTransaction = 'Recurring transaction';
  static const recurringTransactionDescription =
      'Track this as a recurring transaction. Amount variance is automatically calculated from past 6 months of similar transactions.';
  static const markAsRecurring = 'Mark as recurring';
  static const markedAsRecurring = 'Marked as recurring';
  static const alreadyRecurring = 'Already recurring';
  static const markRecurringUnsupported =
      'The server cannot mark transactions as recurring yet';
  static const transactionNotFound = 'Transaction not found, pull to refresh';
  static const markRecurringFailed = 'Could not mark as recurring';

  static const bankSyncing = 'Syncing bank…';

  static String bankSyncedAgo(Duration age) => 'Bank ${_ago(age)}';

  static String sureSyncedAgo(Duration age) => 'Sure ${_ago(age)}';

  static String _ago(Duration age) {
    if (age.inMinutes < 1) return 'just now';
    if (age.inHours < 1) return '${age.inMinutes} min ago';
    if (age.inDays < 1) return '${age.inHours} h ago';
    return '${age.inDays} d ago';
  }

  static const transferSection = 'Transfer';
  static const transferHintDescription =
      'This looks like money moved between your own accounts. Match it so it stops counting as income or spending.';
  static const transferMatchDescription =
      'Moved money between your own accounts? Match this with its other side so it stops counting as income or spending.';
  static const autoMatchedTransfer = 'Auto-matched transfer';
  static const matchTransfer = 'Match transfer';
  static const notATransfer = 'Not a transfer';
  static const confirm = 'Confirm';
  static const reject = 'Reject';
  static const matchingTransactions = 'Matching transactions';
  static const noMatchingTransactionsToPair = 'No matching transactions in your other accounts';
  static const bookOtherSideIn = 'Or book the other side in';
  static const rejectedBefore = 'rejected before';
  static const matchedAsTransfer = 'Matched as transfer';
  static const transferConfirmed = 'Transfer confirmed';
  static const transferRejected = 'Match rejected';
  static const transferHintDismissed = "Won't suggest this again";
  static const transferActionFailed = 'Could not update the transfer';
  static const matchOptionsFailed = 'Could not load matching transactions';

  static String autoMatchedWith(String? accountName) => accountName == null
      ? 'Sure matched this with a transaction in another account. Confirm it to count it as a transfer.'
      : 'Sure matched this with a transaction in $accountName. Confirm it to count it as a transfer.';

  static String daysApart(int days) => switch (days) {
        0 => 'same day',
        1 => '1 day apart',
        _ => '$days days apart',
      };

  static String deleteRecurringQuestion(String name) => 'Delete "$name"?';

  static String transactionCount(int count) =>
      count == 1 ? '1 transaction' : '$count transactions';

  static String selectedCount(int count) => '$count selected';

  static const setCategory = 'Set category';
  static const setTags = 'Set tags';
  static const noTags = 'No tags yet';
  static const overwriteTagsTitle = 'Overwrite tags?';

  static String tagOverwriteWarning(List<String> transactionNames) {
    const listedCount = 2;
    final noun = transactionNames.length == 1 ? 'transaction' : 'transactions';
    final listed = transactionNames.take(listedCount).join(', ');
    final unlistedCount = transactionNames.length - listedCount;
    final more = unlistedCount > 0 ? ' and $unlistedCount more' : '';
    return 'Applying this action would overwrite tags in the $noun $listed$more';
  }

  static String bulkUpdateResult({
    required int updated,
    required int failed,
    required int skipped,
  }) {
    return [
      'Updated ${transactionCount(updated)}',
      if (failed > 0) '$failed failed',
      if (skipped > 0) '$skipped skipped',
    ].join(', ');
  }

  static String accountCount(int count) => '$count accounts';
  static String categoryCount(int count) => '$count categories';
  static String tagCount(int count) => '$count tags';
}
