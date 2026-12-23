import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../providers/accounts_provider.dart';
import '../providers/categories_provider.dart';
import '../providers/chat_provider.dart';
import '../providers/merchants_provider.dart';
import '../providers/tags_provider.dart';
import '../providers/transaction_splits_provider.dart';
import '../providers/transactions_provider.dart';
import 'session.dart';
import 'unclaimed_changes_screen.dart';

/// The part of "Clear local data" upstream does not know about.
Future<void> clearLocalForkData(BuildContext context) {
  // Without the flags about to go, its rows would add up to wrong totals
  context.read<TransactionsProvider>().clearTransactions();
  return Session.clearLocalData();
}

/// Builds [child] anew for every session, once the previous one is cleaned up,
/// and has upstream's providers forget the previous one.
class SessionScope extends StatefulWidget {
  final Widget child;

  const SessionScope({super.key, required this.child});

  @override
  State<SessionScope> createState() => _SessionScopeState();
}

class _SessionScopeState extends State<SessionScope> {
  Session _session = Session.current;
  bool _isEmptying = false;

  @override
  void initState() {
    super.initState();
    Session.changes.addListener(_onSessionChanged);
    final lastShown = Session.lastShown;
    Session.lastShown = _session;
    if (lastShown != null && lastShown != _session) {
      _isEmptying = true;
      // The providers' listeners cannot rebuild during this build
      scheduleMicrotask(_emptyFilledWithoutThis);
    }
  }

  /// The session ended while no scope was there to notice.
  Future<void> _emptyFilledWithoutThis() async {
    if (!mounted) return;
    await _emptyProviders(context);
    if (mounted) setState(() => _isEmptying = false);
  }

  @override
  void dispose() {
    Session.changes.removeListener(_onSessionChanged);
    super.dispose();
  }

  void _onSessionChanged() {
    if (_session != Session.current) {
      Navigator.of(context).popUntil((route) => route.isFirst);
      Session.holdNext(_emptyProviders(context));
      Session.lastShown = null;
    }
    setState(() => _session = Session.current);
  }

  @override
  Widget build(BuildContext context) {
    if (_session.isOver) return const SizedBox.shrink();
    if (!_session.isReady || _isEmptying) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (_session.unclaimed case final changes?) {
      return UnclaimedChangesScreen(session: _session, changes: changes);
    }
    return KeyedSubtree(key: ObjectKey(_session), child: widget.child);
  }
}

// Longer than one request may take
const _maxIdleWait = Duration(seconds: 40);

/// Completes when no load for the previous user can bring its data back.
Future<void> _emptyProviders(BuildContext context) async {
  final accounts = context.read<AccountsProvider?>();
  final categories = context.read<CategoriesProvider?>();
  final merchants = context.read<MerchantsProvider?>();
  final tags = context.read<TagsProvider?>();
  final transactions = context.read<TransactionsProvider?>();
  final chats = context.read<ChatProvider?>();
  context.read<TransactionSplitsProvider?>()?.clear();

  await Future.wait([
    if (accounts != null)
      _empty(accounts, () => accounts.isLoading, accounts.clearAccounts),
    if (categories != null) _empty(categories, () => categories.isLoading, categories.clear),
    if (merchants != null) _empty(merchants, () => merchants.isLoading, merchants.clear),
    if (tags != null) _empty(tags, () => tags.isLoading, tags.clear),
    if (transactions != null)
      _empty(transactions, () => transactions.isLoading, transactions.clearTransactions),
    if (chats != null)
      _empty(chats, () => chats.isLoading, () {
        chats.chats.clear();
        chats.clearCurrentChat();
      }),
  ]);
}

Future<void> _empty(
  ChangeNotifier provider,
  bool Function() isLoading,
  void Function() clear,
) async {
  clear();
  if (!isLoading()) return;

  final idle = Completer<void>();
  void onChange() {
    if (!isLoading() && !idle.isCompleted) idle.complete();
  }

  provider.addListener(onChange);
  await idle.future.timeout(_maxIdleWait, onTimeout: () {});
  provider.removeListener(onChange);
  clear();
}
