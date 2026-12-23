import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../providers/auth_provider.dart';
import '../theme/sure_colors.dart';
import 'account_recalculation.dart';
import 'api/fork_api_client.dart';
import 'paged_entries.dart';
import 'system_bar_inset.dart';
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
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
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
                TextButton(onPressed: () => _restart(context), child: Text(strings.checkAgain)),
            ],
          ),
        );
      },
    );
  }
}

/// The states of a paged list of an account's entries.
class AccountEntriesView<T> extends StatelessWidget {
  final PagedEntries<T, Object> paged;
  final AccountEntryStrings strings;
  final String emptyText;

  /// Above the entries, once they are loaded.
  final List<Widget> header;
  final Widget Function(T entry) rowOf;
  final Future<void> Function() onReload;
  final VoidCallback onLoadMore;

  const AccountEntriesView({
    super.key,
    required this.paged,
    required this.strings,
    required this.emptyText,
    required this.header,
    required this.rowOf,
    required this.onReload,
    required this.onLoadMore,
  });

  @override
  Widget build(BuildContext context) {
    final entries = paged.entries;
    final error = paged.error;

    if (entries == null) {
      if (error == null) return const Center(child: CircularProgressIndicator());
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(strings.failure(error), textAlign: TextAlign.center),
              const SizedBox(height: 16),
              OutlinedButton(onPressed: onReload, child: Text(strings.tryAgain)),
            ],
          ),
        ),
      );
    }

    return RefreshIndicator(
      onRefresh: onReload,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        // Room for the button that floats above the last entry
        padding: const EdgeInsets.fromLTRB(16, 8, 16, floatingButtonClearance).aboveSystemBar(context),
        children: [
          if (paged.isLoading) const LinearProgressIndicator(),
          if (error != null)
            ListTile(
              leading: const Icon(Icons.cloud_off),
              title: Text(strings.failure(error)),
              trailing: TextButton(onPressed: onReload, child: Text(strings.tryAgain)),
            ),
          ...header,
          if (entries.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 48),
              child: Text(emptyText, textAlign: TextAlign.center),
            ),
          for (final entry in entries) rowOf(entry),
          if (paged.hasMore && !paged.isLoading)
            TextButton(onPressed: onLoadMore, child: Text(strings.loadMore)),
        ],
      ),
    );
  }
}
