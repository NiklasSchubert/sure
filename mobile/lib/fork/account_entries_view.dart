import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../providers/auth_provider.dart';
import '../theme/sure_colors.dart';
import '../theme/sure_spacing.dart';
import 'account_recalculation.dart';
import 'api/fork_api_client.dart';
import 'busy.dart';
import 'collapsing_page.dart';
import 'list_page_parts.dart';
import 'paged_entries.dart';
import 'strings/account_entry_strings.dart';

/// Says that the balance of an account is not up to date yet. Empty otherwise.
class RecalculationNotice extends StatelessWidget {
  final String accountId;
  final AccountRecalculations recalculations;
  final AccountEntryStrings strings;

  const RecalculationNotice({
    super.key,
    required this.accountId,
    required this.recalculations,
    required this.strings,
  });

  Future<void> _restart(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    final strings = this.strings;
    final accessToken = await context.read<AuthProvider>().getValidAccessToken();
    if (accessToken == null) {
      messenger.showSnackBar(SnackBar(content: Text(strings.signInAgain)));
      return;
    }
    try {
      await recalculations.restart(accessToken: accessToken, accountId: accountId);
    } on ForkApiException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(strings.failure(e))));
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: recalculations,
      builder: (context, _) {
        final state = recalculations.stateOf(accountId);
        if (state == null) return const SizedBox.shrink();

        final isRunning = state == RecalculationState.running;
        final palette = SureColors.of(context).palette;
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: SureSpacing.xl, vertical: SureSpacing.xs),
          child: Row(
            children: [
              if (isRunning)
                const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              else
                Icon(Icons.warning_amber, size: 18, color: palette.warning),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  isRunning ? strings.recalculating : strings.recalculationOverdue,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
              if (!isRunning)
                BusyAction(
                  action: () => _restart(context),
                  builder: (_, restart) => TextButton(
                    onPressed: restart,
                    child: BusyLabel(strings.checkAgain, isBusy: restart == null),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

/// A page with a paged list of an account's entries in all its states.
class AccountEntriesPage<T> extends StatelessWidget {
  final String title;
  final PagedEntries<T, Object> paged;
  final AccountEntryStrings strings;
  final IconData emptyIcon;
  final String emptyText;

  /// Above the entries, once they are loaded.
  final List<Widget> header;
  final Widget Function(T entry) rowOf;
  final Future<void> Function() onReload;
  final Future<void> Function() onLoadMore;
  final Widget? floatingActionButton;

  const AccountEntriesPage({
    super.key,
    required this.title,
    required this.paged,
    required this.strings,
    required this.emptyIcon,
    required this.emptyText,
    required this.header,
    required this.rowOf,
    required this.onReload,
    required this.onLoadMore,
    this.floatingActionButton,
  });

  Widget _failure(ForkApiException error, {required Future<void> Function() onRetry}) =>
      PageNotice(icon: Icons.cloud_off, text: strings.failure(error), onRetry: onRetry);

  Widget _buildMissing(ForkApiException? error) {
    if (error == null) return const CircularProgressIndicator();
    return PageMessage.failed(
      isOffline: error.isNetworkError,
      message: strings.failure(error),
      onRetry: onReload,
    );
  }

  List<Widget> _buildList(List<T> entries, ForkApiException? error) {
    final isAppending = paged.isAppending;
    final loadMoreFailed = isAppending && error != null;

    return [
      PageList(
        children: [
          if (error != null && !isAppending) _failure(error, onRetry: onReload),
          ...header,
          if (entries.isEmpty) PageMessage(icon: emptyIcon, title: emptyText),
        ],
      ),
      RowSection.builder(
        rowCount: entries.length,
        rowBuilder: (_, index) => rowOf(entries[index]),
      ),
      PageList(
        padding: const EdgeInsets.only(bottom: SureSpacing.md),
        children: [
          if (loadMoreFailed) _failure(error, onRetry: onLoadMore),
          if (paged.hasMore && !loadMoreFailed)
            Padding(
              padding: pageCardMargin,
              child: BusyAction(
                action: onLoadMore,
                builder: (_, loadMore) => TextButton(
                  onPressed: paged.isLoading ? null : loadMore,
                  child: BusyLabel(strings.loadMore, isBusy: loadMore == null),
                ),
              ),
            ),
        ],
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final entries = paged.entries;
    final error = paged.error;
    final isReloading = entries != null && paged.isLoading && !paged.isAppending;

    return CollapsingPage(
      title: title,
      belowHeader: isReloading ? const LinearProgressIndicator() : null,
      onRefresh: entries == null ? null : onReload,
      floatingActionButton: floatingActionButton,
      slivers: entries == null
          ? [PageFill(child: _buildMissing(error))]
          : _buildList(entries, error),
    );
  }
}
