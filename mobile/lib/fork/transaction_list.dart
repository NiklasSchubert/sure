import 'package:animations/animations.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../models/category.dart' as models;
import '../models/offline_transaction.dart';
import '../providers/accounts_provider.dart';
import '../providers/privacy_provider.dart';
import '../theme/sure_colors.dart';
import '../theme/sure_tokens.dart';
import '../utils/money_masker.dart';
import '../widgets/money_text.dart';
import '../widgets/sync_status_badge.dart';
import 'app_look.dart';
import 'busy.dart';
import 'category_avatar.dart';
import 'device_locale.dart';
import 'ink_above.dart';
import 'merchant_logo.dart';
import 'minor_units.dart';
import 'strings/transaction_edit_strings.dart';
import 'strings/transaction_reporting_strings.dart';
import 'strings/transaction_strings.dart';
import 'system_bar_inset.dart';
import 'transaction_filter.dart';
import 'transaction_meta_store.dart';
import 'transaction_subtitle.dart';

/// Cashew-style rows grouped by day under a totals bar.
class TransactionList extends StatelessWidget {
  // Cashew's container transform on Android
  static const _openDuration = Duration(milliseconds: 400);
  static const _rowShape = RoundedRectangleBorder(borderRadius: AppRadii.cardBorder);

  final List<OfflineTransaction> transactions;
  final Map<String, models.Category> categoriesById;
  final String emptyText;

  /// Takes the place of [emptyText].
  final Widget? emptyView;
  final Future<void> Function() onRefresh;

  /// A synced row grows into this page when tapped outside selection.
  final Widget Function(OfflineTransaction) detailPageFor;
  final VoidCallback onDetailClosed;

  /// Every other tap.
  final void Function(OfflineTransaction) onTap;
  final void Function(OfflineTransaction) onAvatarTap;
  final void Function(OfflineTransaction) onLongPress;

  /// Null while not selecting.
  final Set<String>? selectedIds;

  /// Transfers listed as one row for both of their halves.
  final Set<String> pairedTransferIds;

  /// Local ids of rows something is being done with.
  final Set<String> busyLocalIds;

  const TransactionList({
    super.key,
    required this.transactions,
    required this.categoriesById,
    required this.emptyText,
    this.emptyView,
    required this.onRefresh,
    required this.detailPageFor,
    required this.onDetailClosed,
    required this.onTap,
    required this.onAvatarTap,
    required this.onLongPress,
    required this.selectedIds,
    required this.pairedTransferIds,
    this.busyLocalIds = const {},
  });

  @override
  Widget build(BuildContext context) {
    final secondaryText = SureColors.of(context).palette.textSecondary;

    if (transactions.isEmpty) {
      return RefreshIndicator(
        onRefresh: onRefresh,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          children: [
            const SizedBox(height: 120),
            Center(
              child: emptyView ??
                  Text(
                    emptyText,
                    style: TextStyle(color: secondaryText),
                  ),
            ),
          ],
        ),
      );
    }

    final days = <String, List<OfflineTransaction>>{};
    for (final transaction in transactions) {
      days.putIfAbsent(transaction.date, () => []).add(transaction);
    }

    final hasButton = Scaffold.maybeOf(context)?.hasFloatingActionButton ?? false;

    return RefreshIndicator(
      onRefresh: onRefresh,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.only(bottom: hasButton ? floatingButtonClearance : 8)
            .aboveSystemBar(context),
        children: [
          _TotalsBar(transactions: transactions),
          for (final MapEntry(key: date, value: dayTransactions)
              in days.entries) ...[
            _DayHeader(isoDate: date, transactions: dayTransactions),
            for (final transaction in dayTransactions) _row(context, transaction),
          ],
          Padding(
            padding: const EdgeInsets.all(16),
            child: Text(
              TransactionStrings.of(context).transactionCount(transactions.length),
              textAlign: TextAlign.center,
              style: TextStyle(color: secondaryText),
            ),
          ),
        ],
      ),
    );
  }

  Widget _row(BuildContext context, OfflineTransaction transaction) {
    final isSelecting = selectedIds != null;
    final isSynced = transaction.syncStatus == SyncStatus.synced;
    final opensDetail = isSynced && !isSelecting;

    final theme = Theme.of(context);
    final isSelected = selectedIds?.contains(transaction.id);
    // Solid, or the list would show through the page while it shrinks into the row
    final rowColor = isSelected == true
        ? theme.colorScheme.secondaryContainer
        : theme.scaffoldBackgroundColor;

    Widget rowOpeningWith(VoidCallback openDetail) => _TransactionRow(
          transaction: transaction,
          category: categoriesById[transaction.categoryId],
          isSelected: isSelected,
          isPairedTransfer: pairedTransferIds.contains(transaction.id),
          isBusy: busyLocalIds.contains(transaction.localId),
          onTap: opensDetail ? openDetail : () => onTap(transaction),
          onAvatarTap: () => onAvatarTap(transaction),
          onLongPress: () => onLongPress(transaction),
        );

    if (MediaQuery.disableAnimationsOf(context)) {
      return Material(
        color: rowColor,
        shape: _rowShape,
        child: rowOpeningWith(() => _openWithoutGrowing(context, transaction)),
      );
    }
    return OpenContainer<bool>(
      transitionType: ContainerTransitionType.fade,
      transitionDuration: _openDuration,
      tappable: false,
      closedElevation: 0,
      openElevation: 0,
      closedColor: rowColor,
      openColor: theme.scaffoldBackgroundColor,
      closedShape: _rowShape,
      // Nothing in a row reaches into its corners
      clipBehavior: Clip.none,
      openBuilder: (_, __) => detailPageFor(transaction),
      onClosed: (_) => onDetailClosed(),
      closedBuilder: (_, openDetail) => rowOpeningWith(openDetail),
    );
  }

  Future<void> _openWithoutGrowing(BuildContext context, OfflineTransaction transaction) async {
    await Navigator.of(context).push(
      MaterialPageRoute<bool>(builder: (_) => detailPageFor(transaction)),
    );
    onDetailClosed();
  }
}

/// Signed amounts in Sure's display convention: inflow positive, outflow negative.
class _Money {
  static double signedAmount(OfflineTransaction transaction) {
    final magnitude = transactionMagnitude(transaction) ?? 0;
    return transaction.isIncome ? magnitude : -magnitude;
  }

  static String format(double amount, String currency) => moneyFormat(currency).format(amount);

  static Map<String, List<double>> countedByCurrency(
    List<OfflineTransaction> transactions,
  ) {
    final byCurrency = <String, List<double>>{};
    final metaStore = TransactionMetaStore.instance;
    for (final transaction in transactions) {
      if (!metaStore.get(transaction.id).countsTowardsTotals) continue;
      byCurrency
          .putIfAbsent(transaction.currency, () => [])
          .add(signedAmount(transaction));
    }
    return byCurrency;
  }
}

class _TotalsBar extends StatelessWidget {
  final List<OfflineTransaction> transactions;

  const _TotalsBar({required this.transactions});

  @override
  Widget build(BuildContext context) {
    final hideAmounts = context.watch<PrivacyProvider>().hidden;
    final colorScheme = Theme.of(context).colorScheme;
    final byCurrency = _Money.countedByCurrency(transactions);
    if (byCurrency.isEmpty) return const SizedBox.shrink();

    String money(double amount, String currency) => MoneyMasker.mask(
          _Money.format(amount, currency),
          hidden: hideAmounts,
        );

    return Container(
      margin: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(SureTokens.radiusMd),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final MapEntry(key: currency, value: amounts) in byCurrency.entries)
            Builder(builder: (context) {
              final spent = amounts.where((a) => a < 0).fold(0.0, (s, a) => s - a);
              final earned = amounts.where((a) => a > 0).fold(0.0, (s, a) => s + a);
              final net = earned - spent;
              return Wrap(
                alignment: WrapAlignment.spaceAround,
                spacing: 8,
                children: [
                  MoneyText('↓ ${money(spent, currency)}', trend: MoneyTrend.outflow),
                  MoneyText('↑ ${money(earned, currency)}', trend: MoneyTrend.inflow),
                  MoneyText(
                    '= ${money(net, currency)}',
                    trend: MoneyTrend.neutral,
                  ),
                ],
              );
            }),
        ],
      ),
    );
  }
}

class _DayHeader extends StatelessWidget {
  final String isoDate;
  final List<OfflineTransaction> transactions;

  const _DayHeader({required this.isoDate, required this.transactions});

  @override
  Widget build(BuildContext context) {
    final hideAmounts = context.watch<PrivacyProvider>().hidden;
    final palette = SureColors.of(context).palette;
    final date = DateTime.tryParse(isoDate);
    final isThisYear = date?.year == DateTime.now().year;
    final dateFormat =
        isThisYear ? DateFormat.MMMMEEEEd(deviceLocale) : DateFormat.yMMMMEEEEd(deviceLocale);
    final label = date == null ? isoDate : dateFormat.format(date);

    final byCurrency = _Money.countedByCurrency(transactions);
    final hasSingleTotal = byCurrency.length == 1 && transactions.length > 1;
    String? dayTotal;
    if (hasSingleTotal) {
      final MapEntry(key: currency, value: amounts) = byCurrency.entries.first;
      final net = amounts.fold(0.0, (s, a) => s + a);
      dayTotal = MoneyMasker.mask(
        _Money.format(net, currency),
        hidden: hideAmounts,
      );
    }

    final style = Theme.of(context)
        .textTheme
        .labelMedium
        ?.copyWith(color: palette.textSubdued);

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
      child: Row(
        children: [
          Expanded(child: Text(label, style: style)),
          if (dayTotal != null) Text(dayTotal, style: SureMoney.tabular(style)),
        ],
      ),
    );
  }
}

class _TransactionRow extends StatelessWidget {
  static const _avatarSwapDuration = Duration(milliseconds: 150);

  /// Makes the avatar a target of 48 px. The paddings around leave room for it.
  static const _avatarMargin = EdgeInsets.all(2);

  final OfflineTransaction transaction;
  final models.Category? category;

  /// Null while not selecting.
  final bool? isSelected;
  final bool isPairedTransfer;
  final bool isBusy;
  final VoidCallback onTap;
  final VoidCallback onAvatarTap;
  final VoidCallback onLongPress;

  const _TransactionRow({
    required this.transaction,
    required this.category,
    required this.isSelected,
    required this.isPairedTransfer,
    required this.isBusy,
    required this.onTap,
    required this.onAvatarTap,
    required this.onLongPress,
  });

  @override
  Widget build(BuildContext context) {
    final strings = TransactionStrings.of(context);
    final hideAmounts = context.watch<PrivacyProvider>().hidden;
    final accounts = context.watch<AccountsProvider>().accounts;
    final palette = SureColors.of(context).palette;
    final textTheme = Theme.of(context).textTheme;
    final meta = TransactionMetaStore.instance.get(transaction.id);

    final isSynced =
        transaction.syncStatus == SyncStatus.synced && transaction.id != null;
    final accountName = accounts
        .where((a) => a.id == transaction.accountId)
        .map((a) => a.name)
        .firstOrNull;
    final categoryName =
        category?.displayName ?? transaction.categoryName ?? strings.uncategorized;
    final subtitle = transactionSubtitle(
      strings: strings,
      meta: meta,
      isInflow: transaction.isIncome,
      categoryName: categoryName,
      accountName: accountName,
    );
    final selected = isSelected;
    final isSelecting = selected != null;
    // Transfers have no category
    final canChangeCategory = isSynced && !meta.isTransfer && !isSelecting;

    final signed = _Money.signedAmount(transaction);
    final trend = !meta.countsTowardsTotals
        ? MoneyTrend.neutral
        : SureMoney.trendForAmount(signed);
    // Both halves in one row: the web shows the transfer as ± its size
    final formattedAmount = isPairedTransfer
        ? '±${_Money.format(signed.abs(), transaction.currency)}'
        : _Money.format(signed, transaction.currency);
    final amountText = MoneyMasker.mask(formattedAmount, hidden: hideAmounts);
    final isMatchedTransfer = meta.isConfirmedTransfer;

    final reportingStrings = TransactionReportingStrings.of(context);
    // Splitting excludes a transaction too, but its parts still count
    final isExcluded = meta.excluded && !meta.splitParent;
    final isDimmed = meta.excluded || meta.splitParent;
    final isChecked = selected == true;
    final Widget avatar;
    if (isBusy) {
      avatar = GestureDetector(
        // Without a handler the tap would open the row instead
        onTap: () {},
        behavior: HitTestBehavior.opaque,
        excludeFromSemantics: true,
        child: const SizedBox.square(
          dimension: CategoryAvatar.defaultSize,
          child: Center(child: BusySpinner()),
        ),
      );
    } else if (isChecked) {
      avatar = const _CheckedAvatar();
    } else if (meta.isTransfer) {
      avatar = const TransferAvatar();
    } else {
      avatar = MerchantLogoBadge(
        merchantId: transaction.merchantId,
        child: CategoryAvatar(category: category),
      );
    }

    final avatarTap = canChangeCategory && !isBusy ? onAvatarTap : null;

    return Opacity(
      opacity: isDimmed ? 0.5 : 1,
      child: InkWell(
        onTap: onTap,
        onLongPress: isSynced && !isSelecting ? onLongPress : null,
        borderRadius: AppRadii.cardBorder,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 6, 16, 6),
          child: Row(
            children: [
              Semantics(
                container: avatarTap != null,
                button: avatarTap != null,
                label: avatarTap == null
                    ? null
                    : TransactionEditStrings.of(context).changeCategory,
                child: InkAbove(
                  onTap: avatarTap,
                  margin: _avatarMargin,
                  borderRadius: CategoryIconTile.borderRadiusFor(CategoryAvatar.defaultSize),
                  child: AnimatedSwitcher(
                    duration: MediaQuery.disableAnimationsOf(context)
                        ? Duration.zero
                        : _avatarSwapDuration,
                    child: avatar,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Padding(
                  // The rest of the margin that the row gave up for the avatar
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              transaction.name,
                              semanticsLabel: isExcluded
                                  ? reportingStrings.excludedName(transaction.name)
                                  : null,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: textTheme.titleMedium?.copyWith(
                                fontWeight: SureTokens.weightMedium,
                              ),
                            ),
                          ),
                          if (meta.isOneTime)
                            Padding(
                              padding: const EdgeInsetsDirectional.only(start: 4),
                              child: Icon(
                                Icons.emergency,
                                size: 14,
                                color: palette.warning,
                                semanticLabel: reportingStrings.oneTime(isIncome: transaction.isIncome),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Row(
                        children: [
                          if (meta.pending) Flexible(child: _StatusPill(strings.pending)),
                          if (meta.transferPending)
                            Flexible(child: _StatusPill(strings.autoMatched))
                          else if (meta.transferHint)
                            Flexible(child: _StatusPill(strings.transferHint)),
                          if (meta.possibleDuplicate)
                            Flexible(child: _StatusPill(strings.possibleDuplicate)),
                          Flexible(
                            child: Text(
                              subtitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: textTheme.bodySmall?.copyWith(
                                color: palette.textSecondary,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 8),
              if (!isSynced)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: SyncStatusBadge(
                    syncStatus: transaction.syncStatus,
                    compact: true,
                  ),
                ),
              if (isMatchedTransfer)
                Padding(
                  padding: const EdgeInsets.only(right: 4),
                  child: Icon(
                    Icons.link,
                    size: 16,
                    color: palette.textSecondary,
                  ),
                ),
              MoneyText(
                amountText,
                trend: trend,
                style: textTheme.titleMedium?.copyWith(
                  fontWeight: SureTokens.weightMedium,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Takes the avatar's place on a selected row, so selecting moves nothing.
class _CheckedAvatar extends StatelessWidget {
  const _CheckedAvatar();

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      width: CategoryAvatar.defaultSize,
      height: CategoryAvatar.defaultSize,
      decoration: BoxDecoration(
        color: colorScheme.primary,
        borderRadius: CategoryIconTile.borderRadiusFor(CategoryAvatar.defaultSize),
      ),
      child: Icon(Icons.check, color: colorScheme.onPrimary),
    );
  }
}

class _StatusPill extends StatelessWidget {
  final String label;

  const _StatusPill(this.label);

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      margin: const EdgeInsets.only(right: 6),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(SureTokens.radiusMd),
        border: Border.all(color: colorScheme.tertiary),
      ),
      child: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: colorScheme.tertiary,
            ),
      ),
    );
  }
}
