import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../models/account.dart';
import '../providers/auth_provider.dart';
import '../providers/privacy_provider.dart';
import '../utils/money_masker.dart';
import '../widgets/money_text.dart';
import 'account_entries_view.dart';
import 'account_recalculation.dart';
import 'account_trade.dart';
import 'api/fork_api_client.dart';
import 'bank_sync_scope.dart';
import 'decimal_text.dart';
import 'device_locale.dart';
import 'list_page_parts.dart';
import 'paged_entries.dart';
import 'strings/trade_strings.dart';
import 'trade_form_screen.dart';

/// Purchases, sales, dividends and interest of an investment account.
class TradesScreen extends StatefulWidget {
  final Account account;
  final TradeService? service;
  final AccountRecalculations? recalculations;

  const TradesScreen({super.key, required this.account, this.service, this.recalculations});

  @override
  State<TradesScreen> createState() => _TradesScreenState();
}

class _TradesScreenState extends State<TradesScreen> {
  late final TradeService _service = widget.service ?? TradeService();
  late final AccountRecalculations _recalculations =
      widget.recalculations ?? AccountRecalculations.of(context);
  late final PagedEntries<AccountTrade, TradePage> _paged = PagedEntries(
    idOf: (trade) => trade.id,
    loadPage: (accessToken, page) async {
      final loaded = await _service.fetchPage(
        accessToken: accessToken,
        accountId: widget.account.id,
        page: page,
      );
      return (entries: loaded.trades, totalPages: loaded.totalPages, overview: loaded);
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

  void _open(TradePage overview, [AccountTrade? trade]) {
    Navigator.of(context).push(
      BankSyncScope.route<void>(
        context,
        (_) => TradeFormScreen(
          accountId: widget.account.id,
          accountCurrency: overview.currency,
          securities: overview.securities,
          trade: trade,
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
    final strings = TradeStrings.of(context);
    final hideAmounts = context.watch<PrivacyProvider>().hidden;

    String money(String amount, String currency) =>
        MoneyMasker.mask(formatDecimalMoney(amount, currency), hidden: hideAmounts);

    return ListenableBuilder(
      listenable: _paged,
      builder: (context, _) {
        final overview = _paged.overview;
        final canAdd = overview != null && overview.canAdd;
        return AccountEntriesPage<AccountTrade>(
          title: strings.title,
          floatingActionButton: canAdd
              ? FloatingActionButton.extended(
                  onPressed: () => _open(overview),
                  icon: const Icon(Icons.add),
                  label: Text(strings.newTrade),
                )
              : null,
          paged: _paged,
          strings: strings,
          emptyIcon: Icons.candlestick_chart_outlined,
          emptyText: strings.empty,
          onReload: _reload,
          onLoadMore: () => _withToken(_paged.loadMore),
          header: [
            RecalculationNotice(
              accountId: widget.account.id,
              recalculations: _recalculations,
              strings: strings,
            ),
            if (overview != null && !overview.canEdit)
              PageNotice(icon: Icons.lock_outline, text: strings.readOnly),
          ],
          rowOf: (trade) => AmountPlacement(
            key: ValueKey(trade.id),
            name: Text(
              [
                tradeActivity(trade, strings),
                if (trade.security case final security?) security.ticker,
              ].join(' · '),
            ),
            amount: money(absoluteDecimal(trade.amount), trade.currency),
            amountStyle: SureMoney.tabular(Theme.of(context).textTheme.titleSmall),
            builder: (_, title, amount) => ListTile(
              title: title,
              subtitle: Text(
                [
                  DateFormat.yMMMd(deviceLocale).format(trade.date),
                  if (trade.hasShares)
                    strings.shares(
                      formatDecimal(absoluteDecimal(trade.quantity)),
                      money(trade.price, trade.priceCurrency),
                    ),
                ].join(' · '),
              ),
              trailing: amount,
              onTap: overview != null && overview.canEdit ? () => _open(overview, trade) : null,
            ),
          ),
        );
      },
    );
  }
}
