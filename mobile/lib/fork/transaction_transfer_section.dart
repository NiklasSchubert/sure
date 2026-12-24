import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/offline_transaction.dart';
import '../providers/auth_provider.dart';
import '../providers/privacy_provider.dart';
import '../providers/transactions_provider.dart';
import '../theme/sure_colors.dart';
import '../theme/sure_spacing.dart';
import '../theme/sure_tokens.dart';
import '../utils/money_masker.dart';
import '../widgets/money_text.dart';
import '../widgets/sure_button.dart';
import '../widgets/sure_card.dart';
import 'account_recalculation.dart';
import 'busy.dart';
import 'minor_units.dart';
import 'session.dart';
import 'api/fork_api_client.dart';
import 'strings/transfer_strings.dart';
import 'transaction_meta_store.dart';
import 'transfer_details_section.dart';
import 'transfer_failure.dart';
import 'transfer_match_confirmation.dart';
import 'transfer_match_service.dart';
import 'transfer_publisher.dart';
import 'transfer_service.dart';
import 'unsaved_edits_guard.dart';

/// The web's transfer hint, "Match transfer" dialog, auto-match review and
/// transfer drawer for one transaction.
class TransactionTransferSection extends StatefulWidget {
  final OfflineTransaction transaction;

  /// Fires once the transaction was matched, its auto-match confirmed or
  /// rejected, its transfer removed or given another category.
  final VoidCallback onTransferChanged;

  /// Fires once the hint that it may be a transfer is gone.
  final VoidCallback? onHintDismissed;

  /// Whether the page holds edits, which closing it would lose.
  final bool Function()? hasUnsavedEdits;

  /// Whether the page is saving the transaction.
  final bool isSaving;
  final TransferMatchService? service;
  final TransferService? transferService;
  final TransferPublisher? transferPublisher;

  const TransactionTransferSection({
    super.key,
    required this.transaction,
    required this.onTransferChanged,
    this.onHintDismissed,
    this.hasUnsavedEdits,
    this.isSaving = false,
    this.service,
    this.transferService,
    this.transferPublisher,
  });

  /// Whether a transaction with [meta] can still become a transfer.
  static bool canBecomeTransfer(TransactionMeta meta) =>
      !meta.isConfirmedTransfer && !meta.isTransfer;

  /// Whether the user should decide if a transaction with [meta] is a transfer.
  static bool asksAbout(TransactionMeta meta) {
    final isAutoMatched = meta.transferPending && meta.transferId != null;
    return canBecomeTransfer(meta) && (isAutoMatched || meta.transferHint);
  }

  @override
  State<TransactionTransferSection> createState() => _TransactionTransferSectionState();
}

enum _Action { match, dismissHint, confirm, reject }

sealed class _MatchChoice {}

class _WithTransaction extends _MatchChoice {
  final String transactionId;

  _WithTransaction(this.transactionId);
}

class _InAccount extends _MatchChoice {
  final String accountId;

  _InAccount(this.accountId);
}

class _TransactionTransferSectionState extends State<TransactionTransferSection> {
  late final TransferMatchService _service = widget.service ?? TransferMatchService();
  _Action? _running;

  /// Kept after its removal, so that the details can still finish.
  late String? _confirmedTransferId = _findConfirmedTransferId();

  String get _transactionId => widget.transaction.id!;

  @override
  void didUpdateWidget(TransactionTransferSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    // The page can learn of the transfer while it is open. An action that made
    // it one closes the page itself.
    if (_running == null) _confirmedTransferId ??= _findConfirmedTransferId();
  }

  String? _findConfirmedTransferId() {
    final meta = TransactionMetaStore.instance.get(_transactionId);
    return meta.isConfirmedTransfer ? meta.transferId : null;
  }

  /// Runs [action] with a fresh token, then reloads every account in the
  /// background, since the other side of the transfer can be in any of them.
  /// Returns false when it failed, after saying so.
  Future<bool> _run(_Action running, Future<void> Function(String accessToken) action) async {
    if (_running != null) return false;
    final strings = TransferStrings.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final transactions = context.read<TransactionsProvider>();
    final session = Session.current;
    final auth = context.read<AuthProvider>();
    setState(() => _running = running);
    try {
      final accessToken = await auth.getValidAccessToken();
      if (accessToken == null) {
        messenger.showSnackBar(SnackBar(content: Text(strings.signInAgain)));
        return false;
      }
      await action(accessToken);
      if (session.isOver) return true;
      unawaited(transactions.fetchTransactions(accessToken: accessToken, forceSync: true));
      return true;
    } on ForkApiException catch (e) {
      final reason = transferFailure(e, strings, fallback: strings.actionFailed);
      messenger.showSnackBar(SnackBar(content: Text(reason)));
      return false;
    } finally {
      if (mounted) setState(() => _running = null);
    }
  }

  Future<void> _finish(
    _Action running,
    Future<void> Function(String accessToken) action,
    String doneMessage,
  ) async {
    if (isBlockedByUnsavedEdits(context, widget.hasUnsavedEdits)) return;
    final messenger = ScaffoldMessenger.of(context);
    final page = ModalRoute.of(context);
    final onTransferChanged = widget.onTransferChanged;
    final succeeded = await _run(running, action);
    if (!succeeded) return;
    messenger.showSnackBar(SnackBar(content: Text(doneMessage)));
    // A page the user left must not close the one below
    if (page?.isCurrent ?? true) onTransferChanged();
  }

  Future<void> _match() async {
    if (isBlockedByUnsavedEdits(context, widget.hasUnsavedEdits)) return;
    final choice = await showModalBottomSheet<_MatchChoice>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _MatchSheet(
        transaction: widget.transaction,
        loadOptions: () async {
          final accessToken = await context.read<AuthProvider>().getValidAccessToken();
          if (accessToken == null) throw const ForkApiException(401);
          return _service.fetchOptions(accessToken: accessToken, transactionId: _transactionId);
        },
      ),
    );
    if (choice == null || !mounted) return;
    final recalculations = AccountRecalculations.maybeOf(context);

    await _finish(
      _Action.match,
      (accessToken) => switch (choice) {
        _WithTransaction(:final transactionId) => _service.matchWithTransaction(
            accessToken: accessToken,
            transactionId: _transactionId,
            counterpartTransactionId: transactionId,
          ),
        _InAccount(:final accountId) => _service
            .matchToAccount(
              accessToken: accessToken,
              transactionId: _transactionId,
              targetAccountId: accountId,
            )
            .then((_) => unawaited(
                  recalculations?.recalculate(accessToken: accessToken, accountIds: {accountId}),
                )),
      },
      TransferStrings.of(context).matched,
    );
  }

  Future<void> _dismissHint() async {
    if (widget.isSaving) return;
    final strings = TransferStrings.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final succeeded = await _run(
      _Action.dismissHint,
      (accessToken) => _service.dismissHint(accessToken: accessToken, transactionId: _transactionId),
    );
    if (!succeeded) return;
    messenger.showSnackBar(SnackBar(content: Text(strings.hintDismissed)));
    if (mounted) widget.onHintDismissed?.call();
  }

  Future<void> _confirm(String transferId) => _finish(
        _Action.confirm,
        (accessToken) => _service.confirmTransfer(
          accessToken: accessToken,
          transferId: transferId,
          transactionId: _transactionId,
        ),
        TransferStrings.of(context).confirmed,
      );

  Future<void> _reject(String transferId) => _finish(
        _Action.reject,
        (accessToken) => _service.rejectTransfer(
          accessToken: accessToken,
          transferId: transferId,
          transactionId: _transactionId,
        ),
        TransferStrings.of(context).rejected,
      );

  @override
  Widget build(BuildContext context) {
    final confirmedTransferId = _confirmedTransferId;
    if (confirmedTransferId != null) {
      return TransferDetailsSection(
        transactionId: _transactionId,
        transferId: confirmedTransferId,
        onTransactionChanged: widget.onTransferChanged,
        hasUnsavedEdits: widget.hasUnsavedEdits,
        isSaving: widget.isSaving,
        service: widget.transferService,
        publisher: widget.transferPublisher,
      );
    }
    final meta = TransactionMetaStore.instance.get(widget.transaction.id);
    if (!TransactionTransferSection.canBecomeTransfer(meta)) return const SizedBox.shrink();

    final isBlocked = _running != null || widget.isSaving;
    final strings = TransferStrings.of(context);
    final transferId = meta.transferId;
    if (meta.transferPending && transferId != null) {
      return _TransferCard(
        title: strings.autoMatchedTransfer,
        description: strings.autoMatchedWith(meta.otherAccountName),
        actions: [
          SureButton(
            label: strings.confirm,
            size: SureButtonSize.sm,
            loading: _running == _Action.confirm,
            onPressed: isBlocked ? null : () => _confirm(transferId),
          ),
          SureButton(
            label: strings.reject,
            variant: SureButtonVariant.ghost,
            size: SureButtonSize.sm,
            loading: _running == _Action.reject,
            onPressed: isBlocked ? null : () => _reject(transferId),
          ),
        ],
      );
    }

    return _TransferCard(
      title: strings.transfer,
      description: meta.transferHint
          ? strings.hintDescription
          : strings.matchDescription,
      actions: [
        SureButton(
          label: strings.matchTransfer,
          variant: SureButtonVariant.outline,
          size: SureButtonSize.sm,
          leading: const Icon(Icons.swap_horiz, size: 16),
          loading: _running == _Action.match,
          onPressed: isBlocked ? null : _match,
        ),
        if (meta.transferHint)
          SureButton(
            label: strings.notATransfer,
            variant: SureButtonVariant.ghost,
            size: SureButtonSize.sm,
            loading: _running == _Action.dismissHint,
            onPressed: isBlocked ? null : _dismissHint,
          ),
      ],
    );
  }
}

class _TransferCard extends StatelessWidget {
  final String title;
  final String description;
  final List<Widget> actions;

  const _TransferCard({
    required this.title,
    required this.description,
    required this.actions,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = SureColors.of(context).palette;

    return SureCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Icons.swap_horiz, size: 18, color: palette.textSecondary),
              const SizedBox(width: SureSpacing.md),
              Expanded(
                child: Text(
                  title,
                  style: theme.textTheme.titleSmall?.copyWith(
                    color: palette.textPrimary,
                    fontWeight: SureTokens.weightSemibold,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: SureSpacing.sm),
          Text(
            description,
            style: theme.textTheme.bodySmall?.copyWith(color: palette.textSecondary),
          ),
          const SizedBox(height: SureSpacing.lg),
          Wrap(
            spacing: SureSpacing.md,
            runSpacing: SureSpacing.md,
            children: actions,
          ),
        ],
      ),
    );
  }
}

class _MatchSheet extends StatefulWidget {
  final OfflineTransaction transaction;
  final Future<TransferMatchOptions> Function() loadOptions;

  const _MatchSheet({required this.transaction, required this.loadOptions});

  @override
  State<_MatchSheet> createState() => _MatchSheetState();
}

class _MatchSheetState extends State<_MatchSheet> {
  late Future<TransferMatchOptions> _options = widget.loadOptions();

  Future<void> _retry() async {
    final options = widget.loadOptions();
    setState(() {
      _options = options;
    });
    await options.then<void>((_) {}, onError: (_) {});
  }

  String _failureText(Object? error, TransferStrings strings) => error is ForkApiException
      ? transferFailure(error, strings, fallback: strings.matchOptionsFailed)
      : strings.matchOptionsFailed;

  @override
  Widget build(BuildContext context) {
    final maxHeight = MediaQuery.of(context).size.height * 0.75;

    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: maxHeight),
      child: SafeArea(
        child: FutureBuilder<TransferMatchOptions>(
          future: _options,
          builder: (context, snapshot) {
            if (snapshot.hasError) {
              return LoadFailedView(
                message: _failureText(snapshot.error, TransferStrings.of(context)),
                onRetry: _retry,
              );
            }
            final options = snapshot.data;
            if (options == null) {
              return const Padding(
                padding: EdgeInsets.all(SureSpacing.xl),
                child: Center(child: CircularProgressIndicator()),
              );
            }
            return _OptionList(transaction: widget.transaction, options: options);
          },
        ),
      ),
    );
  }
}

class _OptionList extends StatelessWidget {
  final OfflineTransaction transaction;
  final TransferMatchOptions options;

  const _OptionList({required this.transaction, required this.options});

  Future<void> _choose(
    BuildContext context,
    _MatchChoice choice,
    Future<bool> confirmation,
  ) async {
    final confirmed = await confirmation;
    if (confirmed && context.mounted) Navigator.of(context).pop(choice);
  }

  @override
  Widget build(BuildContext context) {
    final strings = TransferStrings.of(context);
    final headerStyle = Theme.of(context).textTheme.titleSmall;
    final hideAmounts = context.watch<PrivacyProvider>().hidden;
    String money(TransferCandidate candidate) => MoneyMasker.mask(
          formatMinorUnits(-candidate.amountCents, candidate.currency),
          hidden: hideAmounts,
        );

    return ListView(
      shrinkWrap: true,
      children: [
        ListTile(title: Text(strings.matchingTransactions, style: headerStyle)),
        if (options.candidates.isEmpty)
          ListTile(title: Text(strings.noMatchingTransactions)),
        for (final candidate in options.candidates)
          ListTile(
            title: Text(candidate.name),
            subtitle: Text(_candidateDetails(candidate, strings)),
            trailing: Text(
              money(candidate),
              style: SureMoney.tabular(Theme.of(context).textTheme.titleSmall),
            ),
            onTap: () => _choose(
              context,
              _WithTransaction(candidate.transactionId),
              confirmMatch(context, transaction: transaction, candidate: candidate),
            ),
          ),
        if (options.accounts.isNotEmpty)
          ListTile(title: Text(strings.bookOtherSideIn, style: headerStyle)),
        for (final account in options.accounts)
          ListTile(
            leading: const Icon(Icons.account_balance_outlined),
            title: Text(account.name),
            onTap: () => _choose(
              context,
              _InAccount(account.id),
              confirmBooking(context, transaction: transaction, account: account),
            ),
          ),
      ],
    );
  }

  static String _candidateDetails(TransferCandidate candidate, TransferStrings strings) {
    return [
      candidate.accountName,
      strings.daysApart(candidate.daysApart),
      if (candidate.previouslyRejected) strings.rejectedBefore,
    ].join(' · ');
  }
}
