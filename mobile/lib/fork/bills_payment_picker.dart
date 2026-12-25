import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../l10n/app_localizations.dart';
import '../providers/privacy_provider.dart';
import '../theme/sure_colors.dart';
import '../utils/money_masker.dart';
import '../widgets/money_text.dart';
import 'api/fork_api_client.dart';
import 'bills_match_reasons.dart';
import 'bills_occurrence.dart';
import 'bills_payment.dart';
import 'bills_service.dart';
import 'device_locale.dart';
import 'list_page_parts.dart';
import 'minor_units.dart';
import 'sheet_body.dart';
import 'strings/bills_strings.dart';

typedef CandidatesLoader = Future<BillCandidates> Function(String query);

/// Lets the user pick the transaction that paid [bill]. Completes with null
/// when dismissed. [load] throws [ForkApiException].
Future<BillTransaction?> showPaymentPicker(
  BuildContext context, {
  required BillOccurrence bill,
  required CandidatesLoader load,
}) {
  return showModalBottomSheet<BillTransaction>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    useSafeArea: true,
    builder: (_) => _PaymentPicker(bill: bill, load: load),
  );
}

class _PaymentPicker extends StatefulWidget {
  final BillOccurrence bill;
  final CandidatesLoader load;

  const _PaymentPicker({required this.bill, required this.load});

  @override
  State<_PaymentPicker> createState() => _PaymentPickerState();
}

class _PaymentPickerState extends State<_PaymentPicker> {
  static const _typingPause = Duration(milliseconds: 350);

  String _query = '';
  Timer? _typingTimer;
  BillCandidates? _candidates;
  ForkApiException? _error;

  // Tells the answer to an older query apart
  int _loadCount = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _typingTimer?.cancel();
    super.dispose();
  }

  void _onTyped(String text) {
    final query = text.trim();
    if (query == _query) return;

    _query = query;
    _typingTimer?.cancel();
    _typingTimer = Timer(_typingPause, _load);
    _forgetResults();
  }

  /// What is shown or still loading belongs to an older query.
  void _forgetResults() {
    _loadCount++;
    setState(() {
      _candidates = null;
      _error = null;
    });
  }

  Future<void> _load() async {
    _forgetResults();
    final load = _loadCount;

    try {
      final candidates = await widget.load(_query);
      if (mounted && load == _loadCount) setState(() => _candidates = candidates);
    } on ForkApiException catch (e) {
      if (mounted && load == _loadCount) setState(() => _error = e);
    }
  }

  void _pick(BillTransaction transaction) {
    final isClosing = ModalRoute.of(context)?.isCurrent == false;
    if (!isClosing) Navigator.of(context).pop(transaction);
  }

  String _errorText(ForkApiException error, BillsStrings strings) {
    if (error.isUnauthorized) return strings.signInAgain;
    final isUnsupported = BillsUnavailable.from(error) == BillsUnavailable.unsupportedByServer;
    return isUnsupported ? strings.actionUnsupported : strings.candidatesFailed;
  }

  List<Widget> _results(BillsStrings strings) {
    final error = _error;
    if (error != null) {
      return [
        _Message(
          _errorText(error, strings),
          action: OutlinedButton(
            onPressed: _load,
            child: Text(AppLocalizations.of(context).commonTryAgain),
          ),
        ),
      ];
    }

    final candidates = _candidates;
    if (candidates == null) {
      return const [
        SliverFillRemaining(
          hasScrollBody: false,
          child: Center(child: CircularProgressIndicator()),
        ),
      ];
    }

    final (:ranked, :others) = candidates;
    if (ranked.isEmpty && others.isEmpty) {
      return [_Message(_query.isEmpty ? strings.noCandidates : strings.noSearchResults(_query))];
    }

    return [
      if (ranked.isNotEmpty) ...[_Heading(strings.likelyPayments), _rows(ranked)],
      if (ranked.isNotEmpty && others.isNotEmpty) _Heading(strings.nearbyTransactions),
      if (others.isNotEmpty) _rows(others),
    ];
  }

  Widget _rows(List<BillTransaction> transactions) => SheetRows(
        count: transactions.length,
        rowBuilder: (_, index) {
          final transaction = transactions[index];
          return _CandidateRow(
            transaction: transaction,
            bill: widget.bill,
            onTap: () => _pick(transaction),
          );
        },
      );

  @override
  Widget build(BuildContext context) {
    final strings = BillsStrings.of(context);

    return SheetBody(
      title: strings.whichPaid(widget.bill.name),
      fillsHeight: true,
      slivers: _results(strings),
      children: [
        TextField(
          decoration: InputDecoration(
            prefixIcon: const Icon(Icons.search),
            hintText: strings.searchTransactions,
          ),
          textInputAction: TextInputAction.search,
          onChanged: _onTyped,
        ),
      ],
    );
  }
}

class _Message extends StatelessWidget {
  final String text;
  final Widget? action;

  const _Message(this.text, {this.action});

  @override
  Widget build(BuildContext context) {
    final action = this.action;
    return SliverPadding(
      padding: const EdgeInsets.all(32),
      sliver: SliverToBoxAdapter(
        child: Column(
          spacing: 16,
          children: [
            Text(text, textAlign: TextAlign.center),
            if (action != null) action,
          ],
        ),
      ),
    );
  }
}

class _Heading extends StatelessWidget {
  final String text;

  const _Heading(this.text);

  @override
  Widget build(BuildContext context) {
    final color = SureColors.of(context).palette.textSecondary;
    return SliverPadding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
      sliver: SliverToBoxAdapter(
        child: Text(text, style: Theme.of(context).textTheme.labelMedium?.copyWith(color: color)),
      ),
    );
  }
}

class _CandidateRow extends StatelessWidget {
  final BillTransaction transaction;
  final BillOccurrence bill;
  final VoidCallback onTap;

  const _CandidateRow({required this.transaction, required this.bill, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final strings = BillsStrings.of(context);
    final hideAmounts = context.watch<PrivacyProvider>().hidden;
    final remaining = transaction.remainingCents;

    String mask(String amount) => MoneyMasker.mask(amount, hidden: hideAmounts);
    String amount(int cents) => mask(
          formatMinorUnits(cents, transaction.currency, perUnit: transaction.centsPerUnit),
        );

    final details = [
      DateFormat.yMMMd(deviceLocale).format(transaction.date),
      transaction.accountName,
      if (transaction.isUsedUp)
        strings.usedUp
      else if (remaining != null)
        strings.amountLeft(amount(remaining)),
      ...matchReasonTexts(
        strings,
        reasons: transaction.matchReasons,
        bill: bill,
        transaction: transaction,
        mask: mask,
      ),
    ].whereType<String>();

    return ListTile(
      enabled: !transaction.isUsedUp,
      onTap: onTap,
      title: Text(transaction.name, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(details.join(' · ')),
      trailing: Text(
        amount(transaction.cents),
        style: SureMoney.tabular(Theme.of(context).textTheme.titleMedium),
      ),
    );
  }
}
