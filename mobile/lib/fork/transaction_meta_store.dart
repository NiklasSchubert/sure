import 'dart:async';
import 'dart:convert';


import '../services/log_service.dart';
import '../services/transactions_service.dart';
import 'session.dart';

const oneTimeKind = 'one_time';

/// Server fields upstream's offline cache drops. Kept beside the cache instead of
/// in it so the fork does not have to thread new fields through every upstream
/// model constructor and merge path.
class TransactionMeta {
  // Sure's Transaction::BUDGET_EXCLUDED_KINDS minus one_time, which is real spending
  static const _movementKinds = {'funds_movement', 'cc_payment'};

  final String? kind;
  final bool excluded;
  final bool splitParent;
  final bool pending;
  final String? otherAccountName;
  final String? transferId;

  /// An auto-match waiting for the user to confirm or reject it.
  final bool transferPending;

  /// The web's "Transfer?" hint: an opposite transaction could pair with it.
  final bool transferHint;

  /// The web's "Duplicate?" hint: the pending transaction has probably been booked.
  final bool possibleDuplicate;

  /// The web's `Entry#linked?`, except for transactions created in this app:
  /// those carry its idempotency key where others have the bank's id. Null
  /// when cached before this was recorded.
  final bool? isLinked;

  const TransactionMeta({
    this.kind,
    this.excluded = false,
    this.splitParent = false,
    this.pending = false,
    this.otherAccountName,
    this.transferId,
    this.transferPending = false,
    this.transferHint = false,
    this.possibleDuplicate = false,
    this.isLinked,
  });

  static const unknown = TransactionMeta();

  factory TransactionMeta.fromApiJson(Map<String, dynamic> json) {
    final transfer = json['transfer'];
    final otherAccount = transfer is Map ? transfer['other_account'] : null;
    final otherAccountName = otherAccount is Map ? otherAccount['name'] : null;
    final transferId = transfer is Map ? transfer['id'] : null;
    final transferStatus = transfer is Map ? transfer['status'] : null;

    return TransactionMeta(
      kind: json['kind']?.toString(),
      excluded: json['excluded'] == true,
      splitParent: json['split_parent'] == true,
      pending: json['pending'] == true,
      otherAccountName: otherAccountName?.toString(),
      transferId: transferId?.toString(),
      transferPending: transferStatus == 'pending',
      transferHint: json['transfer_hint'] == true,
      possibleDuplicate: json['possible_duplicate'] == true,
      isLinked: _isLinked(json),
    );
  }

  static bool? _isLinked(Map<String, dynamic> json) {
    if (!json.containsKey('external_id')) return null;
    final externalId = json['external_id']?.toString().trim() ?? '';
    return externalId.isNotEmpty && json['source'] != TransactionsService.mobileIdempotencySource;
  }

  factory TransactionMeta.fromStored(Map<String, dynamic> json) {
    return TransactionMeta(
      kind: json['k'] as String?,
      excluded: json['e'] == true,
      splitParent: json['s'] == true,
      pending: json['p'] == true,
      otherAccountName: json['o'] as String?,
      transferId: json['t'] as String?,
      transferPending: json['tp'] == true,
      transferHint: json['h'] == true,
      possibleDuplicate: json['d'] == true,
      isLinked: json['l'] as bool?,
    );
  }

  Map<String, dynamic> toStored() => {
        if (kind != null) 'k': kind,
        if (excluded) 'e': true,
        if (splitParent) 's': true,
        if (pending) 'p': true,
        if (otherAccountName != null) 'o': otherAccountName,
        if (transferId != null) 't': transferId,
        if (transferPending) 'tp': true,
        if (transferHint) 'h': true,
        if (possibleDuplicate) 'd': true,
        if (isLinked != null) 'l': isLinked,
      };

  bool get isTransfer => _movementKinds.contains(kind);

  bool get isOneTime => kind == oneTimeKind;

  bool get isConfirmedTransfer => transferId != null && !transferPending;

  bool get countsTowardsTotals => !excluded && !splitParent && !isTransfer;

  @override
  bool operator ==(Object other) =>
      other is TransactionMeta &&
      other.kind == kind &&
      other.excluded == excluded &&
      other.splitParent == splitParent &&
      other.pending == pending &&
      other.otherAccountName == otherAccountName &&
      other.transferId == transferId &&
      other.transferPending == transferPending &&
      other.transferHint == transferHint &&
      other.possibleDuplicate == possibleDuplicate &&
      other.isLinked == isLinked;

  @override
  int get hashCode => Object.hash(
        kind,
        excluded,
        splitParent,
        pending,
        otherAccountName,
        transferId,
        transferPending,
        transferHint,
        possibleDuplicate,
        isLinked,
      );
}

class TransactionMetaStore implements LocalData {
  static const _prefsKey = 'fork.transaction_meta.v1';

  TransactionMetaStore._();

  static TransactionMetaStore get instance => Session.current.keep(TransactionMetaStore._);

  final _session = Session.current;

  final Map<String, TransactionMeta> _byId = {};
  final Set<String> _resolvedDuplicateIds = {};
  final Set<String> _endedTransferIds = {};
  Future<void>? _loading;
  bool _flushScheduled = false;
  int _revision = 0;

  /// Another number after every change.
  int get revision => _revision;

  TransactionMeta get(String? transactionId) =>
      _byId[transactionId] ?? TransactionMeta.unknown;

  Future<void> load() => _loading ??= _load();

  void record(Map<String, dynamic> apiJson) {
    final id = apiJson['id']?.toString();
    if (id == null || id.isEmpty) return;

    final isResolved = _resolvedDuplicateIds.contains(id);
    final recorded =
        TransactionMeta.fromApiJson({...apiJson, if (isResolved) 'possible_duplicate': false});
    final isInEndedTransfer = _endedTransferIds.contains(recorded.transferId);
    _put(id, isInEndedTransfer ? _withoutTransfer(recorded) : recorded);
  }

  /// Makes both halves ordinary transactions for good: a sync that is already
  /// running can still return them as a transfer.
  void endTransfer(String transferId) {
    _endedTransferIds.add(transferId);
    final halves = [
      for (final MapEntry(key: id, value: meta) in _byId.entries)
        if (meta.transferId == transferId) (id: id, meta: meta),
    ];
    for (final half in halves) {
      _put(half.id, _withoutTransfer(half.meta));
    }
  }

  // Like the server, which leaves the kind of a pending auto-match alone
  static TransactionMeta _withoutTransfer(TransactionMeta meta) {
    final stored = meta.toStored()
      ..remove('t')
      ..remove('tp')
      ..remove('o');
    return TransactionMeta.fromStored({
      ...stored,
      if (meta.isConfirmedTransfer) 'k': 'standard',
    });
  }

  /// Drops the duplicate hint for good: the server never suggests another
  /// booking, but a sync that is already running can still return the hint.
  void resolveDuplicate(String id) {
    _resolvedDuplicateIds.add(id);
    final stored = get(id).toStored()..remove('d');
    _put(id, TransactionMeta.fromStored(stored));
  }

  /// Puts back what a change on this device set, after a sync that started
  /// before it recorded the old state. Null leaves a field as it is.
  void restoreReporting(String id, {required String? kind, required bool? excluded}) {
    final meta = get(id);
    final isExcluded = excluded ?? meta.excluded;
    final stored = meta.toStored()..remove('e');
    _put(
      id,
      TransactionMeta.fromStored({
        ...stored,
        if (kind != null) 'k': kind,
        if (isExcluded) 'e': true,
      }),
    );
  }

  @override
  void clear() {
    _revision++;
    _byId.clear();
    _resolvedDuplicateIds.clear();
    _endedTransferIds.clear();
  }

  void forget(Iterable<String> ids) {
    ids.forEach(_byId.remove);
    _revision++;
    _scheduleFlush();
  }

  void _put(String id, TransactionMeta meta) {
    if (_byId[id] == meta) return;

    _byId[id] = meta;
    _revision++;
    _scheduleFlush();
  }

  Future<void> _load() async {
    try {
      final raw = await _session.read(_prefsKey);
      if (raw == null) return;

      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      decoded.forEach((id, stored) {
        // Entries recorded from a fresh API response win over the persisted copy
        _byId.putIfAbsent(
          id,
          () => TransactionMeta.fromStored(stored as Map<String, dynamic>),
        );
      });
      _revision++;
    } catch (e) {
      LogService.instance.warning(
        'TransactionMetaStore',
        'Could not load transaction metadata: ${e.runtimeType}',
      );
    }
  }

  void _scheduleFlush() {
    if (_flushScheduled) return;
    _flushScheduled = true;
    // Coalesces the hundreds of records a sync produces into one write
    scheduleMicrotask(() async {
      _flushScheduled = false;
      await _flush();
    });
  }

  Future<void> _flush() async {
    try {
      await load();
      final encoded = jsonEncode(
        _byId.map((id, meta) => MapEntry(id, meta.toStored())),
      );
      await _session.write(_prefsKey, encoded);
    } catch (e) {
      LogService.instance.warning(
        'TransactionMetaStore',
        'Could not persist transaction metadata: ${e.runtimeType}',
      );
    }
  }
}
