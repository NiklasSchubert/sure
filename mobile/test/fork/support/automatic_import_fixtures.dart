Map<String, dynamic> _money(String amount) =>
    {'amount': amount, 'currency': 'KWD', 'formatted': 'x'};

/// As the server answers about the import `imp`, which goes into the account of
/// `AccountServer`.
Map<String, dynamic> importJson({
  String status = 'pending',
  bool isPublishable = true,
  bool isDataCommitted = false,
  int doubledCount = 0,
  String? error,
  String type = 'TransactionImport',
  bool isSupported = true,
  Map<String, bool>? permissions,
  Map<String, int>? counts,
  Map<String, int>? revertCounts,
}) {
  final hasResult = status == 'complete' || isDataCommitted;
  final isWaiting = status == 'pending' || status == 'failed';
  final canPublish = isWaiting && isPublishable;
  final hasPreview = canPublish && type == 'TransactionImport';
  return {
    'id': 'imp',
    'type': type,
    'status': status,
    'error': error,
    'created_at': '2026-05-04T12:00:00Z',
    'transactions_count': 3,
    'publishable': canPublish,
    'supported': isSupported,
    'permissions': permissions ??
        {
          'change': isWaiting && isSupported,
          'publish': isWaiting && isSupported,
          'revert': status == 'complete' || status == 'revert_failed',
          'delete': isWaiting,
          'cancel': false,
        },
    'counts': canPublish ? counts : null,
    'data_committed': hasResult,
    'revert_counts': revertCounts,
    'preview': hasPreview ? {..._preview, 'doubled_transactions_count': doubledCount} : null,
    'result': hasResult
        ? {
            'new_transactions_count': 2,
            'start_date': '2024-05-15',
            'account_ids': ['acc'],
          }
        : null,
  };
}

final _preview = {
  'start_date': '2024-05-15',
  'end_date': '2024-05-17',
  'totals': [
    {'income': _money('1500.0'), 'expenses': _money('45.125')},
  ],
  'accounts': [
    {'id': 'acc', 'name': 'Depot', 'transactions_count': 3},
  ],
  'updated_transactions_count': 1,
  'new_categories': ['Groceries', 'Fun'],
  'new_tags': <String>[],
  'sample_transactions': [
    {
      'date': '2024-05-15',
      'name': 'Grocery Store',
      'amount': _money('45.125'),
      'income': false,
      'account_name': 'Depot',
      'category_name': 'Groceries',
    },
    {
      'date': '2024-05-17',
      'name': 'Salary',
      'amount': _money('1500.0'),
      'income': true,
      'account_name': 'Depot',
      'category_name': null,
    },
  ],
};
