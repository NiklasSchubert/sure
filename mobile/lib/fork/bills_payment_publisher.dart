import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';

import '../providers/auth_provider.dart';
import '../providers/transactions_provider.dart';
import 'category_change_publisher.dart';

typedef PublishLinkedPayment = Future<void> Function(String accessToken);

/// Brings the transactions and budgets up to date after a payment was linked,
/// which gives a transaction without a category the one of its bill.
///
/// Payments linked while it is at work share one more run, started afterwards.
class LinkedPaymentPublisher {
  static final _shared = Expando<LinkedPaymentPublisher>();

  final TransactionsProvider _transactions;

  /// Null when nobody is signed in.
  final String? Function() _signedInUser;

  ({String accessToken, String? user})? _waiting;
  bool _isRunning = false;

  LinkedPaymentPublisher({
    required TransactionsProvider transactions,
    required String? Function() signedInUser,
  })  : _transactions = transactions,
        _signedInUser = signedInUser;

  /// The same one for every screen, so that they share its runs. It works on
  /// after the screen of [context] is gone.
  factory LinkedPaymentPublisher.of(BuildContext context) {
    final transactions = context.read<TransactionsProvider>();
    final auth = context.read<AuthProvider>();
    return _shared[transactions] ??= LinkedPaymentPublisher(
      transactions: transactions,
      // Signing in with an API key loads no user
      signedInUser: () => auth.isAuthenticated ? auth.user?.id ?? '' : null,
    );
  }

  Future<void> publish(String accessToken) async {
    _waiting = (accessToken: accessToken, user: _signedInUser());
    if (_isRunning) return;

    _isRunning = true;
    try {
      for (var next = _waiting; next != null; next = _waiting) {
        _waiting = null;
        // Signing out empties the cache, which must not fill up again
        final isStillSignedIn = next.user != null && next.user == _signedInUser();
        if (!isStillSignedIn) continue;

        categoryRevision.value++;
        await _transactions.fetchTransactions(accessToken: next.accessToken, forceSync: true);
      }
    } finally {
      _isRunning = false;
    }
  }
}
