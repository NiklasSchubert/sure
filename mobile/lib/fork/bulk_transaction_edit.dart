import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../l10n/app_localizations.dart';
import '../models/category.dart' as models;
import '../models/offline_transaction.dart';
import '../providers/auth_provider.dart';
import '../providers/transactions_provider.dart';
import 'busy.dart';
import 'category_picker_sheet.dart';
import 'session.dart';
import 'strings/bulk_edit_strings.dart';
import 'strings/upstream_texts.dart';
import 'snack_bars.dart';
import 'tag_creation.dart';
import 'tag_picker_sheet.dart';
import 'transaction_meta_store.dart';

typedef _Update = Future<bool> Function(
  TransactionsProvider provider,
  String accessToken,
  OfflineTransaction transaction,
);

// Only its split can change a split part
bool _isSplitChild(OfflineTransaction transaction) => transaction.splitChild == true;

// Transfers have no category
bool _canTakeCategory(OfflineTransaction transaction) =>
    !_isSplitChild(transaction) &&
    !TransactionMetaStore.instance.get(transaction.id).isTransfer;

/// The transactions that have a tag outside [tagIds], which setting
/// [tagIds] would remove.
List<OfflineTransaction> transactionsLosingTags(
  List<OfflineTransaction> transactions,
  Set<String> tagIds,
) {
  return transactions
      .where((transaction) => !tagIds.containsAll(transaction.tagIds))
      .toList();
}

/// Lets the user pick one category for all [transactions]. Returns true when
/// any transaction was changed. [onWorkingChanged] tells when the change itself
/// begins and ends.
Future<bool> setCategoryOnTransactions(
  BuildContext context, {
  required List<OfflineTransaction> transactions,
  required List<models.Category> categories,
  ValueChanged<bool>? onWorkingChanged,
}) async {
  final picked = await showCategoryPicker(context, categories: categories);
  if (picked == null || !context.mounted) return false;

  final changeable = transactions.where(_canTakeCategory).toList();
  return _updateEach(
    context,
    changeable,
    skippedCount: transactions.length - changeable.length,
    onWorkingChanged: onWorkingChanged,
    update: (provider, accessToken, transaction) => provider.updateTransaction(
      accessToken: accessToken,
      transaction: transaction,
      categoryId: picked.categoryId,
      clearCategory: picked.categoryId == null,
    ),
  );
}

/// Lets the user pick the tags all [transactions] get instead of their own,
/// warning first when that removes any. Returns true when any transaction
/// was changed. [onWorkingChanged] tells when the change itself begins and ends.
Future<bool> setTagsOnTransactions(
  BuildContext context, {
  required List<OfflineTransaction> transactions,
  required Map<String, String> tagNamesById,
  ValueChanged<bool>? onWorkingChanged,
}) async {
  final changeable = transactions.where((t) => !_isSplitChild(t)).toList();
  final tagIdSets = [for (final transaction in changeable) transaction.tagIds.toSet()];
  final sharedTagIds = tagIdSets.isEmpty
      ? <String>{}
      : tagIdSets.reduce((shared, tagIds) => shared.intersection(tagIds));

  final picked = await showTagPicker(
    context,
    tagNamesById: tagNamesById,
    selectedIds: sharedTagIds,
    onNewTag: (onCreated) => openNewTagForm(context, onCreated: onCreated),
  );
  if (picked == null || !context.mounted) return false;

  final losing = transactionsLosingTags(changeable, picked);
  if (losing.isNotEmpty) {
    final names = [for (final transaction in losing) transaction.name];
    final confirmed = await _confirmOverwrite(context, names);
    if (!confirmed || !context.mounted) return false;
  }

  return _updateEach(
    context,
    changeable,
    skippedCount: transactions.length - changeable.length,
    onWorkingChanged: onWorkingChanged,
    update: (provider, accessToken, transaction) => provider.updateTransaction(
      accessToken: accessToken,
      transaction: transaction,
      tagIds: picked.toList(),
    ),
  );
}

// One request at a time: the API changes neither categories nor tags in bulk
Future<bool> _updateEach(
  BuildContext context,
  List<OfflineTransaction> transactions, {
  required int skippedCount,
  required ValueChanged<bool>? onWorkingChanged,
  required _Update update,
}) {
  final strings = BulkEditStrings.of(context);
  final locale = Localizations.localeOf(context);
  final messenger = ScaffoldMessenger.of(context);
  final provider = context.read<TransactionsProvider>();
  final auth = context.read<AuthProvider>();
  return tellingWork(onWorkingChanged, () async {
    final accessToken = await auth.getValidAccessToken();
    if (accessToken == null) {
      messenger.showError(strings.signInAgain);
      return false;
    }

    final session = Session.current;
    var updatedCount = 0;
    String? lastFailure;
    for (final transaction in transactions) {
      if (session.isOver) return false;
      if (await update(provider, accessToken, transaction)) {
        updatedCount++;
      } else {
        lastFailure = provider.error;
      }
    }

    final result = strings.updateResult(
      updated: updatedCount,
      failed: transactions.length - updatedCount,
      skipped: skippedCount,
    );
    final message = [
      result,
      if (lastFailure != null) translatedTo(locale, lastFailure),
    ].join('. ');
    final hasFailed = updatedCount < transactions.length;
    if (hasFailed) {
      messenger.showError(message);
    } else {
      messenger.showSnackBar(SnackBar(content: Text(message)));
    }
    return updatedCount > 0;
  });
}

Future<bool> _confirmOverwrite(BuildContext context, List<String> transactionNames) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (context) {
      final l = AppLocalizations.of(context);
      final strings = BulkEditStrings.of(context);
      return AlertDialog(
        title: Text(strings.overwriteTagsTitle),
        content: Text(strings.tagOverwriteWarning(transactionNames)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(l.commonCancel),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(strings.apply),
          ),
        ],
      );
    },
  );
  return confirmed == true;
}
