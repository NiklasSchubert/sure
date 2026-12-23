import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';

import '../models/transaction_tag.dart';
import '../providers/tags_provider.dart';
import '../providers/transactions_provider.dart';
import '../services/database_helper.dart';
import '../services/log_service.dart';
import 'session.dart';
import 'api/fork_api_client.dart';
import 'tag_cache.dart';
import 'tag_edit_service.dart';

List<TransactionTag> withReplacements(List<TransactionTag> tags, TagReplacements replacements) {
  return [
    ...tags.where((tag) => !replacements.containsKey(tag.id)),
    for (final MapEntry(key: id, value: replacement) in replacements.entries)
      if (replacement != null && replacement.id == id) replacement,
  ];
}

/// Brings everything that shows tags up to date after a change. It does not
/// depend on any screen, so a change is published even when the user leaves.
class TagChangePublisher {
  final TagsProvider _tagsProvider;
  final TransactionsProvider _transactionsProvider;
  final TagEditService _service;
  final TagCache _cache;
  final DatabaseHelper _database;
  final Session _session = Session.current;

  TagChangePublisher({
    required TagsProvider tagsProvider,
    required TransactionsProvider transactionsProvider,
    TagEditService? service,
    TagCache? cache,
    DatabaseHelper? database,
  })  : _tagsProvider = tagsProvider,
        _transactionsProvider = transactionsProvider,
        _service = service ?? TagEditService(),
        _cache = cache ?? TagCache.instance,
        _database = database ?? DatabaseHelper.instance;

  factory TagChangePublisher.of(BuildContext context) => TagChangePublisher(
        tagsProvider: context.read<TagsProvider>(),
        transactionsProvider: context.read<TransactionsProvider>(),
      );

  /// Loads the tags and publishes what changed unnoticed, on the web or by a
  /// request whose answer got lost.
  ///
  /// @throws [ForkApiException]
  Future<void> refresh({required String accessToken}) async {
    final revision = ++_cache.revision;
    bool isOvertaken() => revision != _cache.revision || _session.isOver;

    final List<TransactionTag> fetched;
    try {
      fetched = await _service.fetchAll(accessToken: accessToken);
      await _cache.load();
    } on ForkApiException {
      if (isOvertaken()) return;
      rethrow;
    }
    if (isOvertaken()) return;

    final known = _cache.tags;
    final fetchedById = {for (final tag in fetched) tag.id: tag};
    final gone = {
      for (final tag in known)
        if (!fetchedById.containsKey(tag.id))
          tag.id: fetchedById[_cache.unconfirmedReplacements[tag.id]?.id],
    };
    final isUpToDate = encodeTags(known) == encodeTags(fetched) && !_isProviderOutdated(fetched);

    await _cache.replace(fetched);
    if (isUpToDate || _session.isOver) return;

    _confirm(gone);
    await _updateCachedTransactions(gone);
    if (_session.isOver) return;
    await Future.wait([
      _reloadProvider(accessToken),
      _reloadTransactions(accessToken, sync: _affectsTransactions(known, fetched)),
    ]);
  }

  /// Completes with the answer to [request]. When it fails the tags are loaded
  /// again, so that the user does not go on with outdated ones. [expected] is
  /// what it does to the tags, for the case that only its answer got lost.
  ///
  /// @throws [ForkApiException]
  Future<T> write<T>(
    Future<T> Function() request, {
    required String accessToken,
    TagReplacements expected = const {},
  }) async {
    try {
      return await request();
    } on ForkApiException catch (e) {
      if (_mayHaveSucceeded(e)) {
        _cache.unconfirmedReplacements = {..._cache.unconfirmedReplacements, ...expected};
      }
      unawaited(_refreshIfPossible(accessToken));
      rethrow;
    }
  }

  // No answer, a gateway's error or an unreadable body
  static bool _mayHaveSucceeded(ForkApiException error) {
    final statusCode = error.statusCode;
    return statusCode == null || statusCode < 300 || statusCode >= 500;
  }

  Future<void> _refreshIfPossible(String accessToken) async {
    try {
      await refresh(accessToken: accessToken);
    } on ForkApiException {
      // The user already knows that the request failed
    }
  }

  /// Publishes a successful change.
  Future<void> publish({
    required String accessToken,
    required TagReplacements replacements,
  }) async {
    if (_session.isOver) return;
    final revision = ++_cache.revision;
    _confirm(replacements);
    await _cache.load();
    final known = _cache.tags;
    final changed = withReplacements(known, replacements);
    // Otherwise a new tag would pass for the complete list
    if (_cache.hasList) await _cache.replace(changed);
    await _updateCachedTransactions(replacements);
    if (_session.isOver) return;

    // Side by side, so that a slow server does not keep old data on screen
    await Future.wait([
      _reloadProvider(accessToken),
      _reloadTransactions(accessToken, sync: _affectsTransactions(known, changed)),
      _reloadCache(accessToken, revision),
    ]);
  }

  Future<void> _reloadCache(String accessToken, int revision) async {
    try {
      final fetched = await _service.fetchAll(accessToken: accessToken);
      if (revision == _cache.revision) await _cache.replace(fetched);
    } on ForkApiException {
      // The change itself is saved, so go on with what is known about it
    }
  }

  void _confirm(TagReplacements replacements) {
    _cache.unconfirmedReplacements = {
      for (final MapEntry(:key, :value) in _cache.unconfirmedReplacements.entries)
        if (!replacements.containsKey(key)) key: value,
    };
  }

  bool _isProviderOutdated(List<TransactionTag> tags) =>
      _tagsProvider.hasFetched && encodeTags(_tagsProvider.tags) != encodeTags(tags);

  // Whether a tag is gone or renamed; transactions do not know its color
  static bool _affectsTransactions(List<TransactionTag> before, List<TransactionTag> after) {
    final namesAfter = {for (final tag in after) tag.id: tag.name};
    return before.any((tag) => namesAfter[tag.id] != tag.name);
  }

  Future<void> _reloadProvider(String accessToken) async {
    final hasOutdatedLoad = _tagsProvider.isLoading;
    _tagsProvider.clear();
    if (hasOutdatedLoad) {
      // It brings back the old list
      await _tagsProviderIdle();
      if (_session.isOver) return;
      _tagsProvider.clear();
    }
    await _tagsProvider.fetchTags(accessToken: accessToken);
  }

  Future<void> _reloadTransactions(String accessToken, {required bool sync}) async {
    await _transactionsProvider.fetchTransactions(accessToken: accessToken);
    if (_session.isOver) return;

    // A sync that was already running can write the old tag back
    if (sync) {
      unawaited(
        _transactionsProvider.fetchTransactions(accessToken: accessToken, forceSync: true),
      );
    }
  }

  Future<void> _tagsProviderIdle() async {
    while (_tagsProvider.isLoading) {
      final changed = Completer<void>();
      void onChange() {
        if (!changed.isCompleted) changed.complete();
      }

      _tagsProvider.addListener(onChange);
      await changed.future;
      _tagsProvider.removeListener(onChange);
    }
  }

  // Includes transactions not uploaded yet: the server would refuse them with
  // a tag that no longer exists
  Future<void> _updateCachedTransactions(TagReplacements replacements) async {
    try {
      for (final listed in await _database.getTransactions()) {
        if (_session.isOver) return;
        if (_changedTagColumns(listed, replacements) == null) continue;

        // An upload or edit may have changed the row since it was listed
        final localId = listed['local_id'] as String;
        final row = await _database.getTransactionByLocalId(localId);
        final changed = row == null ? null : _changedTagColumns(row, replacements);
        if (row == null || changed == null) continue;

        // SQLite leaves the other columns alone, the store on the web does not
        await _database.updateTransaction(localId, kIsWeb ? {...row, ...changed} : changed);
      }
    } catch (e) {
      LogService.instance.warning(
        'TagChangePublisher',
        'Could not update cached transactions: ${e.runtimeType}',
      );
    }
  }

  /// Null when the row is up to date. A row keeps the names of its tags, so
  /// this also covers renamed tags.
  Map<String, String>? _changedTagColumns(
    Map<String, dynamic> row,
    TagReplacements replacements,
  ) {
    final currentNamesById = {for (final tag in _cache.tags) tag.id: tag.name};
    final names = _decodeStrings(row['tag_names']);

    // By id, so that a tag which was already there does not appear twice
    final namesById = <String, String>{};
    for (final (index, id) in _decodeStrings(row['tag_ids']).indexed) {
      final replacement = replacements[id];
      if (replacement != null) {
        namesById[replacement.id] = replacement.name;
      } else if (!replacements.containsKey(id)) {
        namesById[id] = currentNamesById[id] ?? names.elementAtOrNull(index) ?? '';
      }
    }

    final columns = {
      'tag_ids': jsonEncode(namesById.keys.toList()),
      'tag_names': jsonEncode(namesById.values.toList()),
    };
    final isUpToDate = columns.entries.every((column) => (row[column.key] ?? '[]') == column.value);
    return isUpToDate ? null : columns;
  }

  static List<String> _decodeStrings(Object? encoded) =>
      encoded is String ? (jsonDecode(encoded) as List<dynamic>).cast<String>() : const [];
}
