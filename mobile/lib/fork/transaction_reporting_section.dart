import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';
import '../models/offline_transaction.dart';
import '../models/transaction.dart';
import 'busy.dart';
import 'strings/transaction_reporting_strings.dart';
import 'transaction_figures.dart';
import 'transaction_meta_store.dart';
import 'transaction_reporting_saver.dart';

/// "Exclude" and "One-time" from the settings of the web's drawer. Each saves
/// at once: a part of a split can be excluded, but its page has no save button.
class TransactionReportingSection extends StatefulWidget {
  final TransactionFigures figures;

  /// False for a part of a split, which takes no one-time mark.
  final bool isEditable;

  /// Whether the page is saving, these switches included.
  final bool isSaving;

  /// Nothing else on the page may change the transaction meanwhile: the answer
  /// that comes last would put back what the other one changed.
  final ValueChanged<bool> onSavingChanged;

  const TransactionReportingSection({
    super.key,
    required this.figures,
    required this.isEditable,
    required this.isSaving,
    required this.onSavingChanged,
  });

  @override
  State<TransactionReportingSection> createState() => _TransactionReportingSectionState();
}

class _TransactionReportingSectionState extends State<TransactionReportingSection>
    with AutomaticKeepAliveClientMixin {
  /// What the server last answered here, null before the first change.
  Transaction? _answered;
  ({ReportingSwitch which, bool isOn})? _saving;
  String? _failure;

  OfflineTransaction get _transaction => widget.figures.transaction;
  TransactionMeta get _meta => TransactionMetaStore.instance.get(_transaction.id);
  String? get _kind => _answered?.kind ?? _meta.kind;

  // Scrolling away must not forget a change that is still being saved
  @override
  bool get wantKeepAlive => true;

  bool _isOn(ReportingSwitch which) {
    final saving = _saving;
    if (saving != null && saving.which == which) return saving.isOn;

    final answered = _answered;
    if (answered != null) return which.isOnIn(answered);
    return switch (which) {
      ReportingSwitch.excluded => _meta.excluded,
      ReportingSwitch.oneTime => _meta.isOneTime,
    };
  }

  Future<void> _switch(ReportingSwitch which, bool isOn) async {
    final id = _transaction.id;
    if (_saving != null || widget.isSaving || id == null) return;

    final saver = TransactionReportingSaver.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final page = ModalRoute.of(context);
    final losesTransferKind =
        which == ReportingSwitch.oneTime && isOn && transferKinds.contains(_kind);
    setState(() {
      _saving = (which: which, isOn: isOn);
      _failure = null;
    });

    if (losesTransferKind && !await _confirmTransfer()) {
      if (mounted) setState(() => _saving = null);
      return;
    }

    if (!mounted) return;

    widget.onSavingChanged(true);
    final outcome = await saver.save(which, isOn, id: id, before: _transaction);
    final failure = outcome.failure;
    final isPageOpen = page?.isCurrent ?? false;
    if (failure != null && !isPageOpen) {
      messenger.showSnackBar(SnackBar(content: Text(failure)));
    }
    if (!mounted) return;

    setState(() {
      _answered = outcome.current ?? _answered;
      _saving = null;
      _failure = failure;
    });
    widget.onSavingChanged(false);
  }

  Future<bool> _confirmTransfer() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) {
        final strings = TransactionReportingStrings.of(context);
        return AlertDialog(
          title: Text(strings.oneTimeTransferTitle),
          content: Text(strings.oneTimeTransferWarning),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(AppLocalizations.of(context).commonCancel),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(strings.markAsOneTime),
            ),
          ],
        );
      },
    );
    return confirmed ?? false;
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final isSynced = _transaction.id != null && _transaction.syncStatus == SyncStatus.synced;
    final isKnown = _kind != null;
    if (!isSynced || !isKnown) return const SizedBox.shrink();

    final strings = TransactionReportingStrings.of(context);
    final isSplitParent = widget.figures.lock == FigureLock.split;
    final failure = _failure;

    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!isSplitParent)
            _tile(
              ReportingSwitch.excluded,
              title: strings.exclude,
              description: strings.excludeDescription,
            ),
          if (widget.isEditable)
            _tile(
              ReportingSwitch.oneTime,
              title: strings.oneTime(isIncome: _transaction.isIncome),
              description: strings.oneTimeDescription,
            ),
          if (failure != null)
            Text(failure, style: TextStyle(color: Theme.of(context).colorScheme.error)),
        ],
      ),
    );
  }

  Widget _tile(ReportingSwitch which, {required String title, required String description}) {
    final isBusy = _saving != null || widget.isSaving;
    // Not while the user is still asked about a transfer
    final isBeingSaved = _saving?.which == which && widget.isSaving;
    return SwitchListTile(
      key: ValueKey(which),
      contentPadding: EdgeInsets.zero,
      title: BusySwitchTitle(title, isBusy: isBeingSaved),
      subtitle: Text(description),
      value: _isOn(which),
      onChanged: isBusy ? null : (isOn) => _switch(which, isOn),
    );
  }
}
