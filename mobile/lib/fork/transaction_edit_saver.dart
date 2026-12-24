import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/transaction.dart';
import '../providers/transactions_provider.dart';
import '../services/connectivity_service.dart';
import 'account_recalculation.dart';
import 'api/fork_api_client.dart';
import 'strings/transaction_edit_strings.dart';
import 'transaction_edit_publisher.dart';
import 'transaction_edit_service.dart';
import 'transaction_figures.dart';

/// Everything the detail page of a transaction holds.
class TransactionEdits {
  final TransactionFigures figures;
  final String name;
  final String notes;
  final String? categoryId;
  final String? merchantId;
  final Set<String> tagIds;

  const TransactionEdits({
    required this.figures,
    required this.name,
    required this.notes,
    required this.categoryId,
    required this.merchantId,
    required this.tagIds,
  });

  /// Only what differs, and the fields in [resent]: sending the rest could undo
  /// what a rule or another person changed since the page was opened.
  Map<String, Object?> changesTo(Transaction transaction, {Set<String> resent = const {}}) {
    final fields = <String, Object?>{
      'name': name,
      'notes': notes,
      'category_id': categoryId,
      'merchant_id': merchantId,
      'tag_ids': tagIds.toList(),
    };
    final figureChanges = figures.changes(resent: resent);
    return {
      for (final MapEntry(key: field, value: entered) in fields.entries)
        if (resent.contains(field) || !_holds(transaction, field, entered)) field: entered,
      ...figureChanges,
      // Keeps a later bank sync from replacing them, as an edit on the web does
      if (figureChanges.isNotEmpty) 'user_modified': true,
    };
  }
}

/// Whether [transaction] has what was [sent] for [field].
bool _holds(Transaction transaction, String field, Object? sent) => switch (field) {
      'name' => transaction.name.trim() == sent,
      'notes' => (transaction.notes ?? '').trim() == sent,
      'category_id' => transaction.categoryId == sent,
      'merchant_id' => transaction.merchantId == sent,
      'tag_ids' => sent is List<String> && setEquals(transaction.tagIds.toSet(), sent.toSet()),
      'date' => transaction.date == sent,
      'amount' => exactAmountOf(transaction) == sent,
      'nature' => transaction.nature == sent,
      _ => true,
    };

/// Saves the detail page of a transaction, and finishes that even when the
/// user leaves the page meanwhile.
class TransactionEditSaver {
  final TransactionEditStrings strings;
  final ScaffoldMessengerState messenger;
  final TransactionEditPublisher publisher;
  final TransactionEditService service;
  final bool Function() isOffline;
  final ModalRoute<Object?>? page;

  /// What the server may hold since the page was opened, so that going back to
  /// an old value is sent as well.
  Set<String> _sentFields = const {};

  /// Whether undoing an edit has to be saved as well.
  bool get mayHaveSentChanges => _sentFields.isNotEmpty;

  TransactionEditSaver({
    required this.strings,
    required this.messenger,
    required this.publisher,
    required this.service,
    required this.isOffline,
    this.page,
  });

  factory TransactionEditSaver.of(BuildContext context) {
    final connectivity = context.read<ConnectivityService?>();
    return TransactionEditSaver(
      strings: TransactionEditStrings.of(context),
      messenger: ScaffoldMessenger.of(context),
      publisher: TransactionEditPublisher(
        transactionsProvider: context.read<TransactionsProvider>(),
        recalculations: AccountRecalculations.maybeOf(context),
      ),
      service: TransactionEditService(),
      isOffline: () => connectivity?.isOffline ?? false,
      page: ModalRoute.of(context),
    );
  }

  /// Tells the user how it went and returns whether [edits] are saved.
  Future<bool> save({
    required String accessToken,
    required Transaction transaction,
    required TransactionEdits edits,
  }) async {
    if (edits.figures.hasBlockedEntries) return _refuseBlocked(edits.figures);

    final id = transaction.id;
    final changes = edits.changesTo(transaction, resent: _sentFields);
    if (id == null || changes.isEmpty) return true;
    if (isOffline()) return _fail(strings.offline);

    final sentBefore = _sentFields;
    _sentFields = {...sentBefore, ...changes.keys};
    try {
      final saved = await service.update(accessToken: accessToken, id: id, changes: changes);
      await publisher.publish(accessToken: accessToken, before: transaction, saved: saved);
      return _succeed();
    } on ForkApiException catch (e) {
      if (e.mayHaveSucceeded) {
        return _checkOutcome(
          accessToken: accessToken,
          transaction: transaction,
          id: id,
          sent: changes,
          figures: edits.figures,
        );
      }
      _sentFields = sentBefore;
      final isOutdated = e.statusCode == 404 || e.statusCode == 422;
      if (isOutdated) publisher.syncInBackground(accessToken: accessToken);
      return _fail(strings.failure(e));
    }
  }

  Future<bool> _checkOutcome({
    required String accessToken,
    required Transaction transaction,
    required String id,
    required Map<String, Object?> sent,
    required TransactionFigures figures,
  }) async {
    try {
      final current = await service.fetch(accessToken: accessToken, id: id);
      await publisher.publish(accessToken: accessToken, before: transaction, saved: current);
      final isSaved = sent.entries.every((field) => _holds(current, field.key, field.value));
      if (isSaved) return _succeed();
      return figures.hasBlockedEntries ? _refuseBlocked(figures) : _fail(strings.saveUnconfirmed);
    } on ForkApiException catch (e) {
      publisher.syncInBackground(accessToken: accessToken);
      const figureFields = {'date', 'amount', 'nature'};
      if (sent.keys.any(figureFields.contains)) {
        publisher.recalculate(accessToken: accessToken, accountId: transaction.accountId);
      }
      final isGone = e.statusCode == 404;
      return _fail(isGone ? strings.failure(e) : strings.saveUnconfirmed);
    }
  }

  void leavePage() {
    // A closing page is still mounted, and another pop would close the one below
    final openPage = page;
    if (openPage != null && openPage.isCurrent) openPage.navigator?.pop(true);
  }

  bool _refuseBlocked(TransactionFigures figures) {
    final reason = strings.entriesDiscarded(figures.lock);
    figures.discardBlockedEntries();
    return _fail(reason);
  }

  bool _succeed() {
    messenger.showSnackBar(SnackBar(content: Text(strings.saved), backgroundColor: Colors.green));
    return true;
  }

  bool _fail(String reason) {
    messenger.showSnackBar(SnackBar(content: Text(reason), backgroundColor: Colors.red));
    return false;
  }
}
