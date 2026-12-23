import 'package:flutter/material.dart';

import '../models/offline_transaction.dart';
import '../services/database_helper.dart';
import '../services/log_service.dart';
import 'strings/unsent_changes_strings.dart';

/// New and deleted transactions the server does not know about yet, also those
/// it refused.
Future<List<OfflineTransaction>> loadUnsentChanges() async {
  final rows = await DatabaseHelper.instance.getTransactions();
  return rows
      .map(OfflineTransaction.fromDatabaseMap)
      .where((transaction) => transaction.syncStatus != SyncStatus.synced)
      .toList();
}

/// The [question] of a dialog, and what happens to unsent changes when there
/// are any.
class UnsentChangesWarning extends StatefulWidget {
  final String question;
  final String Function(UnsentChangesStrings strings, int count) _warning;

  UnsentChangesWarning.signOut(this.question, {super.key})
      : _warning = ((strings, count) => strings.signOutWarning(count));

  UnsentChangesWarning.clearData(this.question, {super.key})
      : _warning = ((strings, count) => strings.clearDataWarning(count));

  @override
  State<UnsentChangesWarning> createState() => _UnsentChangesWarningState();
}

class _UnsentChangesWarningState extends State<UnsentChangesWarning> {
  int _count = 0;

  @override
  void initState() {
    super.initState();
    _countChanges();
  }

  Future<void> _countChanges() async {
    try {
      final unsent = await loadUnsentChanges();
      if (mounted) setState(() => _count = unsent.length);
    } catch (e) {
      LogService.instance.warning('UnsentChanges', 'Could not count them: ${e.runtimeType}');
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_count == 0) return Text(widget.question);
    final warning = widget._warning(UnsentChangesStrings.of(context), _count);
    return SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 12,
        children: [
          Text(widget.question),
          Text(warning, style: TextStyle(color: Theme.of(context).colorScheme.error)),
        ],
      ),
    );
  }
}
