// English only; kept out of upstream's app_en.arb, which changes with every upstream feature
abstract final class ForkStrings {
  static const transactionsTab = 'Transactions';
  static const searchTransactions = 'Search transactions';
  static const searchCategories = 'Search categories';
  static const pending = 'Pending';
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

  static String transactionCount(int count) =>
      count == 1 ? '1 transaction' : '$count transactions';

  static String accountCount(int count) => '$count accounts';
  static String categoryCount(int count) => '$count categories';
  static String tagCount(int count) => '$count tags';
}
