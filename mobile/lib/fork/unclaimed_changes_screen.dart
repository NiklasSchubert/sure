import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../l10n/app_localizations.dart';
import '../models/account.dart';
import '../providers/auth_provider.dart';
import '../services/accounts_service.dart';
import '../theme/sure_spacing.dart';
import '../widgets/sure_card.dart';
import 'collapsing_page.dart';
import 'session.dart';
import 'strings/unsent_changes_strings.dart';

/// Asks what to do with changes an earlier sign-in left unsent, before anything
/// shows or uploads them.
class UnclaimedChangesScreen extends StatefulWidget {
  final Session session;
  final UnclaimedChanges changes;

  const UnclaimedChangesScreen({super.key, required this.session, required this.changes});

  @override
  State<UnclaimedChangesScreen> createState() => _UnclaimedChangesScreenState();
}

class _UnclaimedChangesScreenState extends State<UnclaimedChangesScreen> {
  bool _isBusy = true;
  bool _hasFailed = false;

  /// Null until the accounts of this sign-in are known.
  UnclaimedChanges? _own;

  @override
  void initState() {
    super.initState();
    _loadAccounts();
  }

  Future<void> _loadAccounts() async {
    final token = await context.read<AuthProvider>().getValidAccessToken();
    final answer =
        token == null ? null : await AccountsService().getAllAccounts(accessToken: token);
    if (!mounted) return;

    final accounts = answer?['accounts'];
    final isLoaded = answer?['success'] == true && accounts is List<Account>;
    setState(() {
      _isBusy = false;
      _own = isLoaded
          ? widget.changes.inAccounts({for (final account in accounts) account.id})
          : null;
    });
  }

  void _retry() {
    setState(() => _isBusy = true);
    _loadAccounts();
  }

  Future<void> _settle(UnclaimedChanges kept) async {
    if (_isBusy) return;
    setState(() {
      _isBusy = true;
      _hasFailed = false;
    });
    final isSettled = await widget.session.settle(kept: kept);
    if (!mounted || isSettled) return;
    setState(() {
      _isBusy = false;
      _hasFailed = true;
    });
  }

  @override
  Widget build(BuildContext context) {
    final strings = UnsentChangesStrings.of(context);
    final l10n = AppLocalizations.of(context);
    final changes = widget.changes;
    final own = _own;
    final foreignCount = own == null ? 0 : changes.count - own.count;

    return CollapsingPage(
      title: strings.title,
      slivers: [
        PageList(
          padding: const EdgeInsets.all(SureSpacing.xl),
          children: [
            SureCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: SureSpacing.lg,
                children: [
                  Text(
                    strings.found(
                      changes.transactions.length,
                      hasTransfer: changes.transfer != null,
                    ),
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  Text(strings.origin),
                  if (foreignCount > 0) Text(strings.foreign(foreignCount)),
                  if (!_isBusy && own == null) Text(strings.accountsNotLoaded),
                  Text(strings.discardWarning),
                  if (_hasFailed)
                    Text(
                      strings.settleFailed,
                      style: TextStyle(color: Theme.of(context).colorScheme.error),
                    ),
                ],
              ),
            ),
            const SizedBox(height: SureSpacing.xxxl),
            if (_isBusy)
              const Center(child: CircularProgressIndicator())
            else ...[
              if (own == null)
                FilledButton(onPressed: _retry, child: Text(l10n.commonTryAgain))
              else if (own.count > 0)
                FilledButton(
                  onPressed: () => _settle(own),
                  child: Text(strings.keepOwn(own.count)),
                ),
              const SizedBox(height: SureSpacing.md),
              OutlinedButton(
                onPressed: () => _settle(UnclaimedChanges.none),
                child: Text(strings.discard),
              ),
              const SizedBox(height: SureSpacing.md),
              TextButton(
                onPressed: () => context.read<AuthProvider>().logout(),
                child: Text(l10n.settingsSignOut),
              ),
            ],
          ],
        ),
      ],
    );
  }
}
