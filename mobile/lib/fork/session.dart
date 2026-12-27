import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import '../models/auth_tokens.dart';
import '../models/offline_transaction.dart';
import '../models/user.dart';
import '../providers/auth_provider.dart';
import '../services/api_config.dart';
import '../services/database_helper.dart';
import '../services/log_service.dart';
import 'background_access_token.dart';
import 'budget_widget_background.dart';
import 'budget_widget_refresh.dart';
import 'merchant_logo_files.dart';
import 'phone_files.dart';
import 'unanswered_transfer_store.dart';
import 'unsent_changes.dart';

/// Something in [Session.keep] that "Clear local data" empties.
abstract interface class LocalData {
  void clear();
}

/// What a sign-in left on the phone that the server does not have, or may not
/// have, when the app cannot tell whether that was the same person.
class UnclaimedChanges {
  static const none = UnclaimedChanges(transactions: [], transfer: null);

  final List<OfflineTransaction> transactions;

  /// The unanswered one, in the API's fields.
  final Map<String, Object?>? transfer;

  const UnclaimedChanges({required this.transactions, required this.transfer});

  int get count => transactions.length + (transfer == null ? 0 : 1);

  UnclaimedChanges inAccounts(Set<String> accountIds) {
    final transfer = this.transfer;
    final hasTransfer = transfer != null &&
        accountIds.contains(transfer['from_account_id']) &&
        accountIds.contains(transfer['to_account_id']);
    return UnclaimedChanges(
      transactions: [
        for (final transaction in transactions)
          if (accountIds.contains(transaction.accountId)) transaction,
      ],
      transfer: hasTransfer ? transfer : null,
    );
  }
}

/// Everything the app keeps of one user: in memory through [keep], on the phone
/// through [read] and [write]. Signing out starts another one, so what still
/// runs for the previous user writes into an object nobody reads, and nothing
/// to the phone.
///
/// No other long-lived state in `lib/fork`; `session_test.dart` checks that.
class Session {
  static const _storagePrefix = 'fork.';
  static const _ownerKey = '${_storagePrefix}session_owner';
  static const _openQuestionKey = '${_storagePrefix}session_question';
  static const _keyPrefix = 'key:';
  static const _survivingKeys = [
    _ownerKey,
    _openQuestionKey,
    foregroundSinceKey,
    tokenRefreshSinceKey,
    UnansweredTransferStore.prefsKey,
  ];

  static Session _current = Session._(userId: null);
  static final _changes = _Announcer();

  /// What the next session waits for before it starts.
  static Future<void>? _cleaning;

  /// The one upstream's providers were last filled in.
  static Session? lastShown;

  String? _userId;
  final _kept = <(Type, Object?), Object>{};
  bool _isOver;
  Future<void>? _preparing;
  UnclaimedChanges? _unclaimed;
  String? _previousUserId;

  Session._({required String? userId, bool isOver = false})
      : _userId = userId,
        _isOver = isOver;

  static Session get current => _current;

  /// Announces another [current] and one that [isReady].
  static Listenable get changes => _changes;

  /// Who is signed in: the user's id, or a digest of the API key, which loads
  /// no user. Null when unknown.
  String? get userId => _userId;

  bool get isOver => _isOver;

  /// Not null until [settle] was told what to do with them. Nothing may show or
  /// upload transactions before that.
  UnclaimedChanges? get unclaimed => _unclaimed;

  /// Whether the data of whoever was signed in before is gone.
  bool get isReady => _preparing == null;

  /// The one [T] of this session, or the one of [owner].
  T keep<T extends Object>(T Function() create, {Object? owner}) {
    final key = (T, owner);
    final existing = _kept[key];
    if (existing is T) return existing;
    return _kept[key] = create();
  }

  /// Null once the session is over.
  Future<String?> read(String key) async {
    if (_preparing case final preparing?) await preparing;
    final prefs = await SharedPreferences.getInstance();
    return _isOver ? null : prefs.getString(key);
  }

  /// Removes the entry when [text] is null. Does nothing once the session is
  /// over.
  Future<void> write(String key, String? text) async {
    assert(key.startsWith(_storagePrefix), 'Only these are deleted when signing out');
    if (_preparing case final preparing?) await preparing;
    final prefs = await SharedPreferences.getInstance();
    if (_isOver) return;
    await (text == null ? prefs.remove(key) : prefs.setString(key, text));
  }

  /// Starts a session unless nobody signed in, or this user already was.
  /// [isResumed] tells the stored sign-in the app starts with from a new one.
  static void follow({
    required User? user,
    required AuthTokens? tokens,
    required String? apiKey,
    required bool isResumed,
  }) {
    if (tokens == null && apiKey == null) return;

    final userId = user?.id ?? (apiKey == null ? null : _digest(apiKey));
    final isSameUser = userId != null && userId == _current.userId && !_current.isOver;
    if (isSameUser) return;

    final session = Session._(userId: userId);
    session._preparing = session._takeOver(isResumed: isResumed).whenComplete(() {
      session._preparing = null;
      // Answers for the previous user may have been read meanwhile
      session._clearMemory();
      _changes.announce();
    });
    _replaceCurrent(session);
  }

  /// Deletes what the app knows of the user signing out, but for unsent changes,
  /// which stay until someone signs in. Never throws.
  static Future<void> end() {
    if (_current.isOver) return Future.value();
    _replaceCurrent(Session._(userId: null, isOver: true));

    final deleting = Future.wait([
      _deleteStored(),
      _attempt('the cached transactions', _deleteSentRows),
      const PhoneFiles().deleteAll(),
      showBudgetWidgetsLoggedOut(),
    ]);
    holdNext(deleting);
    return deleting;
  }

  /// Empties what the session keeps.
  static Future<void> clearLocalData() async {
    _current._clearMemory();
    await Future.wait([_deleteStored(), const PhoneFiles().deleteAll(), clearBudgetWidgets()]);
  }

  /// Has the next session wait for [work] that rids the app of this one.
  static void holdNext(Future<void> work) {
    final earlier = _cleaning;
    _cleaning = earlier == null ? work : Future.wait([earlier, work]);
  }

  static void _replaceCurrent(Session next) {
    final previous = _current;
    previous._isOver = true;
    _current = next;
    previous._clearMemory();
    _changes.announce();
  }

  void _clearMemory() {
    for (final data in _kept.values.whereType<LocalData>().toList()) {
      data.clear();
    }
    PaintingBinding.instance.imageCache
      ..clear()
      ..clearLiveImages();
  }

  Future<void> _takeOver({required bool isResumed}) async {
    // A turn later, as listeners may still have the next session wait
    await Future<void>.value();
    await _cleaning;
    _cleaning = null;
    await _attempt('the data of the previous user', () async {
      final prefs = await SharedPreferences.getInstance();
      final previousOwner = prefs.getString(_ownerKey);
      final previousUserId = previousOwner?.split('|').last;

      // Killed before the user decided, so the changes are still not theirs
      final isUndecided = prefs.containsKey(_openQuestionKey);
      final isUnreadableUser = isResumed && userId == null && !isUndecided;
      if (isUnreadableUser && previousOwner != null) {
        _userId = previousUserId;
        return;
      }

      final isFirstStart = isResumed && previousOwner == null && !isUndecided;
      final isSameOwner = userId != null && previousOwner == _owner;
      if (!isFirstStart && !isSameOwner) {
        await _deleteStored();
        await showBudgetWidgetsLoggedOut();
        await _deleteSentRows();
        await _takeOverUnsent(previousUserId);
      }
      if (_unclaimed == null) {
        await prefs.setString(_ownerKey, _owner);
        await prefs.remove(_openQuestionKey);
      } else {
        await prefs.setBool(_openQuestionKey, true);
      }
    });
  }

  String get _owner => '${ApiConfig.baseUrl}|${userId ?? ''}';

  Future<void> _takeOverUnsent(String? previousUserId) async {
    final isSameUser = userId != null && previousUserId == userId;
    if (isSameUser) return;
    if (_isAccountId(previousUserId) && _isAccountId(userId)) {
      return DatabaseHelper.instance.clearTransactions();
    }

    final changes = UnclaimedChanges(
      transactions: await loadUnsentChanges(),
      transfer: await UnansweredTransferStore(userId: previousUserId ?? '').load(),
    );
    if (changes.count == 0) return;
    _previousUserId = previousUserId;
    _unclaimed = changes;
  }

  /// Keeps [kept] for this user and deletes the rest of [unclaimed]. False when
  /// that failed, so that it is still to be done.
  Future<bool> settle({required UnclaimedChanges kept}) async {
    final unclaimed = _unclaimed;
    if (unclaimed == null || _isOver) return true;

    final keptIds = {for (final transaction in kept.transactions) transaction.localId};
    final previousTransfer = UnansweredTransferStore(userId: _previousUserId ?? '');
    final ownTransfer = UnansweredTransferStore(userId: userId ?? '');
    try {
      for (final transaction in unclaimed.transactions) {
        if (keptIds.contains(transaction.localId)) continue;
        await DatabaseHelper.instance.deleteTransaction(transaction.localId);
      }
      final transfer = kept.transfer;
      final isAlreadyOwn = previousTransfer.userId == ownTransfer.userId;
      if (transfer != null && !isAlreadyOwn) {
        await ownTransfer.save(transfer);
        if (await ownTransfer.load() == null) return false;
      }
      // A known user finds a transfer discarded here again
      final staysStored = transfer == null ? _isAccountId(_previousUserId) : isAlreadyOwn;
      if (!staysStored) await previousTransfer.clear();
      final prefs = await SharedPreferences.getInstance();
      if (_isOver) return true;
      await prefs.setString(_ownerKey, _owner);
      await prefs.remove(_openQuestionKey);
    } catch (e) {
      LogService.instance.warning('Session', 'Could not settle unsent changes: ${e.runtimeType}');
      return false;
    }
    _unclaimed = null;
    _changes.announce();
    return true;
  }

  /// Whether [userId] tells one person from another for sure: an API key can be
  /// renewed.
  static bool _isAccountId(String? userId) =>
      userId != null && userId.isNotEmpty && !userId.startsWith(_keyPrefix);

  static Future<void> _deleteStored() async {
    await Future.wait([
      _attempt('the stored logos', MerchantLogoFiles.deleteAll),
      _attempt('stored data', _deletePreferences),
    ]);
  }

  static Future<void> _deletePreferences() async {
    final prefs = await SharedPreferences.getInstance();
    final outdated = prefs.getKeys().where(
          (key) => key.startsWith(_storagePrefix) && !_survivingKeys.any(key.startsWith),
        );
    for (final key in outdated.toList()) {
      await prefs.remove(key);
    }
  }

  static Future<void> _deleteSentRows() async {
    await DatabaseHelper.instance.clearSyncedTransactions();
    await DatabaseHelper.instance.clearAccounts();
  }

  static Future<void> _attempt(String target, Future<void> Function() delete) async {
    try {
      await delete();
    } catch (e) {
      LogService.instance.warning('Session', 'Could not delete $target: ${e.runtimeType}');
    }
  }

  static String _digest(String apiKey) =>
      '$_keyPrefix${const Uuid().v5(Namespace.url.value, apiKey)}';

  @visibleForTesting
  static void reset() {
    _current = Session._(userId: null);
    _cleaning = null;
    lastShown = null;
  }
}

class _Announcer extends ChangeNotifier {
  void announce() => notifyListeners();
}

/// Tells users apart, also those signed in with an API key. Null when nobody is
/// signed in.
String? signedInUserOf(AuthProvider auth) =>
    auth.isAuthenticated ? auth.user?.id ?? Session.current.userId ?? '' : null;
