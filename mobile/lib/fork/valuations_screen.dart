import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../models/account.dart';
import '../providers/auth_provider.dart';
import '../providers/privacy_provider.dart';
import '../theme/sure_colors.dart';
import '../theme/sure_spacing.dart';
import '../utils/money_masker.dart';
import '../widgets/money_text.dart';
import '../widgets/sure_card.dart';
import 'account_entries_view.dart';
import 'account_recalculation.dart';
import 'account_valuation.dart';
import 'api/fork_api_client.dart';
import 'bank_sync_scope.dart';
import 'decimal_text.dart';
import 'device_locale.dart';
import 'list_page_parts.dart';
import 'paged_entries.dart';
import 'strings/valuation_strings.dart';
import 'valuation_form_screen.dart';

/// A page, and which recalculation its balance is from.
typedef _Overview = ({ValuationPage page, int revision});

/// An account's balance and how it was updated over time.
class ValuationsScreen extends StatefulWidget {
  final Account account;
  final ValuationService? service;
  final AccountRecalculations? recalculations;

  const ValuationsScreen({super.key, required this.account, this.service, this.recalculations});

  @override
  State<ValuationsScreen> createState() => _ValuationsScreenState();
}

class _ValuationsScreenState extends State<ValuationsScreen> {
  late final ValuationService _service = widget.service ?? ValuationService();
  late final AccountRecalculations _recalculations =
      widget.recalculations ?? AccountRecalculations.of(context);
  late final PagedEntries<AccountValuation, _Overview> _paged = PagedEntries(
    idOf: (valuation) => valuation.id,
    loadPage: (accessToken, page) async {
      final revision = _recalculations.revisionOf(widget.account.id);
      final loaded = await _service.fetchPage(
        accessToken: accessToken,
        accountId: widget.account.id,
        page: page,
      );
      return (entries: loaded.valuations, totalPages: loaded.totalPages, overview: (page: loaded, revision: revision));
    },
  );
  late int _seenRevision = _recalculations.revisionOf(widget.account.id);

  @override
  void initState() {
    super.initState();
    _recalculations.addListener(_onRecalculation);
    WidgetsBinding.instance.addPostFrameCallback((_) => _reload());
  }

  @override
  void dispose() {
    _recalculations.removeListener(_onRecalculation);
    _paged.dispose();
    super.dispose();
  }

  void _onRecalculation() {
    final revision = _recalculations.revisionOf(widget.account.id);
    if (revision == _seenRevision) return;
    _seenRevision = revision;
    unawaited(_reload());
  }

  Future<void> _withToken(Future<void> Function(String accessToken) load) async {
    if (!mounted) return;
    final accessToken = await context.read<AuthProvider>().getValidAccessToken();
    if (!mounted) return;
    if (accessToken == null) {
      _paged.fail(const ForkApiException(401));
      return;
    }
    await load(accessToken);
  }

  Future<void> _reload() => _withToken(_paged.reload);

  void _open(
    ValuationPage overview, {
    AccountValuation? valuation,
    bool isBalanceCurrent = false,
  }) {
    Navigator.of(context).push(
      BankSyncScope.route<void>(
        context,
        (_) => ValuationFormScreen(
          accountId: widget.account.id,
          accountType: widget.account.accountType,
          currency: overview.currency,
          currentBalance: isBalanceCurrent ? overview.balance : null,
          valuation: valuation,
          service: _service,
          recalculations: _recalculations,
          onSaved: (accessToken, changed) {
            if (changed != null) _paged.replace(changed);
            unawaited(_paged.reload(accessToken));
          },
          onDeleted: (accessToken, id) {
            _paged.remove(id);
            unawaited(_paged.reload(accessToken));
          },
          onUncertain: (accessToken) => unawaited(_paged.reload(accessToken)),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final strings = ValuationStrings.of(context, widget.account.accountType);
    final hideAmounts = context.watch<PrivacyProvider>().hidden;
    final textTheme = Theme.of(context).textTheme;

    String money(String amount, String currency) =>
        MoneyMasker.mask(formatDecimalMoney(amount, currency), hidden: hideAmounts);

    return ListenableBuilder(
      listenable: Listenable.merge([_paged, _recalculations]),
      builder: (context, _) {
        final loaded = _paged.overview;
        final overview = loaded?.page;
        // One from before the last recalculation would pass for the new one
        final isBalanceCurrent =
            loaded?.revision == _recalculations.revisionOf(widget.account.id);
        final canAdd = overview != null && overview.canAdd;
        return AccountEntriesPage<AccountValuation>(
          title: strings.title,
          floatingActionButton: canAdd
              ? FloatingActionButton.extended(
                  onPressed: () => _open(overview, isBalanceCurrent: isBalanceCurrent),
                  icon: const Icon(Icons.edit),
                  label: Text(strings.updateBalance),
                )
              : null,
          paged: _paged,
          strings: strings,
          emptyIcon: Icons.account_balance_wallet_outlined,
          emptyText: strings.empty,
          onReload: _reload,
          onLoadMore: () => _withToken(_paged.loadMore),
          header: [
            if (overview != null)
              _BalanceCard(
                accountName: widget.account.name,
                label: strings.currentBalance,
                balance:
                    isBalanceCurrent ? money(overview.balance, overview.currency) : null,
              ),
            RecalculationNotice(
              accountId: widget.account.id,
              recalculations: _recalculations,
              strings: strings,
            ),
            if (overview != null && !overview.canEdit)
              PageNotice(icon: Icons.lock_outline, text: strings.readOnly),
          ],
          rowOf: (valuation) => AmountPlacement(
            key: ValueKey(valuation.id),
            name: Text(strings.kind(valuation.kind)),
            amount: money(valuation.amount, valuation.currency),
            amountStyle: SureMoney.tabular(textTheme.titleSmall),
            builder: (_, title, amount) => ListTile(
              title: title,
              subtitle: Text(
                [
                  DateFormat.yMMMd(deviceLocale).format(valuation.date),
                  if (valuation.notes.isNotEmpty) valuation.notes,
                ].join(' · '),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              trailing: amount,
              onTap: overview != null && overview.canEdit ? () => _open(overview, valuation: valuation) : null,
            ),
          ),
        );
      },
    );
  }
}

class _BalanceCard extends StatelessWidget {
  final String accountName;
  final String label;

  /// Null while only an outdated one is known.
  final String? balance;

  const _BalanceCard({required this.accountName, required this.label, required this.balance});

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final secondary = SureColors.of(context).palette.textSecondary;
    final balance = this.balance;
    return SureCard(
      margin: pageCardMargin,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(accountName, style: textTheme.titleMedium),
          Text(label, style: textTheme.bodySmall?.copyWith(color: secondary)),
          if (balance != null) ...[
            const SizedBox(height: SureSpacing.xs),
            Text(balance, style: SureMoney.tabular(textTheme.titleLarge)),
          ],
        ],
      ),
    );
  }
}
