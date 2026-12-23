import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';

import '../providers/merchants_provider.dart';
import '../providers/transactions_provider.dart';
import '../services/database_helper.dart';
import '../services/log_service.dart';
import 'bills_cache.dart';
import 'managed_merchant.dart';
import 'merchant_cache.dart';
import 'recurring_cache.dart';
import 'session.dart';

/// What a merchant is after a change.
class MerchantReplacement {
  /// Its new version or the merchant that took its place. Null when its
  /// transactions have none anymore.
  final ManagedMerchant? merchant;

  /// Whether its bills and recurring series moved to [merchant] too, or were
  /// deleted when there is none. Otherwise they stay as they are.
  final bool takesBills;

  const MerchantReplacement.saved(ManagedMerchant this.merchant) : takesBills = false;
  const MerchantReplacement.merged(ManagedMerchant this.merchant) : takesBills = true;

  MerchantReplacement.deleted(ManagedMerchant old)
      : merchant = null,
        takesBills = !old.isFromProvider;

  const MerchantReplacement._(this.merchant, {required this.takesBills});

  MerchantReplacement withMerchant(ManagedMerchant? merchant) =>
      MerchantReplacement._(merchant, takesBills: takesBills);
}

/// By the id of the changed merchant.
typedef MerchantReplacements = Map<String, MerchantReplacement>;

List<ManagedMerchant> withReplacements(
  List<ManagedMerchant> merchants,
  MerchantReplacements replacements,
) {
  final current = {
    for (final replacement in replacements.values)
      if (replacement.merchant case final merchant?) merchant.id: merchant,
  };
  return [
    ...merchants.where((m) => !replacements.containsKey(m.id) && !current.containsKey(m.id)),
    ...current.values,
  ];
}

/// Cached bills or recurring series after [replacements].
List<Map<String, dynamic>> replaceMerchantsInSeries(
  List<Map<String, dynamic>> series,
  MerchantReplacements replacements,
) {
  Map<String, dynamic>? updated(Map<String, dynamic> row) {
    final merchant = row['merchant'];
    final replacement = merchant is Map ? replacements[merchant['id']] : null;
    if (merchant is! Map || replacement == null) return row;

    final current = replacement.merchant;
    final isSameMerchant = current?.id == merchant['id'];
    if (!isSameMerchant && !replacement.takesBills) return row;
    if (current == null) return null;

    return {
      ...row,
      'merchant': {...merchant, 'id': current.id, 'name': current.name},
      // Without a name of its own, a bill goes by its merchant's
      if (row['name'] == merchant['name']) 'name': current.name,
    };
  }

  return series.map(updated).nonNulls.toList();
}

/// Brings everything outside the Merchants screen up to date after a change.
class MerchantChangePublisher {
  final MerchantsProvider _merchantsProvider;
  final TransactionsProvider _transactionsProvider;
  final MerchantCache _cache;
  final DatabaseHelper _database;
  final RecurringCache _recurringCache;
  final BillsCache _billsCache;
  final Session _session = Session.current;

  MerchantChangePublisher({
    required MerchantsProvider merchantsProvider,
    required TransactionsProvider transactionsProvider,
    MerchantCache? cache,
    DatabaseHelper? database,
    RecurringCache? recurringCache,
    BillsCache? billsCache,
  })  : _merchantsProvider = merchantsProvider,
        _transactionsProvider = transactionsProvider,
        _cache = cache ?? MerchantCache.instance,
        _database = database ?? DatabaseHelper.instance,
        _recurringCache = recurringCache ?? RecurringCache(),
        _billsCache = billsCache ?? BillsCache();

  factory MerchantChangePublisher.of(BuildContext context) => MerchantChangePublisher(
        merchantsProvider: context.read<MerchantsProvider>(),
        transactionsProvider: context.read<TransactionsProvider>(),
      );

  /// Remembers a change that may have happened, until a later [catchUp] finds
  /// the merchants gone. A replacement without an id is found by its name.
  void expect(MerchantReplacements replacements) {
    _cache.unconfirmedReplacements = {..._cache.unconfirmedReplacements, ...replacements};
  }

  /// Publishes what a freshly loaded list shows to have changed unnoticed.
  Future<void> catchUp({
    required String accessToken,
    required List<ManagedMerchant> merchants,
  }) async {
    if (_session.isOver) return;
    final byId = {for (final merchant in merchants) merchant.id: merchant};
    final renamed = {
      for (final known in _cache.merchants)
        if (byId[known.id] case final current? when current.name != known.name)
          known.id: MerchantReplacement.saved(current),
    };
    final confirmed = {
      for (final MapEntry(key: id, value: expected) in _cache.unconfirmedReplacements.entries)
        if (!byId.containsKey(id))
          id: expected.withMerchant(_findExpected(expected.merchant, merchants)),
    };
    final hasUnexplainedLoss = _cache.merchants
        .any((known) => !byId.containsKey(known.id) && !confirmed.containsKey(known.id));

    final replacements = {...renamed, ...confirmed};
    if (replacements.isEmpty && !hasUnexplainedLoss && !_isProviderOutdated(merchants)) {
      return _cache.replace(merchants);
    }
    await publish(
      accessToken: accessToken,
      merchants: merchants,
      replacements: replacements,
      asksServerForTransactions: hasUnexplainedLoss,
    );
  }

  static ManagedMerchant? _findExpected(
    ManagedMerchant? expected,
    List<ManagedMerchant> merchants,
  ) {
    if (expected == null) return null;
    return merchants.where((merchant) {
      if (expected.id.isNotEmpty) return merchant.id == expected.id;
      return !merchant.isFromProvider && merchant.name == expected.name;
    }).firstOrNull;
  }

  bool _isProviderOutdated(List<ManagedMerchant> merchants) {
    if (!_merchantsProvider.hasFetched) return false;

    final provided = {for (final m in _merchantsProvider.merchants) m.id: m.name};
    final current = {for (final m in merchants) m.id: m.name};
    return !mapEquals(provided, current);
  }

  Future<void> _providerIdle() async {
    while (_merchantsProvider.isLoading) {
      final changed = Completer<void>();
      void onChange() {
        if (!changed.isCompleted) changed.complete();
      }

      _merchantsProvider.addListener(onChange);
      await changed.future;
      _merchantsProvider.removeListener(onChange);
    }
  }

  /// [merchants] is the whole list after the change. Completes when everything
  /// kept on this device is up to date; what comes from the server follows.
  Future<void> publish({
    required String accessToken,
    required List<ManagedMerchant> merchants,
    required MerchantReplacements replacements,
    bool asksServerForTransactions = false,
  }) async {
    if (_session.isOver) return;
    _cache.unconfirmedReplacements = {
      for (final MapEntry(:key, :value) in _cache.unconfirmedReplacements.entries)
        if (!replacements.containsKey(key)) key: value,
    };
    final goneIds = {
      for (final MapEntry(key: id, value: replacement) in replacements.entries)
        if (replacement.merchant?.id != id) id,
    };

    _merchantsProvider.clear();
    await _cache.replace(merchants);
    await _replaceInCachedTransactions(replacements);
    await _replaceInCachedSeries(replacements);
    if (_session.isOver) return;

    unawaited(_reloadMerchants(accessToken));
    unawaited(
      _reloadTransactions(accessToken, needsSync: goneIds.isNotEmpty || asksServerForTransactions),
    );
  }

  Future<void> _reloadTransactions(String accessToken, {required bool needsSync}) async {
    await _transactionsProvider.fetchTransactions(accessToken: accessToken);
    if (!needsSync || _session.isOver) return;

    // A sync that was already running can write the old merchant back
    await _transactionsProvider.fetchTransactions(accessToken: accessToken, forceSync: true);
  }

  Future<void> _reloadMerchants(String accessToken) async {
    // A load that is still running would bring back the old list
    await _providerIdle();
    if (_session.isOver) return;
    _merchantsProvider.clear();
    await _merchantsProvider.fetchMerchants(accessToken: accessToken);
  }

  // Includes transactions not uploaded yet: the server would refuse them with
  // a merchant that no longer exists
  Future<void> _replaceInCachedTransactions(MerchantReplacements replacements) async {
    if (replacements.isEmpty) return;
    try {
      for (final listed in await _database.getTransactions()) {
        if (_session.isOver) return;
        final merchantId = listed['merchant_id'];
        if (!replacements.containsKey(merchantId)) continue;

        // An upload or edit may have changed the row since it was listed
        final localId = listed['local_id'] as String;
        final row = await _database.getTransactionByLocalId(localId);
        if (row == null || row['merchant_id'] != merchantId) continue;

        final replacement = replacements[merchantId]?.merchant;
        final newMerchant = {
          'merchant_id': replacement?.id,
          'merchant_name': replacement?.name,
        };
        // SQLite leaves the other columns alone, the store on the web does not
        await _database.updateTransaction(localId, kIsWeb ? {...row, ...newMerchant} : newMerchant);
      }
    } catch (e) {
      LogService.instance.warning(
        'MerchantChangePublisher',
        'Could not update cached transactions: ${e.runtimeType}',
      );
    }
  }

  // Bills and Recurring show these until they have loaded, or while offline
  Future<void> _replaceInCachedSeries(MerchantReplacements replacements) async {
    if (replacements.isEmpty) return;

    final recurring = await _recurringCache.load();
    if (recurring != null) {
      await _recurringCache.save(replaceMerchantsInSeries(recurring, replacements));
    }
    final bills = await _billsCache.load();
    if (bills != null) {
      await _billsCache.save(replaceMerchantsInSeries(bills, replacements));
    }
  }
}
